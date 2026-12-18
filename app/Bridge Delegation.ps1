function Receive-BridgeDelegation($Frame) {
    $round = $state.Round
    $id = [string] $Frame.id
    $parent = [string] $Frame.parent
    $agent = [string] $Frame.agent
    if (!$round -or !$round.Delegation -or $id -notmatch '^[a-f0-9]{32}$' -or
        $agent -notin 'claude','codex','gemini','qwen','deepseek') { return }
    if ($parent -ne $state.ConversationId -and !$round.DelegateSessions.ContainsKey($parent)) { return }
    $stem = Get-ConversationStem $id
    $now = [DateTimeOffset]::UtcNow.ToString('o')
    $label = Get-BridgeText 'Delegação · {0}' @($round[$agent].Label)
    if ($Frame.kind -eq 'delegation-start') {
        if ($round.DelegateSessions.ContainsKey($id)) { return }
        $item = [Windows.Controls.ComboBoxItem]::new()
        $item.Tag = $id
        $item.Content = $label
        $preferences = @{ name = $label; parent = $parent; permissionProfile = 'read-only'
            delegation = @{ parent = $parent; projectMode = [bool] $round.ProjectMode } }
        foreach ($provider in 'claude','codex','gemini','qwen','deepseek') {
            $preferences["${provider}Model"] = $round[$provider].Model
            $preferences["${provider}Effort"] = $round[$provider].Effort
            $preferences["${provider}Active"] = $provider -eq $agent
        }
        $childHistory = @(@{ role = 'user'; label = (Get-BridgeText 'Você'); content = [string] $Frame.task; time = $now })
        Write-ConversationFile "$stem.json" (ConvertTo-Json -InputObject $childHistory -Depth 5 -Compress)
        Write-ConversationFile "$stem.settings.json" (ConvertTo-Json $preferences -Depth 5 -Compress)
        $round.DelegateSessions[$id] = @{ Agent = $agent; Parent = $parent; Running = $true }
        $state.ConversationParents[$id] = $parent
        [void] $ConversationPicker.Items.Add($item)
        if ($parent -eq $state.ConversationId) {
            Add-Message 'delegation' $label (Get-BridgeText 'Trabalhando na conversa filha…') -ChildRoom $id
        }
        Sync-SessionTree
        return
    }

    $child = $round.DelegateSessions[$id]
    if (!$child -or !$child.Running) { return }
    $reply = if ($Frame.cancelled) { Get-BridgeText 'Delegação cancelada.' }
        elseif ($Frame.failed -and $Frame.reason) { Get-BridgeText ([string] $Frame.reason) }
        elseif ($Frame.failed) { Get-BridgeText 'A conversa filha terminou sem resposta. Confira o harness e tente novamente.' }
        else { [string] $Frame.reply }
    $childHistory = @((Read-ConversationPreferences "$stem.json") | Where-Object { $_.role })
    $childHistory += @{ role = $agent; label = $round[$agent].Label; content = $reply; time = $now }
    Write-ConversationFile "$stem.json" (ConvertTo-Json -InputObject $childHistory -Depth 5 -Compress)
    $child.Running = $false
    if ($Frame.session -and (!$Frame.projectMode -or $Frame.workspace -ieq $state.Workspace)) {
        $mode = @{ ProjectMode = [bool] $Frame.projectMode; NativeTools = [bool] $Frame.nativeTools; PermissionProfile = $Frame.permissionProfile }
        $sessionPhase = if ($Frame.projectMode -and $agent -eq 'codex') { 2 } else { 1 }
        $key = Get-RoomSessionKey $agent $sessionPhase $Frame.model $Frame.effort $mode
        $entry = @{ id = $Frame.session; through = 1; replyIndex = $childHistory.Count - 1; tokenUsage = $Frame.tokenUsage }
        Write-ConversationFile "$stem.sessions.json" (ConvertTo-Json -InputObject @{ $key = $entry } -Depth 6 -Compress)
    }
    if ($parent -eq $state.ConversationId) {
        Add-Message 'delegation' $label $reply -ChildRoom $id
    } else {
        $parentPath = (Get-ConversationStem $parent) + '.json'
        $childHistory = @((Read-ConversationPreferences $parentPath) | Where-Object { $_.role })
        $childHistory += @{ role = 'delegation'; label = $label; content = $reply; time = $now; childRoom = $id }
        Write-ConversationFile $parentPath (ConvertTo-Json -InputObject $childHistory -Depth 5 -Compress)
    }
    Sync-SessionTree
}

function Complete-BridgeDelegations($Round) {
    foreach ($id in @($Round.DelegateSessions.Keys)) {
        $child = $Round.DelegateSessions[$id]
        if (!$child.Running) { continue }
        try {
            Receive-BridgeDelegation @{ kind = 'delegation-result'; id = $id; parent = $child.Parent; agent = $child.Agent
                failed = $true; cancelled = [bool] $Round.Cancelled }
        } catch { Write-BridgeEvent 'room.delegation' 'persist-failed' $child.Agent $_ }
    }
}

function Stop-BridgeDelegation {
    $round = $state.Round
    if (!$round -or !$round.Delegation -or $round.Cancelled) { return }
    $round.Cancelled = $true
    foreach ($call in $round.Pending.Values) {
        try {
            $stream = $call.Process.StandardInput.BaseStream
            $bytes = [Text.Encoding]::UTF8.GetBytes('{"cancel":true}' + [Environment]::NewLine)
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush()
        } catch { Write-BridgeEvent 'room.delegation' 'cancel-failed' 'room' $_ }
    }
    Update-AgentActivity
}

function Open-BridgeDelegatedRoom([string] $Id) {
    $item = $ConversationPicker.Items | Where-Object Tag -eq $Id | Select-Object -First 1
    if (!$item) {
        $state.Notice = Get-BridgeText 'A conversa filha não está mais disponível.'
        Show-Status
        return
    }
    if (!$state.Round -and $ConversationPicker.IsEnabled) {
        $ConversationPicker.SelectedItem = $item
        return
    }
    $path = (Get-ConversationStem $Id) + '.json'
    $childHistory = @(Read-ConversationPreferences $path)
    $preview = [Windows.Controls.TextBox]::new()
    $preview.IsReadOnly = $true
    $preview.TextWrapping = 'Wrap'
    $preview.VerticalScrollBarVisibility = 'Auto'
    $preview.Margin = '14'
    $preview.Text = ($childHistory | ForEach-Object { "$($_.label)`n$($_.content)" }) -join "`n`n"
    $dialog = [Windows.Window]::new()
    $dialog.Owner = $window
    $dialog.WindowStartupLocation = 'CenterOwner'
    $dialog.Title = [string] $item.Content
    $dialog.Width = 560
    $dialog.Height = 360
    $dialog.Background = $window.Background
    $dialog.Foreground = $window.Foreground
    $dialog.Content = $preview
    $timer = [Windows.Threading.DispatcherTimer]::new()
    $timer.Interval = [TimeSpan]::FromSeconds(1)
    $read = ${function:Read-ConversationPreferences}
    $timer.Add_Tick({
        $updated = (@(& $read $path) | ForEach-Object { "$($_.label)`n$($_.content)" }) -join "`n`n"
        if ($preview.Text -cne $updated) { $preview.Text = $updated; $preview.ScrollToEnd() }
    }.GetNewClosure())
    $dialog.Add_Closed({ $timer.Stop() }.GetNewClosure())
    $timer.Start()
    $dialog.Show()
}
