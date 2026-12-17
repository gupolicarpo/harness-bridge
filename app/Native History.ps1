$nativeHistoryJobs = @{}
$nativeFolderNodes = @{}
$nativeFolderResults = @{}
$nativeFolderSignatures = @{}
$nativeLabels = @{ claude = 'Claude Code'; codex = 'Codex' }
$nativeDrafts = @{}

function Show-NativeFolder([string] $Agent) {
    $folder = $nativeFolderNodes[$Agent]
    if (!$folder) { return }
    $result = $nativeFolderResults[$Agent]
    $matchingSessions = @($result.sessions | Where-Object { $_ -and (Test-SessionSearch $_.title $_.cwd) })
    $searching = [bool] $SessionSearch.Text.Trim()
    $status = if ($result.error) { $result.error }
        elseif (!$result) { (Get-BridgeText 'Carregando sessões…') }
        elseif (!$matchingSessions.Count) { if ($searching) { (Get-BridgeText 'Nenhum resultado') } else { (Get-BridgeText 'Nenhuma sessão recente') } }
    $rows = foreach ($session in $matchingSessions) {
        $key = "${Agent}:$($session.id)"
        [pscustomobject] @{ Session = $session; Key = $key; Pinned = $sidebar.pinned.ContainsKey($key)
            Unread = Test-SessionUnread $key $session.updated }
    }
    $signature = ConvertTo-Json -InputObject @($status, $searching, @($rows)) -Depth 5 -Compress
    if ($signature -ceq $nativeFolderSignatures[$Agent]) { return }
    $guard = $state.SyncingTree
    $state.SyncingTree = $true
    try {
        $folder.ItemsSource = [object[]] @(
            if ($status) { New-SessionNode $status }
            $ordered = @($rows | Where-Object Pinned) + @($rows | Where-Object { $_ -and !$_.Pinned })
            foreach ($row in $ordered) {
                $session = $row.Session
                $tag = @{ NativeAgent = $Agent; Id = $session.id; Title = $session.title; Folder = $session.cwd }
                New-SessionNode $session.title $tag $session.cwd $row.Key $row.Unread
            }
            if (!$searching) { New-SessionNode (Get-BridgeText '↻ Atualizar sessões') @{ NativeAgent = $Agent; Refresh = $true } }
        )
        $nativeFolderSignatures[$Agent] = $signature
        if ($state.NativeHistory -and $state.NativeHistory.NativeAgent -eq $Agent) {
            $current = $folder.Items | Where-Object { $_.Tag.Id -eq $state.NativeHistory.Id } | Select-Object -First 1
            if ($current) { $current.IsSelected = $true }
        }
    } finally { $state.SyncingTree = $guard }
}

function Start-NativeHistoryRead([string] $Agent, $Session = $null, [switch] $Quiet) {
    $key = if ($Session) { 'history' } else { $Agent }
    $previous = $nativeHistoryJobs[$key]
    if ($previous) {
        if (!$Session -or $Quiet) { return }
        if (!$previous.Process.HasExited) { $previous.Process.Kill() }
        $previous.Process.Dispose()
        $nativeHistoryJobs.Remove($key)
    }
    if ($Session) { $state.NextNativeHistoryRead = [DateTime]::UtcNow.AddSeconds(6) }
    try {
        $request = @{ action = 'native-list'; agent = $Agent; directory = $directory }
        if ($Session) { $request.action = 'native-read'; $request.id = $Session.Id }
        $nativeHistoryJobs[$key] = Start-RoomCall $request
        $nativeHistoryJobs[$key].Session = $Session
        $nativeHistoryJobs[$key].Quiet = [bool] $Quiet
        if ($Session) {
            $info = $nativeFolderResults[$Agent].sessions | Where-Object id -eq $Session.Id | Select-Object -First 1
            $nativeHistoryJobs[$key].Updated = [long] $info.updated
        }
        if ($Session -and !$Quiet) { $NativeHistoryStatus.Text = (Get-BridgeText 'Lendo o histórico local…') }
    } catch {
        if ($Session) {
            if (!$Quiet -or !$state.NativeHistoryPayload) { $NativeHistoryStatus.Text = $_.Exception.Message }
        }
        else { $nativeFolderResults[$Agent] = @{ error = $_.Exception.Message } }
    }
    if (!$Session -and !$nativeHistoryJobs.ContainsKey($Agent)) { Show-NativeFolder $Agent }
}

