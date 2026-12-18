$watchScript = Join-Path $PSScriptRoot 'Bridge Mail Watch.ps1'
$discordScript = Join-Path $PSScriptRoot 'Bridge Discord Review.mjs'
$watchName = 'Harness Bridge - Email Watch'
$jobAgents = @{ MailStamp = 0; MailNotice = ''; MailStatus = ''; MailChecked = [DateTime]::MinValue; Discord = $null; DiscordNotice = '' }
$watchButton = New-BridgeAgentButton (Get-BridgeText 'Agendamento')
$discordButton = New-BridgeAgentButton (Get-BridgeText 'Configurar Discord')

function Get-MailWatchStatus {
    if ($state.MailSummaryNotice) { return $state.MailSummaryNotice }
    if ($jobAgents.MailNotice) { return $jobAgents.MailNotice }
    if (([DateTime]::UtcNow - $jobAgents.MailChecked).TotalSeconds -ge 10) {
        $job = Get-ScheduledTask -TaskName $watchName -ErrorAction SilentlyContinue
        $jobAgents.MailStatus = if (!$job -or $job.State -eq 'Disabled') { Get-BridgeText 'Agendamento pausado ou ainda não ativado.' }
            elseif ($job.State -eq 'Running') { Get-BridgeText 'Vigia consultando as caixas…' }
            else {
                $info = Get-ScheduledTaskInfo -TaskName $watchName -ErrorAction SilentlyContinue
                if ($info -and $info.LastRunTime.Year -gt 2000 -and $info.LastTaskResult) {
                    Get-BridgeText 'A última consulta agendada falhou. Consulte os relatórios do vigia.'
                } else { Get-BridgeText 'Todos os dias às 09:00, 18:00 e 22:00, no horário local.' }
            }
        $jobAgents.MailChecked = [DateTime]::UtcNow
    }
    return $jobAgents.MailStatus
}

function Invoke-MailWatchControl([string] $Mode, [string] $Session) {
    if ($jobAgents.MailProcess) { return }
    $jobAgents.MailNotice = ''
    $jobAgents.MailChecked = [DateTime]::MinValue
    try {
        $windowsPS = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
        $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "' + $watchScript +
            '" -Mode ' + $Mode + ' -NodePath "' + $node + '" -Language ' + $bridgeLanguage
        if ($Session -match '^[a-f0-9]{32}$') { $arguments += ' -Session ' + $Session }
        $parameters = @{ FilePath = $windowsPS; ArgumentList = $arguments; WindowStyle = 'Hidden'; PassThru = $true }
        if ($Mode -ne 'Run') { $parameters.Wait = $true }
        $process = Start-Process @parameters
        try {
            if ($Mode -ne 'Run' -and $process.ExitCode) { throw 'Scheduled task action failed.' }
            if ($Mode -eq 'Run') {
                $jobAgents.MailProcess = $process
                $jobAgents.MailNotice = Get-BridgeText 'Vigia consultando as caixas…'
            }
        } finally { if ($Mode -ne 'Run') { $process.Dispose() } }
    } catch { $jobAgents.MailNotice = Get-BridgeText 'Não foi possível controlar o agendamento.' }
    Show-Status
}

function Receive-MailWatch {
    $process = $jobAgents.MailProcess
    if (!$process -or !$process.HasExited) { return }
    $failed = $process.ExitCode
    $process.Dispose()
    $jobAgents.MailProcess = $null
    if (!$failed) { Sync-MailWatchHistory }
    $jobAgents.MailNotice = if ($failed) { Get-BridgeText 'A consulta falhou. Confira as conexões de e-mail.' } else { '' }
    Show-Status
}

function Show-MailWatchSettings {
    $actions = [ordered] @{}
    $actions[(Get-BridgeText 'Ativar horários do vigia')] = 'Install'
    $actions[(Get-BridgeText 'Pausar horários do vigia')] = 'Pause'
    $actions[(Get-BridgeText 'Consultar agora')] = 'Run'
    $data = Read-ConcordFields (Get-BridgeText 'Vigia de e-mails') @(
        @{ Key = 'mode'; Label = (Get-MailWatchStatus); Choices = @($actions.Keys) }
    )
    if ($data -and $actions.Contains($data.mode)) { Invoke-MailWatchControl $actions[$data.mode] }
}

