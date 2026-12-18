$patreon = @{ Job = $null; Notice = ''; NextCheck = [DateTime]::MinValue; Choosing = $false }
$patreonPath = Join-Path (Split-Path -Parent $directory) 'patreon.dpapi'
$patreonRunner = Join-Path $PSScriptRoot 'Bridge Patreon.mjs'
$patreon.Pending = $false
$patreon.SetupNotice = ''

function Read-PatreonConnection([string] $Path = $patreonPath) {
    Read-BridgeProtectedRecord $Path
}

function Write-PatreonConnection($Connection, [string] $Path = $patreonPath) {
    Write-BridgeProtectedRecord $Path $Connection
}

function Get-PatreonStorageStatus {
    $probe = "$patreonPath.$([Guid]::NewGuid().ToString('N')).probe"
    $synthetic = 'synthetic-local-storage-probe'
    $stage = 'encrypt-and-write'
    try {
        Write-PatreonConnection @{ pendingToken = $synthetic } $probe
        $stage = 'replace'
        Write-PatreonConnection @{ pendingToken = $synthetic } $probe
        $stage = 'read-back'
        if ((Read-PatreonConnection $probe).pendingToken -cne $synthetic) { throw 'Patreon storage probe did not round-trip.' }
        Write-BridgeEvent 'patreon.storage-check' 'passed'
        return @{ available = $true }
    } catch {
        Write-BridgeEvent 'patreon.storage-check' 'failed' -Failure $_
        $failure = $_.Exception.GetBaseException()
        return @{ available = $false; stage = $stage; errorType = $failure.GetType().Name; code = ('0x{0:X8}' -f $failure.HResult)
            operation = $_.FullyQualifiedErrorId }
    } finally { if ([IO.File]::Exists($probe)) { [IO.File]::Delete($probe) } }
}

try { $patreon.Pending = [bool] (Read-PatreonConnection).pendingToken }
catch { $patreon.SetupNotice = Get-BridgeText 'Não foi possível ler a credencial do Patreon neste perfil do Windows.' }

function Start-PatreonCall([string] $Action, $Connection, [switch] $Connect, [switch] $Quiet, $Period) {
    $patreon.NextCheck = [DateTime]::UtcNow.AddMinutes(5)
    $session = if (!$Connect -and $Sections.SelectedItem -eq $RoomTab -and $state.AgentView -eq 'discord-review') { $state.AgentSession }
    $patreon.Job = @{
        Call = Start-RoomCall @{ action = $Action; token = $Connection.token; campaignId = $Connection.id; since = $Period.Since; until = $Period.Until } -Script $patreonRunner
        Action = $Action; Connection = $Connection; Connect = [bool] $Connect; Quiet = [bool] $Quiet; Session = $session
    }
    $patreon.Notice = Get-BridgeText 'Consultando o Patreon…'
    Write-BridgeEvent "patreon.$Action" 'started'
    Show-Status
}

function Start-PatreonSnapshot([switch] $Quiet, [switch] $ThisWeek, [string] $Session, [switch] $Cancellations) {
    if ($patreon.Job -or $patreon.Choosing -or $jobAgents.Discord -or $state.WebJob -or $state.Reload) { return $false }
    try {
        $connection = Read-PatreonConnection
        if (!$connection.id) {
            if (!$Quiet) {
                $patreon.Notice = if ($patreon.SetupNotice) { $patreon.SetupNotice }
                    elseif ($connection.pendingToken) { Get-BridgeText 'Token do Patreon salvo. Em Configurações → Credenciais, escolha Verificar token salvo.' }
                    else { Get-BridgeText 'Conecte o Patreon em Configurações → Credenciais.' }
                Show-Status
            }
            return $false
        }
        if ($ThisWeek -or $Cancellations) {
            $now = [DateTimeOffset]::Now
            $monday = $now.LocalDateTime.Date.AddDays(-(([int] $now.DayOfWeek + 6) % 7))
            $action = if ($Cancellations) { 'cancellations-since' } else { 'members-since' }
            Start-PatreonCall $action $connection -Period @{
                Since = ([DateTimeOffset] $monday).ToString('o'); Until = $now.ToString('o')
            }
        } else {
            Start-PatreonCall 'snapshot' $connection -Quiet:$Quiet
        }
        if ($PSBoundParameters.ContainsKey('Session')) { $patreon.Job.Session = $Session }
        return $true
    } catch {
        Write-BridgeEvent 'patreon.query' 'start-failed' -Failure $_
        $patreon.NextCheck = [DateTime]::UtcNow.AddMinutes(5)
        $patreon.Notice = Get-BridgeText 'Não foi possível consultar o Patreon. Confira a conexão.'
        Show-Status
        return $false
    }
}

