param(
    [ValidateSet('Install','Run','Pause')][string] $Mode = 'Run',
    [string] $NodePath,
    [ValidateSet('pt','en')][string] $Language = 'pt',
    [ValidatePattern('^[a-f0-9]{32}$')][string] $Session
)

$ErrorActionPreference = 'Stop'
$root = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HarnessBridge'
$directory = Join-Path $root 'room-runtime'
$jobName = 'Harness Bridge - Email Watch'
if (!$NodePath) { $NodePath = (Get-Command node.exe -CommandType Application).Source }

if ($Mode -eq 'Install') {
    $triggers = @(9,18,22 | ForEach-Object { New-ScheduledTaskTrigger -Daily -At ([DateTime]::Today.AddHours($_)) })
    $account = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $principal = New-ScheduledTaskPrincipal -UserId $account -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 4) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $windowsPS = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "' + $PSCommandPath +
        '" -Mode Run -NodePath "' + $NodePath + '" -Language ' + $Language
    $action = New-ScheduledTaskAction -Execute $windowsPS -Argument $arguments -WorkingDirectory $PSScriptRoot
    Register-ScheduledTask -TaskName $jobName -Action $action -Trigger $triggers -Principal $principal -Settings $settings -Force | Out-Null
    return
}
if ($Mode -eq 'Pause') {
    Disable-ScheduledTask -TaskName $jobName | Out-Null
    return
}

. (Join-Path $PSScriptRoot 'Bridge Local Storage.ps1')
. (Join-Path $PSScriptRoot 'Bridge Language.ps1')
. (Join-Path $PSScriptRoot 'Bridge Mail.ps1') -Headless
[void] [IO.Directory]::CreateDirectory($directory)
$cursorPath = Join-Path $directory 'agent-mail-watch-cursor.json'
$historyName = if ($Session) { "agent-mail-watch-$Session.json" } else { 'agent-mail-watch.json' }
$historyPath = Join-Path $directory $historyName

function Add-MailWatchReport([string] $Text) {
    $history = @(if ([IO.File]::Exists($historyPath)) {
        ConvertFrom-Json ([IO.File]::ReadAllText($historyPath, [Text.Encoding]::UTF8)) | ForEach-Object { $_ }
    })
    $entry = @{ role = 'mail'; label = (Get-BridgeText 'Vigia de e-mails')
        content = $Text; time = [DateTimeOffset]::UtcNow.ToString('o') }
    $messages = @(@($history | Where-Object { $_ }) + $entry | Select-Object -Last 90)
    Write-ConversationFile $historyPath (ConvertTo-Json -InputObject $messages -Depth 4)
}

$lock = $null
try {
    for ($retry = 0; !$lock -and $retry -lt 12; $retry++) {
        try { $lock = Open-BridgeMailLock }
        catch [IO.IOException] { Start-Sleep -Seconds 5 }
    }
    if (!$lock) { throw 'Mail connector busy.' }

    $started = [DateTime]::UtcNow
    $since = $started.AddHours(-24).ToString('o')
    if ([IO.File]::Exists($cursorPath)) {
        $cursor = ConvertFrom-Json ([IO.File]::ReadAllText($cursorPath))
        if ($cursor.since) { $since = [string] $cursor.since }
    }

    $sections = [Collections.Generic.List[string]]::new()
    $failed = $false
    $connected = 0
    foreach ($provider in $mailProviders.Keys) {
        try {
            $connection = Read-BridgeMailConnection $provider
            if (!$connection) { continue }
            $connected++
            $request = @{ action = 'watch'; provider = $provider; since = $since; connection = $connection }
            if ($connection.backend -eq 'composio') { $request.composio = Read-BridgeMailConnection 'composio' }
            $start = [Diagnostics.ProcessStartInfo]::new($NodePath, ('"' + $mailRunner + '"'))
            $start.WorkingDirectory = $PSScriptRoot
            $start.UseShellExecute = $false
            $start.CreateNoWindow = $true
            $start.RedirectStandardInput = $true
            $start.RedirectStandardOutput = $true
            $start.RedirectStandardError = $true
            $start.StandardOutputEncoding = [Text.Encoding]::UTF8
            $process = [Diagnostics.Process]::Start($start)
            try {
                $output = $process.StandardOutput.ReadToEndAsync()
                $errors = $process.StandardError.ReadToEndAsync()
                $inputBytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $request -Depth 8 -Compress))
                $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
                $process.StandardInput.Close()
                if (!$process.WaitForExit(90000)) {
                    $process.Kill()
                    throw 'Mailbox read timed out.'
                }
                $null = $errors.GetAwaiter().GetResult()
                $result = ConvertFrom-Json ($output.GetAwaiter().GetResult())
                if ($process.ExitCode -or !$result -or $result.error) { throw 'Mailbox read failed.' }
            } finally { $process.Dispose() }
            if ($result.savedConnection -and $connection.backend -eq 'composio-connect') {
                Write-BridgeMailConnection $provider $result.savedConnection
            }
            if ($result.refreshToken -and $result.refreshToken -cne $connection.refreshToken) {
                $connection.refreshToken = $result.refreshToken
                Write-BridgeMailConnection $provider $connection
            }
            $boxes = if ($null -ne $result.mailboxes) { $result.mailboxes }
                else { @{ mailbox = $mailProviders[$provider]; messages = $result.messages } }
            foreach ($box in $boxes) {
                $label = if ($provider -eq 'gmail' -and $box.mailbox -and $box.mailbox -ne 'Gmail') { "Gmail · $($box.mailbox)" }
                    elseif ($box.mailbox) { $box.mailbox } else { "Gmail $($box.number)" }
                if ($box.unavailable) {
                    $failed = $true
                    $lines = Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($label)
                } elseif ($box.messages.Count) {
                    $lines = Format-BridgeMailMessages $box.messages
                } else { $lines = Get-BridgeText 'Nenhuma mensagem não lida no intervalo.' }
                $sections.Add("$label" + [Environment]::NewLine + ($lines -join [Environment]::NewLine))
            }
        } catch {
            $failed = $true
            $sections.Add((Get-BridgeText 'Não foi possível consultar {0}. Reconecte a conta.' @($mailProviders[$provider])))
        }
    }
    $heading = Get-BridgeText 'Rodada automática · até oito mensagens não lidas por caixa'
    if (!$sections.Count) { $sections.Add((Get-BridgeText 'Conecte uma conta no agente E-mail para começar.')) }
    Add-MailWatchReport ($heading + [Environment]::NewLine + [Environment]::NewLine + ($sections -join ([Environment]::NewLine * 2)))
    if ($connected -and !$failed) {
        Write-ConversationFile $cursorPath (ConvertTo-Json -InputObject @{ since = $started.ToString('o') } -Compress)
    } else { exit 1 }
} finally {
    if ($lock) { $lock.Dispose() }
}