function Start-DiscordReview([string] $Action, [string] $Question, [string] $Session, [hashtable] $ModelChoice, [switch] $QuestionAlreadyShown) {
    if ($jobAgents.Discord -or $state.WebJob) { return }
    $patreon.Notice = ''
    $lock = $null
    if (!$PSBoundParameters.ContainsKey('Session') -and $state.AgentView -eq 'discord-review') { $Session = $state.AgentSession }
    try {
        $lock = Open-BridgeMailLock
        $request = @{ action = $Action }
        $channel = $null
        if ($Action -eq 'review') {
            $request.connection = Read-BridgeMailConnection 'discordbot'
            $config = Read-ConversationPreferences (Join-Path $directory 'discord-review.json')
            $channel = [string] $config.channel
            if (!$request.connection) {
                $jobAgents.DiscordNotice = Get-BridgeText 'Conecte o bot em Configurar Discord para começar.'
                return
            }
            if ($channel -notmatch '^\d{17,20}$') {
                $channel = Select-DiscordReviewChannel
                if (!$channel) { return }
            }
            $request.channel = $channel
            $request.includeText = [bool] ($Question -and $Question -notmatch '^/(?:review|revisar)$')
            if ($request.includeText) {
                $request.question = $Question
                $historyPath = Get-BridgeAgentHistory 'discord-review' $Session
                if ([IO.File]::Exists($historyPath)) {
                    $past = ConvertFrom-Json ([IO.File]::ReadAllText($historyPath, [Text.Encoding]::UTF8))
                    $request.previous = @($past | Where-Object role -eq 'discord-query' | Select-Object -Last 4 -ExpandProperty content)
                    [array]::Reverse($request.previous)
                    if ($QuestionAlreadyShown) {
                        $sent = $past | Where-Object { $_.role -eq 'discord-review-query' -and $_.content -ceq $Question } | Select-Object -Last 1
                        if ($sent) {
                            $sent.role = 'discord-query'
                            Write-ConversationFile $historyPath (ConvertTo-Json -InputObject @($past) -Depth 4)
                        }
                    }
                }
            }
        }
        $call = Start-RoomCall $request -Script $discordScript
        $jobAgents.Discord = @{ Action = $Action; Call = $call; Lock = $lock; Session = $Session; ModelChoice = $ModelChoice; Question = $(if ($request.includeText) { $Question }) }
        $lock = $null
        if ($Action -eq 'review' -and $Question -and !$QuestionAlreadyShown) {
            Add-BridgeAgentMessage 'discord-review' 'discord-query' (Get-BridgeText 'Você') $Question -Session $Session
        }
        if ($Action -eq 'connect') { $discordButton.Content = Get-BridgeText 'Cancelar login' }
        $jobAgents.DiscordNotice = if ($Action -eq 'connect') { Get-BridgeText 'Conclua o login no navegador.' }
            else { Get-BridgeText 'Verificando mensagens do canal…' }
    } catch {
        Write-BridgeEvent "discord.$Action" 'start-failed' -Failure $_
        $jobAgents.DiscordNotice = Get-BridgeText 'Não foi possível iniciar a revisão do Discord.'
    }
    finally {
        if ($lock) { $lock.Dispose() }
        Show-Status
    }
}

function Select-DiscordReviewChannel {
    $data = Read-ConcordFields (Get-BridgeText 'Definir canal para revisão') @(
        @{ Key = 'channel'; Label = (Get-BridgeText 'Link ou ID do canal Discord') }
    )
    if (!$data) {
        $jobAgents.DiscordNotice = Get-BridgeText 'Escolha o canal para ler as mensagens.'
        return
    }
    $channel = $data.channel.Trim()
    if ($channel -match '^https://(?:www\.)?discord\.com/channels/\d{17,20}/(\d{17,20})(?:/\d{17,20})?/?$') {
        $channel = $Matches[1]
    }
    if ($channel -notmatch '^\d{17,20}$') {
        $jobAgents.DiscordNotice = Get-BridgeText 'Digite um ID de canal Discord válido.'
        return
    }
    $path = Join-Path $directory 'discord-review.json'
    Write-ConversationFile $path (ConvertTo-Json -InputObject @{ channel = $channel } -Compress)
    $jobAgents.DiscordNotice = Get-BridgeText 'Canal salvo para revisão.'
    return $channel
}

