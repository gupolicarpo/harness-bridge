param([switch] $Headless)

$mailRunner = Join-Path $PSScriptRoot 'Bridge Mail.mjs'
$mailProviders = [ordered] @{ gmail = 'Gmail'; outlook = 'Outlook' }

function Get-BridgeMailPath([string] $Provider) {
    Join-Path (Split-Path -Parent $directory) "mail-$Provider.dpapi"
}

function Read-BridgeMailConnection([string] $Provider) {
    Read-BridgeProtectedRecord (Get-BridgeMailPath $Provider)
}

function Write-BridgeMailConnection([string] $Provider, $Connection) {
    Write-BridgeProtectedRecord (Get-BridgeMailPath $Provider) $Connection
}

function Open-BridgeMailLock {
    [IO.File]::Open((Join-Path (Split-Path -Parent $directory) 'mail.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
}

function Set-BridgeComposioKey {
    if ($Headless -or $Sections.SelectedItem -ne $SettingsTab -or !$ShowCredentialSettings.IsChecked) { return }
    $entry = Read-ConcordFields (Get-BridgeText 'Configurar Composio') @(
        @{ Key = 'key'; Label = (Get-BridgeText 'Chave de API do projeto Composio'); Secret = $true }
    )
    if (!$entry -or !$entry.key) { return }
    $previous = Read-BridgeMailConnection 'composio'
    $config = @{
        apiKey = $entry.key
        userId = if ($previous.userId) { $previous.userId } else { 'harness-bridge-' + [Guid]::NewGuid().ToString('N') }
    }
    Write-BridgeMailConnection 'composio' $config
    return $config
}

function Show-BridgeMailMenu([string] $ConnectProvider, [switch] $Credentials) {
    if ($Credentials -and ($Headless -or $Sections.SelectedItem -ne $SettingsTab -or !$ShowCredentialSettings.IsChecked)) { return }
    if ($state.MailJob.Mode -eq 'connect') {
        if ($ConnectProvider) { return }
        $job = $state.MailJob
        foreach ($call in $job.Calls.Values) {
            if (!$call.Process.HasExited) { $call.Process.Kill() }
            $call.Process.Dispose()
        }
        $job.Lock.Dispose()
        $state.MailJob = $null
        $state.Notice = Get-BridgeText 'Login cancelado.'
        if ($job.Settings) { $state.MailCredentialNotice = $state.Notice }
        Show-Status
        return
    }
    if ($ConnectProvider) {
        if (!$mailProviders.Contains($ConnectProvider)) { throw 'Provedor de e-mail inválido.' }
        $action = @{ Provider = $ConnectProvider; Kind = 'keyless' }
    } elseif ($Credentials) {
        $choices = [ordered] @{}
        foreach ($provider in $mailProviders.Keys) {
            $choices[(Get-BridgeText 'Conectar {0} diretamente' @($mailProviders[$provider]))] = $provider
        }
        $entry = Read-ConcordFields (Get-BridgeText 'Configurar OAuth') @(
            @{ Key = 'action'; Label = (Get-BridgeText 'Selecione uma ação…'); Choices = @($choices.Keys) }
        )
        if (!$entry -or !$choices[$entry.action]) { return }
        $action = @{ Provider = $choices[$entry.action]; Kind = 'direct' }
    } else {
        $actions = [ordered] @{}
        $actions[(Get-BridgeText 'Selecione uma ação…')] = $null
        $accountStatus = foreach ($provider in $mailProviders.Keys) {
            $name = $mailProviders[$provider]
            if ([IO.File]::Exists((Get-BridgeMailPath $provider))) {
                Get-BridgeText '{0} · Conexão salva' @($name)
            } else {
                Get-BridgeText '{0} · Sem conexão salva' @($name)
            }
        }
        foreach ($provider in $mailProviders.Keys) {
            $name = $mailProviders[$provider]
            $saved = [IO.File]::Exists((Get-BridgeMailPath $provider))
            if ($saved) {
                $actions[(Get-BridgeText 'Reconectar {0} pelo Composio' @($name))] = @{ Provider = $provider; Kind = 'keyless' }
                $actions[(Get-BridgeText 'Reconectar {0} pela chave do projeto Composio' @($name))] = @{ Provider = $provider; Kind = 'composio' }
                $actions[(Get-BridgeText 'Desconectar {0}' @($name))] = @{ Provider = $provider; Kind = 'disconnect' }
            } else {
                $actions[(Get-BridgeText 'Conectar {0} pelo Composio' @($name))] = @{ Provider = $provider; Kind = 'keyless' }
                $actions[(Get-BridgeText 'Conectar {0} pela chave do projeto Composio' @($name))] = @{ Provider = $provider; Kind = 'composio' }
            }
        }
        $actions[(Get-BridgeText 'Adicionar contas Gmail no Composio')] = @{ Kind = 'accounts' }
        $entry = Read-ConcordFields (Get-BridgeText 'E-mail') @(
            @{ Key = 'action'; Label = ($accountStatus -join [Environment]::NewLine); Choices = @($actions.Keys) }
        )
        if (!$entry) { return }
        $action = $actions[$entry.action]
        if (!$action) { return }
    }
    if ($action.Kind -eq 'accounts') {
        Start-Process 'https://dashboard.composio.dev'
        return
    }
    $provider = $action.Provider
    $lock = $null
    try {
        $lock = Open-BridgeMailLock
        if ($action.Kind -eq 'disconnect') {
            [IO.File]::Delete((Get-BridgeMailPath $provider))
            $state.Notice = Get-BridgeText '{0} desconectado deste computador.' @($mailProviders[$provider])
            return
        }
        $request = @{ action = 'connect'; provider = $provider }
        if ($action.Kind -eq 'keyless') {
            $request.action = 'connect-keyless'
        } elseif ($action.Kind -eq 'composio') {
            $composio = Read-BridgeMailConnection 'composio'
            if (!$composio) {
                $state.MailCredentialNotice = Get-BridgeText 'Adicione a chave do projeto Composio e tente conectar a conta novamente.'
                Show-BridgeSettings 'credentials'
                return
            }
            $request.action = 'composio-connect'
            $request.composio = $composio
        } elseif ($provider -eq 'gmail') {
            $picker = [Microsoft.Win32.OpenFileDialog]::new()
            $picker.Title = Get-BridgeText 'Selecione o arquivo OAuth Desktop baixado do Google'
            $picker.Filter = 'JSON (*.json)|*.json'
            if (!$picker.ShowDialog($window)) { return }
            $registration = (ConvertFrom-Json ([IO.File]::ReadAllText($picker.FileName))).installed
            if (!$registration.client_id) { throw (Get-BridgeText 'Selecione o arquivo OAuth Desktop baixado do Google') }
            $request.client = @{ id = $registration.client_id; secret = $registration.client_secret }
        } else {
            $entry = Read-ConcordFields (Get-BridgeText 'Conectar Outlook') @(
                @{ Key = 'id'; Label = (Get-BridgeText 'ID do aplicativo Microsoft (Application client ID)') }
            )
            if (!$entry -or !$entry.id) { return }
            $request.client = @{ id = $entry.id }
        }
        $call = Start-RoomCall $request -Script $mailRunner
        $state.MailJob = @{ Mode = 'connect'; Lock = $lock; Calls = @{ $provider = $call }; Settings = [bool] $Credentials }
        $lock = $null
        $state.Notice = Get-BridgeText 'Conclua o login no navegador.'
    } catch {
        $state.Notice = Get-BridgeText 'Não foi possível iniciar a conexão. {0}' @($_.Exception.Message)
        if ($Credentials) { $state.MailCredentialNotice = $state.Notice }
    } finally {
        if ($lock) { $lock.Dispose() }
        Show-Status
    }
}

function Start-BridgeMailSearch([string] $Query, [switch] $FromAgent) {
    $operation = 'search'
    $target = $null
    $fields = @{}
    if ($Query.Trim() -ieq 'help') {
        $state.Notice = Get-BridgeText '/email assunto · /email draft|send gmail|outlook destinatário | assunto | mensagem · /email folders gmail|outlook · /email trash|delete-folder gmail|outlook ID'
        Show-Status
        return
    }
    if ($Query.Trim() -match '(?s)^(draft|send|trash|folders|delete-folder)\s+(gmail|outlook)(?:\s+(.*))?$') {
        $operation = $Matches[1].ToLowerInvariant()
        $target = $Matches[2].ToLowerInvariant()
        $details = [string] $Matches[3]
        if ($operation -in 'draft','send') {
            $parts = $details -split '\|', 3
            if ($parts.Length -ne 3) {
                $state.Notice = "/email $operation $target destinatário | assunto | mensagem"
                Show-Status
                return
            }
            $fields = @{ to = $parts[0].Trim(); subject = $parts[1].Trim(); body = $parts[2].Trim() }
        } elseif ($operation -in 'trash','delete-folder') {
            $fields = @{ id = $details.Trim() }
        }
    } elseif (!$Query.Trim() -or $Query.Trim().Length -gt 150) {
        $state.Notice = Get-BridgeText 'Digite /email seguido de um assunto de até 150 caracteres.'
        Show-Status
        return
    }
    $lock = $roomLock = $null
    $calls = @{}
    $failures = [Collections.Generic.List[string]]::new()
    try {
        $lock = Open-BridgeMailLock
        if (!$FromAgent) { $roomLock = Open-RoomOperationLock }
        foreach ($provider in $mailProviders.Keys) {
            if ($target -and $provider -ne $target) { continue }
            try {
                $connection = Read-BridgeMailConnection $provider
                if (!$connection -or ($target -and $connection.backend -ne 'composio-connect')) { continue }
                if ($operation -in 'send','trash','delete-folder') {
                    $summary = if ($operation -eq 'send') {
                        Get-BridgeText 'Enviar pelo {0} para {1}?' @($mailProviders[$provider], $fields.to)
                    } elseif ($operation -eq 'trash') {
                        Get-BridgeText 'Mover a mensagem {0} do {1} para a lixeira?' @($fields.id, $mailProviders[$provider])
                    } else {
                        Get-BridgeText 'Excluir a pasta ou marcador {0} do {1}?' @($fields.id, $mailProviders[$provider])
                    }
                    $detail = if ($operation -eq 'send') { "`n`n$($fields.subject)`n`n$($fields.body)" } else { '' }
                    if ([Windows.MessageBox]::Show($window, ($summary + $detail), (Get-BridgeText 'E-mail'),
                            'YesNo', 'Question', 'No') -ne 'Yes') { return }
                }
                $request = @{
                    action = $operation; provider = $provider; connection = $connection; query = $Query; fields = $fields
                }
                if ($connection.backend -eq 'composio') { $request.composio = Read-BridgeMailConnection 'composio' }
                $call = Start-RoomCall $request -Script $mailRunner
                $call.Connection = $connection
                $calls[$provider] = $call
            } catch {
                $failures.Add((Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($mailProviders[$provider])))
            }
        }
        if (!$calls.Count) {
            $state.Notice = if ($failures.Count) { $failures -join ' ' } else { Get-BridgeText 'Conecte Gmail e Outlook pelo botão E-mail.' }
            return
        }
        $display = if ($target) { "/email $operation $target" } elseif ($FromAgent) { $Query } else { $Draft.Text.Trim() }
        if ($FromAgent) {
            Add-BridgeAgentMessage 'email' 'mail-query' (Get-BridgeText 'Você') $display
            $AgentConversationDraft.Clear()
        } else {
            Load-History
            Add-Message 'mail-query' (Get-BridgeText 'Você') $display
            $Draft.Clear()
            Save-ConversationPreferences
        }
        $state.MailJob = @{ Mode = 'search'; FromAgent = [bool] $FromAgent; Session = $state.AgentSession; Lock = $lock; RoomLock = $roomLock; Calls = $calls; Failures = $failures }
        $lock = $roomLock = $null
        $state.Notice = if ($target) { Get-BridgeText 'Processando a ação de e-mail…' } else { Get-BridgeText 'Pesquisando nas contas de e-mail…' }
    } catch {
        $state.Notice = Get-BridgeText 'Não foi possível iniciar a pesquisa de e-mail.'
    } finally {
        if ($lock) {
            foreach ($call in $calls.Values) {
                if (!$call.Process.HasExited) { $call.Process.Kill() }
                $call.Process.Dispose()
            }
            $lock.Dispose()
        }
        if ($roomLock) { $roomLock.Dispose() }
        Show-Status
    }
}

function Format-BridgeMailMessages($Messages) {
    foreach ($message in $Messages) {
        $date = if ($message.date) { ([DateTimeOffset] $message.date).ToLocalTime().ToString('yyyy-MM-dd HH:mm') }
            else { Get-BridgeText 'Data indisponível' }
        $id = if ($message.id) { " · $($message.id)" } else { '' }
        "• $date · $($message.from -replace '\s+', ' ') · $($message.subject -replace '\s+', ' ')$id"
    }
}

function Receive-BridgeMail {
    $job = $state.MailJob
    if (!$job) { return }
    foreach ($call in $job.Calls.Values) {
        if (!$call.Process.HasExited -or !$call.Output.IsCompleted) { return }
    }
    $sections = [Collections.Generic.List[string]]::new()
    foreach ($failure in $job.Failures) { $sections.Add($failure) }
    try {
        foreach ($provider in $mailProviders.Keys) {
            $call = $job.Calls[$provider]
            if (!$call) { continue }
            $name = $mailProviders[$provider]
            try {
                $result = ConvertFrom-Json $call.Output.Result
                if ($job.Mode -eq 'connect') {
                    if ($result.error) { throw (Get-BridgeText $result.error) }
                    $managed = $result.backend -eq 'composio' -and $result.accountId -and $result.authId
                    $keyless = $result.backend -eq 'composio-connect' -and $result.accountId -and $result.tokens.access_token
                    if (!$result.refreshToken -and !$managed -and !$keyless) { throw (Get-BridgeText 'A conexão não foi confirmada.') }
                    Write-BridgeMailConnection $provider $result
                    $state.Notice = if ($managed) {
                        Get-BridgeText '{0} conectado pelo Composio. Leitura confirmada. Envie /email assunto.' @($name)
                    } else { Get-BridgeText '{0} conectado. Envie /email assunto para buscar.' @($name) }
                    continue
                }
                if ($result.savedConnection -and $call.Connection.backend -eq 'composio-connect') {
                    Write-BridgeMailConnection $provider $result.savedConnection
                }
                if ($result.refreshToken -and $result.refreshToken -cne $call.Connection.refreshToken) {
                    $call.Connection.refreshToken = $result.refreshToken
                    Write-BridgeMailConnection $provider $call.Connection
                }
                if ($result.error) {
                    if ($call.Connection.backend -in 'composio','composio-connect') {
                        Write-BridgeEvent 'email.reply' 'connector-error' $provider
                        $sections.Add("$name · $($result.error)")
                        continue
                    }
                    throw (Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($name))
                }
                if (!$result) { throw (Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($name)) }
                if ($result.completed) {
                    $sections.Add((Get-BridgeText '{0} confirmou a ação de e-mail.' @($name)))
                    continue
                }
                if ($null -ne $result.mailboxes) {
                    foreach ($box in $result.mailboxes) {
                        $label = if ($box.mailbox) { "Gmail · $($box.mailbox -replace '\s+', ' ')" }
                            else { "Gmail $($box.number)" }
                        $lines = if ($box.unavailable) { Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($label) }
                            elseif ($box.messages.Count) { Format-BridgeMailMessages $box.messages }
                            else { Get-BridgeText 'Nenhuma mensagem encontrada.' }
                        $sections.Add($label + [Environment]::NewLine + ($lines -join [Environment]::NewLine))
                    }
                    continue
                }
                $lines = @(
                    foreach ($folder in $result.folders) { "• $($folder.name -replace '\s+', ' ') · $($folder.id)" }
                    Format-BridgeMailMessages $result.messages
                )
                if (!$lines.Count) { $lines = @(Get-BridgeText 'Nenhuma mensagem encontrada.') }
                $sections.Add($name + [Environment]::NewLine + ($lines -join [Environment]::NewLine))
            } catch {
                Write-BridgeEvent "email.$($job.Mode)" 'failed' $provider $_
                if ($job.Mode -eq 'connect') {
                    $state.Notice = Get-BridgeText 'Não foi possível conectar {0}. {1}' @($name, $_.Exception.Message)
                } else {
                    $sections.Add((Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($name)))
                }
            }
        }
        if ($job.Mode -eq 'search') {
            $reply = $sections -join ([Environment]::NewLine * 2)
            if ($job.FromAgent) {
                Add-BridgeAgentMessage 'email' 'mail' (Get-BridgeText 'E-mail') $reply -Session $job.Session
            } else {
                Add-Message 'mail' (Get-BridgeText 'E-mail') $reply
            }
            $state.Notice = ''
        }
    } finally {
        foreach ($call in $job.Calls.Values) { $call.Process.Dispose() }
        if ($job.RoomLock) { $job.RoomLock.Dispose() }
        $job.Lock.Dispose()
        $state.MailJob = $null
        if ($job.Settings) { $state.MailCredentialNotice = $state.Notice }
        Show-Status
    }
}

if (!$Headless) {
    $MailAccounts.Add_Click({ Show-BridgeMailMenu })
    $MailCredentials.Add_Click({
        Show-BridgeMailMenu -Credentials
    })
    $ComposioCredentials.Add_Click({
        $lock = $null
        try {
            $lock = Open-BridgeMailLock
            if (Set-BridgeComposioKey) {
                $state.MailCredentialNotice = Get-BridgeText 'Chave do Composio salva neste computador.'
            }
        } catch { $state.MailCredentialNotice = Get-BridgeText 'Não foi possível salvar a chave do Composio.' }
        finally { if ($lock) { $lock.Dispose() } }
        Show-Status
    })
}