function Sync-OpenNativeHistory {
    $session = $state.NativeHistory
    if (!$session -or $state.NativeTurn -or $state.Reload -or $Sections.SelectedItem -ne $RoomTab -or
        $window.WindowState -eq 'Minimized' -or $nativeHistoryJobs.ContainsKey('history') -or
        [DateTime]::UtcNow -lt $state.NextNativeHistoryRead) { return }
    Start-NativeHistoryRead $session.NativeAgent $session -Quiet
}

function Add-NativeSessionFolders {
    foreach ($agent in 'codex','claude') {
        $folder = New-SessionNode $nativeLabels[$agent] $agent
        $header = [Windows.Controls.StackPanel]::new()
        $header.Orientation = 'Horizontal'
        $icon = [Windows.Controls.TextBlock]::new()
        $icon.FontFamily = [Windows.Media.FontFamily]::new('Segoe MDL2 Assets')
        $icon.Text = [string] [char] 0xE8B7
        $icon.Margin = '0,0,7,0'
        $label = $folder.Header
        $folder.Header = $null
        [void] $header.Children.Add($icon)
        [void] $header.Children.Add($label)
        $folder.Header = $header
        [Windows.Automation.AutomationProperties]::SetName($folder, $nativeLabels[$agent])
        $nativeFolderNodes[$agent] = $folder
        [void] $SessionTree.Items.Add($folder)
        Show-NativeFolder $agent
        $folder.Add_Expanded({ if ($_.Source -eq $this) { Start-NativeHistoryRead ([string] $this.Tag) } })
    }
}

function Open-NativeSession($Tag) {
    if ($state.NativeTurn) { return }
    if ($Tag.Refresh) { Start-NativeHistoryRead $Tag.NativeAgent; return }
    Close-BridgeAgent
    Close-NativeSession
    Stop-RoomSpeech
    $state.NativeHistory = $Tag
    $state.NativeHistoryPayload = $null
    $NativeHistoryTitle.Text = $Tag.Title
    $NativeHistoryLocation.Text = if ($Tag.Folder) {
        "$($nativeLabels[$Tag.NativeAgent]) · $($Tag.Folder)"
    } else { $nativeLabels[$Tag.NativeAgent] }
    $NativeHistoryMessages.ItemsSource = $null
    $NativeDraft.Text = [string] $nativeDrafts[$Tag.Id]
    $Sections.SelectedItem = $RoomTab
    $RoomBody.Visibility = 'Collapsed'
    $NativeHistoryPanel.Visibility = 'Visible'
    Start-NativeHistoryRead $Tag.NativeAgent $Tag
    Update-NativeComposer
}

function Close-NativeSession {
    if (!$state.NativeHistory -or $state.NativeTurn) { return }
    $nativeDrafts[$state.NativeHistory.Id] = $NativeDraft.Text
    $state.NativeHistory = $null
    $state.NativeHistoryPayload = $null
    $NativeHistoryMessages.ItemsSource = $null
    $NativeHistoryPanel.Visibility = 'Collapsed'
    $RoomBody.Visibility = 'Visible'
}

function Receive-NativeHistory {
    foreach ($key in @($nativeHistoryJobs.Keys)) {
        $job = $nativeHistoryJobs[$key]
        if (!$job.Process.HasExited -or !$job.Output.IsCompleted) { continue }
        $nativeHistoryJobs.Remove($key)
        try { $result = ConvertFrom-Json -InputObject $job.Output.Result }
        catch { $result = @{ error = (Get-BridgeText 'O harness não retornou um histórico legível.') } }
        finally { $job.Process.Dispose() }
        if ($key -ne 'history') {
            if (!$result.error -or !$nativeFolderResults[$key].sessions) { $nativeFolderResults[$key] = $result }
            Show-NativeFolder $key
            continue
        }
        if ($state.NativeHistory -ne $job.Session -or $state.NativeTurn) { continue }
        $state.NextNativeHistoryRead = [DateTime]::UtcNow.AddSeconds(6)
        if ($result.error) {
            if (!$job.Quiet -or !$state.NativeHistoryPayload) { $NativeHistoryStatus.Text = $result.error }
            continue
        }
        $payload = $job.Output.Result
        if ($Sections.SelectedItem -eq $RoomTab -and $window.WindowState -ne 'Minimized') {
            $agent = $job.Session.NativeAgent
            if (Set-SessionSeen "${agent}:$($job.Session.Id)" $job.Updated) { Show-NativeFolder $agent }
        }
        if ($job.Quiet -and $payload -ceq $state.NativeHistoryPayload) { continue }
        $state.NativeHistoryPayload = $payload
        $entries = @($result.messages | Where-Object { $_ })
        foreach ($entry in $entries) {
            if ($entry.role -eq 'user') { $entry.label = Get-BridgeText 'Você' }
        }
        $NativeHistoryMessages.ItemsSource = [object[]] $entries
        $NativeHistoryStatus.Text = (Get-BridgeText 'Sessão original · Atualização automática · Ctrl+Enter para enviar')
        if (!$entries.Count) { $NativeHistoryStatus.Text = (Get-BridgeText 'Aguardando mensagens de texto · Atualização automática') }
        if ($entries.Count) { $NativeHistoryMessages.ScrollIntoView($entries[-1]) }
    }
}