function Show-DiscordReviewSettings {
    if ($state.WebJob) { return }
    if ($jobAgents.Discord) {
        if ($jobAgents.Discord.Action -ne 'connect') { return }
        $job = $jobAgents.Discord
        if (!$job.Call.Process.HasExited) { $job.Call.Process.Kill() }
        $job.Call.Process.Dispose()
        $job.Lock.Dispose()
        $jobAgents.Discord = $null
        $jobAgents.DiscordNotice = Get-BridgeText 'Login cancelado.'
        $discordButton.Content = Get-BridgeText 'Configurar Discord'
        Show-Status
        return
    }
    $actions = [ordered] @{}
    $actions[(Get-BridgeText 'Conectar bot pelo Composio')] = 'connect'
    $actions[(Get-BridgeText 'Definir canal para revisão')] = 'channel'
    $actions[(Get-BridgeText 'Revisar canal agora')] = 'review'
    $settings = Read-ConcordFields (Get-BridgeText 'Moderação do Discord') @(
        @{ Key = 'action'; Label = (Get-BridgeText 'Selecione uma ação…'); Choices = @($actions.Keys) }
    )
    if (!$settings) { return }
    $action = $actions[$settings.action]
    if ($action -eq 'channel') {
        $null = Select-DiscordReviewChannel
        Show-Status
    } elseif ($action -in 'connect','review') { Start-DiscordReview $action }
}

function Receive-DiscordReview {
    $job = $jobAgents.Discord
    if (!$job -or !$job.Call.Process.HasExited -or !$job.Call.Output.IsCompleted) { return }
    $answerEvidence = $null
    try {
        $data = ConvertFrom-Json $job.Call.Output.Result
        if ($job.Action -eq 'review' -and $data.savedConnection) {
            Write-BridgeMailConnection 'discordbot' $data.savedConnection
        }
        if ($data.error -in 'discord-channel-forbidden','discord-channel-not-found','discord-channel-ambiguous','discord-author-ambiguous') { throw $data.error }
        if (!$data -or $data.error -or $job.Call.Process.ExitCode) { throw 'Discord request failed.' }
        if ($job.Action -eq 'connect') {
            if ($data.backend -ne 'composio-connect' -or !$data.accountId -or !$data.tokens.access_token) {
                throw 'Discord connection not confirmed.'
            }
            Write-BridgeMailConnection 'discordbot' $data
            $jobAgents.DiscordNotice = Get-BridgeText 'Bot conectado. Defina o canal para revisão.'
        } else {
            if ($null -eq $data.reviewed) { throw 'Discord did not confirm the review.' }
            if ($job.Question) {
                $answerEvidence = ConvertTo-Json -InputObject @{
                    channel = $data.channelName
                    requestedAuthor = $data.requestedAuthor
                    searchMode = $data.mode
                    scanned = $data.scanned
                    reviewed = $data.reviewed
                    textAvailable = $data.textAvailable
                    flags = @($data.flags)
                    excerpts = @($data.excerpts)
                } -Depth 4 -Compress
            } else {
                $report = @(
                    if ($data.channelName) { Get-BridgeText 'Canal consultado: {0}' @($data.channelName) }
                    Get-BridgeText 'Mensagens de usuários revisadas: {0}' @($data.reviewed)
                    if ($data.reviewed -and !$data.textAvailable) { Get-BridgeText 'O Discord não disponibilizou o texto das mensagens.' }
                    foreach ($flag in $data.flags) {
                        if ($flag.kind -eq 'mentions') { Get-BridgeText 'Menções em massa · mensagem {0}' @($flag.id) }
                        elseif ($flag.kind -eq 'repetition') { Get-BridgeText 'Texto repetido {0} vezes · mensagem {1}' @($flag.count, $flag.id) }
                    }
                    if (!$data.flags.Count) { Get-BridgeText 'Nenhum sinal encontrado pelas regras desta revisão.' }
                )
                Add-BridgeAgentMessage 'discord-review' 'assistant' (Get-BridgeText 'Moderação do Discord') ($report -join [Environment]::NewLine) -Session $job.Session
            }
            $jobAgents.DiscordNotice = ''
        }
    } catch {
        $safeCode = if ($_.Exception.Message -cin 'discord-channel-forbidden','discord-channel-not-found','discord-channel-ambiguous','discord-author-ambiguous') { $_.Exception.Message } else { 'failed' }
        Write-BridgeEvent "discord.$($job.Action)" $safeCode -Failure $_
        $message = switch ($_.Exception.Message) {
            'discord-channel-forbidden' { 'O Discord recusou o acesso ao canal. Confira o link e se o bot pode ver o canal e ler o histórico.' }
            'discord-channel-not-found' { 'O Discord não encontrou esse canal no servidor configurado. Use o link do canal de texto.' }
            'discord-channel-ambiguous' { 'Há mais de um canal com esse nome. Use o link do canal.' }
            'discord-author-ambiguous' { 'Há mais de um usuário com esse nome. Informe o @usuário ou o ID do Discord.' }
            default { 'O Composio não confirmou a operação no Discord. Confira a conexão e o acesso ao canal.' }
        }
        $jobAgents.DiscordNotice = Get-BridgeText $message
    }
    finally {
        $job.Call.Process.Dispose()
        $job.Lock.Dispose()
        $jobAgents.Discord = $null
        $discordButton.Content = Get-BridgeText 'Configurar Discord'
    }
    if ($answerEvidence) {
        Start-BridgeSpecialistCall 'discord-review' $answerEvidence.Substring(0, [Math]::Min($answerEvidence.Length, 12000)) -DiscordQuestion $job.Question -Session $job.Session -ModelChoice $job.ModelChoice
    } else { Show-Status }
}