function Save-PatreonTokenFromSettings {
    if ($Sections.SelectedItem -ne $SettingsTab -or !$ShowCredentialSettings.IsChecked -or !$SavePatreonToken.IsEnabled) { return }
    $token = $PatreonTokenInput.Password.Trim()
    if (!$token) {
        $patreon.Notice = Get-BridgeText 'Cole o token de acesso do criador para conectar o Patreon.'
        Show-Status
        [void] $PatreonTokenInput.Focus()
        return
    }
    $patreon.SetupNotice = ''
    $stage = 'read'
    try {
        $saved = Read-PatreonConnection
        $stage = 'write'
        Write-PatreonConnection @{ token = $saved.token; id = $saved.id; title = $saved.title; pendingToken = $token }
    } catch {
        $failure = $_.Exception.GetBaseException()
        Write-BridgeEvent "patreon.token.$stage" 'storage-failed' -Failure $_
        $patreon.Notice = $patreon.SetupNotice = Get-BridgeText 'Falha ao salvar o token do Patreon ({0}, {1}, {2}).' @(
            $stage, $failure.GetType().Name, ('0x{0:X8}' -f $failure.HResult)
        )
        Show-Status
        return
    }
    $patreon.Pending = $true
    Write-BridgeEvent 'patreon.token.write' 'saved'
    $PatreonTokenInput.Clear()
    try { Start-PatreonCall 'campaigns' @{ token = $token } -Connect }
    catch {
        Write-BridgeEvent 'patreon.campaigns' 'start-failed' -Failure $_
        $patreon.Notice = $patreon.SetupNotice = Get-BridgeText 'O token foi salvo, mas a verificação do Patreon não iniciou.'
        Show-Status
    }
}

function Show-PatreonSettings {
    if ($Sections.SelectedItem -ne $SettingsTab -or !$ShowCredentialSettings.IsChecked) { return }
    if ($patreon.Job -or $patreon.Choosing -or $jobAgents.Discord -or $state.WebJob) { return }
    $actions = [ordered] @{}
    if ($patreon.Pending) { $actions[(Get-BridgeText 'Verificar token salvo')] = 'verify' }
    $actions[(Get-BridgeText 'Abrir portal de desenvolvedores do Patreon')] = 'portal'
    if ([IO.File]::Exists($patreonPath)) {
        if (!$patreon.Pending) { $actions[(Get-BridgeText 'Atualizar relatório do Patreon')] = 'refresh' }
        $actions[(Get-BridgeText 'Desconectar Patreon deste computador')] = 'disconnect'
    }
    $entry = Read-ConcordFields (Get-BridgeText 'Patreon') @(
        @{ Key = 'action'; Label = (Get-BridgeText 'Selecione uma ação…'); Choices = @($actions.Keys) }
    )
    if (!$entry) { return }
    try {
        switch ($actions[$entry.action]) {
            'portal' { Start-Process 'https://www.patreon.com/portal/registration/register-clients' }
            'verify' {
                $saved = Read-PatreonConnection
                if ($saved.pendingToken) { Start-PatreonCall 'campaigns' @{ token = $saved.pendingToken } -Connect }
            }
            'refresh' { [void] (Start-PatreonSnapshot) }
            'disconnect' {
                [IO.File]::Delete($patreonPath)
                $patreon.Pending = $false
                $patreon.SetupNotice = ''
                $patreon.Notice = Get-BridgeText 'Patreon desconectado deste computador.'
            }
        }
    } catch {
        $patreon.Notice = if ($patreon.Pending) { Get-BridgeText 'O token foi salvo, mas a verificação do Patreon não iniciou.' }
            else { Get-BridgeText 'Não foi possível configurar o Patreon.' }
    }
    Show-Status
}

