$sidebarDirectory = if ($TestWorkspace) { $workspaceRoot } else { $directory }
$sidebarPath = Join-Path $sidebarDirectory 'session-sidebar.json'
$sidebar = @{ since = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); pinned = @{}; seen = @{}; archived = @{} }

function Save-SessionSidebar([switch] $ThrowOnFailure) {
    try { Write-ConversationFile $sidebarPath (ConvertTo-Json $sidebar -Depth 4 -Compress) }
    catch {
        if ($ThrowOnFailure) { throw }
        $state.Notice = (Get-BridgeText 'Não foi possível salvar as preferências da barra lateral.')
        Show-Status
    }
}

function Initialize-SessionSidebar {
    $saved = Read-ConversationPreferences $sidebarPath
    if (!$saved.since) { Save-SessionSidebar; return }
    $sidebar.since = [long] $saved.since
    foreach ($name in 'pinned','seen','archived') {
        foreach ($entry in $saved.$name.PSObject.Properties) { $sidebar[$name][$entry.Name] = $entry.Value }
    }
}

function Get-BridgeSessionKey([string] $Id) {
    return 'bridge:' + [IO.Path]::GetFileName((Get-ConversationStem $Id))
}

function Get-BridgeSessionUpdated([string] $Id) {
    $path = (Get-ConversationStem $Id) + '.json'
    if ([IO.File]::Exists($path)) { return ([DateTimeOffset] [IO.File]::GetLastWriteTimeUtc($path)).ToUnixTimeMilliseconds() }
    return 0
}

function Test-SessionUnread([string] $Key, [long] $Updated) {
    $seen = if ($sidebar.seen.ContainsKey($Key)) { [long] $sidebar.seen[$Key] } else { $sidebar.since }
    return $Updated -gt $seen
}

function Set-SessionSeen([string] $Key, [long] $Updated) {
    if (Test-SessionUnread $Key $Updated) {
        $sidebar.seen[$Key] = $Updated
        Save-SessionSidebar
        return $true
    }
    return $false
}

function Test-SessionSearch([string] $Title, [string] $Folder) {
    $query = $SessionSearch.Text.Trim()
    return !$query -or "$Title`n$Folder".IndexOf($query, [StringComparison]::OrdinalIgnoreCase) -ge 0
}

function New-SessionNode([string] $Title, $Tag = $null, [string] $Folder = '', [string] $Key = '', [bool] $Unread = $false, [bool] $Archived = $false) {
    $item = [Windows.Controls.TreeViewItem]::new()
    $label = [Windows.Controls.TextBlock]::new()
    $label.TextTrimming = 'CharacterEllipsis'
    $item.Header = $label
    $item.Tag = $Tag
    $item.ToolTip = if ($Folder) { "$Title`n$Folder" } else { $Title }
    $name = $Title
    if ($Key -and $sidebar.pinned.ContainsKey($Key)) {
        $pin = [Windows.Documents.Run]::new('★ ')
        $pin.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#F4C676')
        $label.Inlines.Add($pin)
        $name += ', fixada'
    }
    if ($Key) {
        $dot = [Windows.Documents.Run]::new('● ')
        $color = if ($Unread) { '#FADC69' } else { '#AEC6FF' }
        $dot.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString($color)
        $label.Inlines.Add($dot)
        if ($Unread) { $name += (Get-BridgeText ', não lida') }
        $status = if ($Unread) { (Get-BridgeText 'Não lida') } else { (Get-BridgeText 'Lida') }
        $item.ToolTip += "`n$status"
        [Windows.Automation.AutomationProperties]::SetHelpText($item, $status)
    }
    $label.Inlines.Add([Windows.Documents.Run]::new($Title))
    [Windows.Automation.AutomationProperties]::SetName($item, $name)
    if ($Key) {
        $item.ToolTip += "`n" + (Get-BridgeText 'Clique com o botão direito para gerenciar a sessão.')
        $menu = [Windows.Controls.ContextMenu]::new()
        $action = [Windows.Controls.MenuItem]::new()
        $action.Header = if ($sidebar.pinned.ContainsKey($Key)) { (Get-BridgeText 'Desafixar conversa') } else { (Get-BridgeText 'Fixar conversa') }
        $action.Tag = $Key
        $action.Add_Click({
            $key = [string] $this.Tag
            if ($sidebar.pinned.ContainsKey($key)) { $sidebar.pinned.Remove($key) }
            else { $sidebar.pinned[$key] = $true }
            Save-SessionSidebar
            if ($key.StartsWith('bridge:')) { Sync-SessionTree }
            else { Show-NativeFolder ($key.Split(':')[0]) }
        })
        if (!$Archived) { [void] $menu.Items.Add($action) }
        foreach ($operation in $(if ($Archived) { 'unarchive' } else { 'archive' }), 'delete') {
            $manage = [Windows.Controls.MenuItem]::new()
            $manage.Header = switch ($operation) {
                'archive' { Get-BridgeText 'Arquivar sessão' }
                'unarchive' { Get-BridgeText 'Restaurar sessão' }
                'delete' { Get-BridgeText 'Excluir sessão…' }
            }
            $manage.Tag = @{ Operation = $operation; Session = $Tag; Title = $Title; Key = $Key }
            $manage.Add_Click({ Invoke-SessionManagement $this.Tag })
            [void] $menu.Items.Add($manage)
        }
        $item.ContextMenu = $menu
    }
    return $item
}

function Invoke-SessionManagement($Action) {
    if (!$ConversationPicker.IsEnabled -or $state.SessionManagement) { return }
    if ($Action.Operation -eq 'delete') {
        $message = if ($Action.Key.StartsWith('bridge:')) {
            Get-BridgeText 'Excluir permanentemente o histórico e o rascunho de “{0}” no Bridge? As subsessões serão preservadas.' @($Action.Title)
        } elseif ($Action.Session.NativeAgent -eq 'codex') {
            Get-BridgeText 'Excluir permanentemente “{0}” do Codex e as sessões que ele criou a partir dela?' @($Action.Title)
        } else {
            Get-BridgeText 'Excluir permanentemente o histórico local de “{0}” no Claude Code?' @($Action.Title)
        }
        if ([Windows.MessageBox]::Show($window, $message, (Get-BridgeText 'Excluir sessão…'),
            'YesNo', 'Warning', 'No') -ne 'Yes') { return }
    }
    try {
        if (!$ConversationPicker.IsEnabled -or $state.SessionManagement) { return }
        if ($Action.Key.StartsWith('bridge:')) { Update-BridgeRoomSession $Action }
        else { Start-NativeSessionManagement $Action }
    } catch { Show-SessionManagementError $_.Exception.Message }
}

function Show-SessionManagementError([string] $Detail) {
    [void] [Windows.MessageBox]::Show($window, (Get-BridgeText $Detail), (Get-BridgeText 'Não foi possível gerenciar a sessão.'), 'OK', 'Error')
}

function Sync-SessionSidebar {
    if ($SessionSidebar.Visibility -ne 'Visible' -or $window.WindowState -eq 'Minimized' -or
        $Sections.SelectedItem -ne $RoomTab -or $state.Reload) { return }
    if ($state.ConversationId -and !$state.NativeHistory -and !$state.Round) {
        $id = $state.ConversationId
        $key = Get-BridgeSessionKey $id
        $updated = Get-BridgeSessionUpdated $id
        if (Test-SessionUnread $key $updated) {
            Load-History
            Refresh-Room
            $null = Set-SessionSeen $key $updated
        }
    }
    Sync-SessionTree
    Start-NativeHistoryRead 'codex'
    Start-NativeHistoryRead 'claude'
}