function Sync-MailWatchHistory {
    if ($state.AgentView -ne 'mail-watch') { return }
    $stamp = [IO.File]::GetLastWriteTimeUtc((Get-BridgeAgentHistory 'mail-watch')).Ticks
    if ($jobAgents.MailStamp -ne $stamp) {
        if ($jobAgents.MailStamp) { $jobAgents.MailNotice = '' }
        $jobAgents.MailStamp = $stamp
        Refresh-BridgeAgentHistory 'mail-watch'
    }
    $AgentConversationStatus.Text = if ($state.AgentHistoryError) { $state.AgentHistoryError } else { Get-MailWatchStatus }
}

function Start-AgentReportSummary([string] $Agent, [string] $Command) {
    $notice = $bridgeAgents[$Agent].NoticeKey
    if ($Agent -eq 'discord-review' -and $jobAgents.Discord) {
        $state[$notice] = Get-BridgeText 'Aguarde a revisão do canal terminar.'
        Show-Status
        return
    }
    $reportRole = if ($Agent -eq 'mail-watch') { 'mail' } else { 'assistant' }
    $path = Get-BridgeAgentHistory $Agent
    $report = if ([IO.File]::Exists($path)) {
        (ConvertFrom-Json ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8))) |
            Where-Object { $_.role -eq $reportRole } | Select-Object -Last 1
    }
    if (!$report.content) {
        $state[$notice] = Get-BridgeText 'Faça uma consulta para gerar o primeiro relatório.'
        Show-Status
        return
    }
    $content = [string] $report.content
    Start-BridgeSpecialistCall $Agent $content.Substring(0, [Math]::Min($content.Length, 12000)) $Command
    if ($state.WebJob) { $AgentConversationDraft.Clear() }
}