function Format-PatreonSnapshot($Data, [string] $Campaign) {
    $sections = @(
        Get-BridgeText 'Campanha do Patreon: {0}' @($Campaign)
        ''
        Get-BridgeText 'Membros retornados pelo Patreon: {0}' @($Data.memberCount)
        Get-BridgeText 'Inscrições recentes com data disponível'
        if (!$Data.recentMembers.Count) { Get-BridgeText 'Nenhum registro com data disponível.' }
        foreach ($member in $Data.recentMembers) {
            $name = if ($member.name) { $member.name } else { Get-BridgeText 'Nome indisponível' }
            "$(([DateTimeOffset] $member.started).ToLocalTime().ToString('d')) · $name"
        }
        ''
        Get-BridgeText 'Última cobrança por membro'
        foreach ($count in $Data.chargeCounts) {
            $status = if ($count[0]) { $count[0] } else { Get-BridgeText 'Sem status de cobrança' }
            "$status · $($count[1])"
        }
        if (!$Data.recentCharges.Count) { Get-BridgeText 'Nenhum registro com data disponível.' }
        foreach ($charge in $Data.recentCharges) {
            $name = if ($charge.name) { $charge.name } else { Get-BridgeText 'Nome indisponível' }
            $status = if ($charge.charge) { $charge.charge } else { Get-BridgeText 'Sem status de cobrança' }
            "$(([DateTimeOffset] $charge.chargedAt).ToLocalTime().ToString('d')) · $name · $status"
        }
        ''
        Get-BridgeText 'Posts publicados recentemente'
        if (!$Data.recentPosts.Count) { Get-BridgeText 'Nenhum registro com data disponível.' }
        foreach ($post in $Data.recentPosts) {
            "$(([DateTimeOffset] $post.published).ToLocalTime().ToString('d')) · $($post.title)"
        }
    )
    $sections -join [Environment]::NewLine
}