function Update-NativeComposer {
    $NativeSend.IsEnabled = [bool] ($state.NativeHistory -and !$state.NativeTurn -and $NativeDraft.Text.Trim())
    $NativeDraft.IsReadOnly = [bool] $state.NativeTurn
    $RefreshNativeHistory.IsEnabled = $BackToRoom.IsEnabled = !$state.NativeTurn
}

function Start-NativeTurn {
    if (!$NativeSend.IsEnabled) { return }
    $session = $state.NativeHistory
    $message = $NativeDraft.Text.Trim()
    $lock = $null
    try {
        $lockPath = Join-Path $directory "native-$($session.Id).lock"
        $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
        $state.NativeTurn = Start-RoomCall @{
            action = 'native-send'; agent = $session.NativeAgent; id = $session.Id
            directory = $directory; message = $message
        }
        $state.NativeTurn.Lock = $lock
        $NativeHistoryStatus.Text = (Get-BridgeText '{0} está trabalhando…' @(($nativeLabels[$session.NativeAgent])))
    } catch {
        if ($lock) { $lock.Dispose() }
        $NativeHistoryStatus.Text = (Get-BridgeText 'Não foi possível iniciar o envio. {0}' @(($_.Exception.Message)))
    }
    Update-NativeComposer
    Show-Status
}

function Receive-NativeTurn {
    $job = $state.NativeTurn
    if (!$job) { return }
    $session = $state.NativeHistory
    $finished = $false
    try {
        Read-NativeRoomCall $job $nativeLabels[$session.NativeAgent]
        if ($job.Output -or !$job.Process.HasExited) { return }
        $finished = $true
        if ($job.Result.error) { throw $job.Result.error }
        if (!$job.Result.reply -or $job.Result.session -ne $session.Id) { throw (Get-BridgeText 'O harness não confirmou a resposta na sessão original.') }
        $reply = [pscustomobject] @{ label = $nativeLabels[$session.NativeAgent]; content = $job.Result.reply }
        $question = [pscustomobject] @{ label = (Get-BridgeText 'Você'); content = $NativeDraft.Text.Trim() }
        $NativeHistoryMessages.ItemsSource = [object[]] @(@($NativeHistoryMessages.ItemsSource | Where-Object { $_ }) + $question + $reply)
        $NativeHistoryMessages.ScrollIntoView($reply)
        $NativeDraft.Clear()
        Read-RoomReply $session.NativeAgent $job.Result.reply
        Start-NativeHistoryRead $session.NativeAgent $session
    } catch {
        $finished = $true
        $NativeHistoryStatus.Text = (Get-BridgeText '{0} Atualize o histórico antes de tentar novamente.' @(($_.Exception.Message)))
        if (!$job.Process.HasExited) { $job.Process.Kill() }
    } finally {
        if ($finished) {
            $job.Process.Dispose()
            $job.Lock.Dispose()
            $state.NativeTurn = $null
            Update-NativeComposer
            Show-Status
        }
    }
}

$NativeSend.Add_Click({ Start-NativeTurn })
$NativeDraft.Add_TextChanged({ Update-NativeComposer })
$NativeDraft.Add_PreviewKeyDown({
    if ($_.Key -eq 'Enter' -and ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control)) {
        $_.Handled = $true
        Start-NativeTurn
    }
})
$RefreshNativeHistory.Add_Click({
    if ($state.NativeHistory) { Start-NativeHistoryRead $state.NativeHistory.NativeAgent $state.NativeHistory }
})
$BackToRoom.Add_Click({ Close-NativeSession; Sync-SessionTree })