function Invoke-BridgeModerationIntent([string] $Intent, [string] $Question, [string] $Session, [hashtable] $ModelChoice) {
    if ($Intent -ceq 'discord') {
        Start-DiscordReview 'review' $Question -Session $Session -ModelChoice $ModelChoice -QuestionAlreadyShown
        return
    }
    if ($Intent -cin 'patreon', 'patreon-weekly', 'patreon-cancellations') {
        [void] (Start-PatreonSnapshot -ThisWeek:($Intent -ceq 'patreon-weekly') -Cancellations:($Intent -ceq 'patreon-cancellations') -Session $Session)
        return
    }
    $patreon.Notice = ''
    $answer = Get-BridgeText 'Você quer consultar o Patreon ou o Discord? Diga qual serviço e o que deseja conferir.'
    Add-BridgeAgentMessage 'discord-review' 'discord-review-result' (Get-BridgeText 'Moderação do Discord') $answer -Session $Session
    Show-Status
}

Register-BridgeAgent -Id 'mail-watch' -Title 'Vigia de e-mails' -Icon 0xE823 -OpenLabel 'Abrir relatórios' -SettingsButton $watchButton `
    -Harnesses @('claude','codex','gemini','qwen','deepseek') -ModelAction 'report-summary' -NoticeKey 'MailSummaryNotice' `
    -ModelHint 'Use /resumir para enviar o último relatório ao modelo escolhido. A consulta por horário usa o Composio.' -Status { Get-MailWatchStatus } -Submit {
    param($text)
    $state.MailSummaryNotice = ''
    if ($text -match '^/(?:resumir|summarize)$') { Start-AgentReportSummary 'mail-watch' $text }
    elseif ($text -match '^/(?:rodar|run)$') {
        Invoke-MailWatchControl 'Run' $state.AgentSession
        $AgentConversationDraft.Clear()
    } else { $AgentConversationStatus.Text = Get-BridgeText 'Digite /rodar para consultar agora.' }
}
Register-BridgeAgent -Id 'discord-review' -Title 'Moderação do Discord' -Icon 0xEA18 -OpenLabel 'Abrir revisão do Discord' -SettingsButton $discordButton `
    -Harnesses @('claude','codex','gemini','qwen','deepseek') -ModelAction 'report-summary' -NoticeKey 'DiscordSummaryNotice' `
    -ModelHint 'Pergunte sobre o canal ou peça para checar o Patreon. Use /revisar para a revisão automática.' `
    -Status {
        if ($state.DiscordSummaryNotice) { $state.DiscordSummaryNotice }
        elseif ($jobAgents.Discord) { $jobAgents.DiscordNotice }
        elseif ($patreon.Notice) { $patreon.Notice }
        elseif ($jobAgents.DiscordNotice) { $jobAgents.DiscordNotice }
        elseif (![IO.File]::Exists((Get-BridgeMailPath 'discordbot'))) { Get-BridgeText 'Conecte o bot em Configurar Discord para começar.' }
        elseif (![IO.File]::Exists((Join-Path $directory 'discord-review.json'))) { Get-BridgeText 'Bot conectado. Defina o canal para revisão.' }
    } -Submit {
    param($text)
    $state.DiscordSummaryNotice = ''
    if ($text -match '^/(?:patreon|patreo)$') {
        if (Start-PatreonSnapshot) {
            Add-BridgeAgentMessage 'discord-review' 'discord-review-query' (Get-BridgeText 'Você') $text -Session $patreon.Job.Session
            $AgentConversationDraft.Clear()
        }
    } elseif ($text -match '^/(?:resumir|summarize)$') {
        $patreon.Notice = ''
        Start-AgentReportSummary 'discord-review' $text
    }
    elseif ($text -match '^/(?:review|revisar)$') {
        Start-DiscordReview 'review' $text
        if ($jobAgents.Discord.Action -eq 'review') { $AgentConversationDraft.Clear() }
    } else {
        $patreon.Notice = $jobAgents.DiscordNotice = ''
        Start-BridgeSpecialistCall 'discord-review' $text -ModerationIntent
        if ($state.WebJob.IntentQuestion) { $AgentConversationDraft.Clear() }
    }
}
$watchButton.Add_Click({ Show-MailWatchSettings })
$discordButton.Add_Click({ Show-DiscordReviewSettings })