function Receive-Patreon {
    $job = $patreon.Job
    if (!$job -or !$job.Call.Process.HasExited -or !$job.Call.Output.IsCompleted) { return }
    $patreon.Job = $null
    try {
        $data = ConvertFrom-Json $job.Call.Output.Result
        if ($data.error) { throw [string] $data.error }
        if (!$data -or $job.Call.Process.ExitCode) { throw 'patreon-unavailable' }
        if ($job.Action -eq 'campaigns') {
            if (!$data.campaigns.Count) { throw 'patreon-campaign' }
            $campaign = $data.campaigns[0]
            if ($data.campaigns.Count -gt 1) {
                $patreon.Choosing = $true
                $choices = [ordered] @{}
                foreach ($item in $data.campaigns) { $choices["$($item.title) · $($item.id)"] = $item }
                $selection = Read-ConcordFields (Get-BridgeText 'Conectar campanha do Patreon') @(
                    @{ Key = 'campaign'; Label = (Get-BridgeText 'Campanha do Patreon'); Choices = @($choices.Keys) }
                )
                if (!$selection) { $patreon.Notice = ''; return }
                $campaign = $choices[$selection.campaign]
            }
            $connection = @{ token = $job.Connection.token; id = $campaign.id; title = $campaign.title }
            Write-PatreonConnection $connection
            Write-BridgeEvent 'patreon.campaigns' 'campaign-confirmed'
            $patreon.Pending = $false
            $patreon.SetupNotice = ''
            Start-PatreonCall 'snapshot' $connection -Connect
        } elseif ($job.Action -eq 'cancellations-since') {
            if ($null -eq $data.cancelledCount) { throw 'patreon-history-unavailable' }
            $report = Get-BridgeText 'Membros que cancelaram uma assinatura paga no Patreon nesta semana: {0}.' @($data.cancelledCount)
            Add-BridgeAgentMessage 'discord-review' 'patreon' 'Patreon' $report -Session $job.Session
            $patreon.Notice = ''
        } elseif ($job.Action -eq 'members-since') {
            if ($null -eq $data.startedCount) { throw 'patreon-unavailable' }
            $report = @(
                Get-BridgeText 'Novos inscritos no Patreon nesta semana: {0}.' @($data.startedCount)
                if ($data.undatedCount) { Get-BridgeText 'O Patreon retornou {0} registros sem data de início. Eles ficaram fora da contagem.' @($data.undatedCount) }
            ) -join [Environment]::NewLine
            Add-BridgeAgentMessage 'discord-review' 'patreon' 'Patreon' $report -Session $job.Session
            $patreon.Notice = ''
        } else {
            if ($null -eq $data.memberCount) { throw 'patreon-unavailable' }
            $report = Format-PatreonSnapshot $data $job.Connection.title
            $path = Get-BridgeAgentHistory 'discord-review' $job.Session
            $previous = if ([IO.File]::Exists($path)) {
                (ConvertFrom-Json ([IO.File]::ReadAllText($path))) | Where-Object role -eq 'patreon' | Select-Object -Last 1
            }
            if ($report -cne $previous.content) {
                Add-BridgeAgentMessage 'discord-review' 'patreon' 'Patreon' $report -Session $job.Session
            }
            $patreon.Notice = if ($job.Connect) { Get-BridgeText 'Campanha do Patreon conectada.' }
                elseif (!$job.Quiet) { Get-BridgeText 'Relatório do Patreon atualizado.' } else { '' }
        }
        if ($job.Action -ne 'campaigns') { Write-BridgeEvent "patreon.$($job.Action)" 'completed' }
    } catch {
        $safeCode = if ($_.Exception.Message -cin 'patreon-auth','patreon-campaign','patreon-limit','patreon-members-forbidden','patreon-posts-forbidden','patreon-unavailable','patreon-history-unavailable') { $_.Exception.Message } else { 'failed' }
        Write-BridgeEvent "patreon.$($job.Action)" $safeCode -Failure $_
        $patreon.Notice = switch ($_.Exception.Message) {
            'patreon-auth' {
                $patreon.NextCheck = [DateTime]::MaxValue
                Get-BridgeText 'O Patreon recusou o acesso. Verifique ou substitua o token do criador.'
            }
            'patreon-campaign' { Get-BridgeText 'O Patreon não encontrou uma campanha de criador nesta conta.' }
            'patreon-limit' { Get-BridgeText 'O Patreon limitou as consultas. Tente novamente mais tarde.' }
            'patreon-members-forbidden' { Get-BridgeText 'O Patreon recusou a leitura dos membros. Confira a permissão campaigns.members.' }
            'patreon-history-unavailable' { Get-BridgeText 'O Patreon retornou um histórico incompleto. O Bridge não pôde confirmar a contagem de cancelamentos.' }
            'patreon-posts-forbidden' { Get-BridgeText 'O Patreon recusou a leitura dos posts. Confira a permissão campaigns.posts.' }
            default { Get-BridgeText 'Não foi possível consultar o Patreon. Confira a conexão.' }
        }
        if ($job.Connect -and $job.Action -eq 'snapshot') {
            $patreon.Notice = "$(Get-BridgeText 'Campanha do Patreon salva.') $($patreon.Notice)"
        }
        if ($job.Action -eq 'campaigns') { $patreon.SetupNotice = $patreon.Notice }
    } finally {
        $job.Call.Process.Dispose()
        $patreon.Choosing = $false
        Show-Status
    }
}

function Sync-PatreonSnapshot {
    if ($Sections.SelectedItem -eq $RoomTab -and $state.AgentView -eq 'discord-review' -and !$state.AgentSession -and
        !$state.AgentHistoryError -and !$patreon.Pending -and [DateTime]::UtcNow -ge $patreon.NextCheck -and [IO.File]::Exists($patreonPath)) {
        [void] (Start-PatreonSnapshot -Quiet)
    }
}

$PatreonSettings.Add_Click({ Show-PatreonSettings })
$SavePatreonToken.Add_Click({ Save-PatreonTokenFromSettings })
$PatreonTokenInput.Add_KeyDown({
    if ($_.Key -eq 'Return') { $_.Handled = $true; Save-PatreonTokenFromSettings }
})
