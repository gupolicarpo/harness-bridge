function Write-ConversationFile([string] $Path, [string] $Text) {
    $temporary = $Path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, $Text, [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally { [IO.File]::Delete($temporary) }
}

function Read-ConversationPreferences([string] $Path) {
    if ([IO.File]::Exists($Path)) {
        try { return ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)) }
        catch { $state.Notice = 'Não foi possível ler as preferências salvas desta conversa.' }
    }
}

function Get-ConversationStem([string] $Id) {
    if ($Id -eq 'original') { return $state.ConversationBase }
    return "$($state.ConversationBase).$Id"
}

function Save-ConversationPreferences([string] $Name = $ConversationPicker.SelectedItem.Content) {
    if (!$state.ConversationId -or $state.LegacyModels) { return }
    $preferences = @{
        name = $Name
        draft = $Draft.Text
        draftAttachments = @($state.Attachments)
        claudeModel = Get-ModelId $Claude
        codexModel = Get-ModelId $Codex
        claudeEffort = $ClaudeEffort.SelectedValue
        codexEffort = $CodexEffort.SelectedValue
        permissionProfile = $PermissionProfile.SelectedValue
    }
    if ($state.RestoreEfforts) {
        $preferences.claudeEffort = $state.RestoreEfforts.claude
        $preferences.codexEffort = $state.RestoreEfforts.codex
    }
    if ($state.ConversationParents -and $state.ConversationParents[$state.ConversationId]) {
        $preferences.parent = $state.ConversationParents[$state.ConversationId]
    }
    Write-ConversationFile ((Get-ConversationStem $state.ConversationId) + '.settings.json') (ConvertTo-Json $preferences -Depth 4 -Compress)
}

function Select-ConversationModel($Picker, [string] $Id) {
    $item = $Picker.Items | Where-Object Tag -eq $Id | Select-Object -First 1
    if ($item) { $Picker.SelectedItem = $item }
    else { $Picker.SelectedIndex = -1; $Picker.Text = $Id }
}

function Open-Conversation([string] $Id) {
    Stop-RoomSpeech
    $state.ConversationId = $Id
    $state.LastDispatch = $null
    $stem = Get-ConversationStem $Id
    $state.HistoryPath = "$stem.json"
    $state.Revision = $null
    $state.Notice = ''
    $state.LegacyModels = $null
    $state.RestoreEfforts = $null
    Load-History
    $saved = Read-ConversationPreferences "$stem.settings.json"
    $Draft.Text = [string] $saved.draft
    $state.Attachments = @($saved.draftAttachments | Where-Object { $_ -and $_.id })
    Refresh-Attachments
    $ProjectMode.IsChecked = $false
    $NativeTools.IsChecked = $false
    $PermissionProfile.SelectedValue = if ($saved.permissionProfile -in 'harness','default','read-only','review','workspace') {
        $saved.permissionProfile
    } else { 'harness' }
    $FollowUp.IsChecked = $false
    $ClaudeActive.IsChecked = $CodexActive.IsChecked = $true
    Select-ConversationModel $Claude $(if ($saved.claudeModel) { $saved.claudeModel } else { 'sonnet' })
    Select-ConversationModel $Codex $(if ($saved.codexModel) { $saved.codexModel } else { 'gpt-6.1-terra' })
    $ClaudeEffort.SelectedIndex = $CodexEffort.SelectedIndex = 0
    if ($saved.claudeEffort -or $saved.codexEffort) {
        $state.RestoreEfforts = @{ claude = $saved.claudeEffort; codex = $saved.codexEffort }
    }
    if (!$saved -and $Id -eq 'original' -and $state.History.Count) {
        $state.LegacyModels = @{}
        foreach ($agent in 'claude','codex') {
            $message = $state.History | Where-Object role -eq $agent | Select-Object -First 1
            if ($message) { $state.LegacyModels[$agent] = ($message.label -split ' · ')[1] }
        }
    }
    if ($state.CatalogLoaded) { Restore-ConversationModels }
    Refresh-Room
    Show-Status
}

function Load-ConversationList([string] $Preferred = '') {
    $state.ConversationBase = (Get-RoomHistoryPath $state.Workspace) -replace '\.json$', ''
    $selectedPath = $state.ConversationBase + '.selected'
    $selected = if ($Preferred) { $Preferred } elseif ([IO.File]::Exists($selectedPath)) { [IO.File]::ReadAllText($selectedPath).Trim() }
    $state.ConversationId = $null
    $state.ConversationParents = @{}
    $ConversationPicker.Items.Clear()
    $original = Read-ConversationPreferences ($state.ConversationBase + '.settings.json')
    $first = [Windows.Controls.ComboBoxItem]::new()
    $first.Tag = 'original'
    $first.Content = if ($original.name) { $original.name } elseif ([IO.File]::Exists($state.ConversationBase + '.json')) { 'Conversa anterior' } else { 'Conversa principal' }
    $null = $ConversationPicker.Items.Add($first)
    $baseName = [IO.Path]::GetFileName($state.ConversationBase)
    $pattern = '^' + [regex]::Escape($baseName) + '\.([a-f0-9]{32})\.settings\.json$'
    foreach ($file in Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($state.ConversationBase)) -Filter "$baseName.*.settings.json" | Sort-Object CreationTime) {
        if ($file.Name -notmatch $pattern) { continue }
        $id = $Matches[1]
        $preferences = Read-ConversationPreferences $file.FullName
        $item = [Windows.Controls.ComboBoxItem]::new()
        $item.Tag = $id
        $item.Content = if ($preferences.name) { $preferences.name } else { 'Conversa' }
        if ($preferences.parent) { $state.ConversationParents[$id] = [string] $preferences.parent }
        $null = $ConversationPicker.Items.Add($item)
    }
    if (!$selected) { $selected = 'original' }
    $item = $ConversationPicker.Items | Where-Object Tag -eq $selected | Select-Object -First 1
    $ConversationPicker.SelectedItem = if ($item) { $item } else { $first }
}

function Restore-ConversationModels {
    if ($state.LegacyModels) {
        foreach ($pair in @(@{ Agent = 'claude'; Picker = $Claude }, @{ Agent = 'codex'; Picker = $Codex })) {
            $label = $state.LegacyModels[$pair.Agent]
            if (!$label) { continue }
            $key = $label -replace '(?i)^GPT', '' -replace '[^a-zA-Z0-9]', ''
            $model = $state.Models[$pair.Agent] | Where-Object {
                ($_.name -replace '(?i)^GPT', '' -replace '[^a-zA-Z0-9]', '') -eq $key -or
                ($_.id -replace '(?i)^GPT', '' -replace '[^a-zA-Z0-9]', '') -eq $key
            } | Select-Object -First 1
            if ($model) { Select-ConversationModel $pair.Picker $model.id }
            else { $state.Notice = "Não foi possível localizar $label no catálogo. Escolha o modelo antes de enviar." }
        }
        $state.LegacyModels = $null
    }
    if (!$state.RestoreEfforts) { return }
    foreach ($pair in @(@{ Picker = $ClaudeEffort; Level = $state.RestoreEfforts.claude },
                        @{ Picker = $CodexEffort; Level = $state.RestoreEfforts.codex })) {
        if (!$pair.Level) { continue }
        if (@($pair.Picker.Items | Where-Object Tag -eq $pair.Level).Count) { $pair.Picker.SelectedValue = $pair.Level }
        else { $state.Notice = 'Um nível de esforço salvo está indisponível. O app selecionou Padrão.' }
    }
    $state.RestoreEfforts = $null
}

$ConversationPicker.Add_SelectionChanged({
    $id = [string] $ConversationPicker.SelectedItem.Tag
    if (!$id -or $id -eq $state.ConversationId) { return }
    if ($state.ConversationId) {
        # The selection already points at the new item. Save the previous room with its existing name.
        $previousName = ($ConversationPicker.Items | Where-Object Tag -eq $state.ConversationId | Select-Object -First 1).Content
        Save-ConversationPreferences $previousName
    }
    Open-Conversation $id
    Write-ConversationFile ($state.ConversationBase + '.selected') $id
})
if (!$state.ConversationParents) { $state.ConversationParents = @{} }

# Sessions and sub-sessions: each conversation may carry a "parent" id in its settings file.
# The hidden ConversationPicker stays the source of truth; the right sidebar tree mirrors it.
function New-RoomSession([switch] $Sub) {
    if (!$NewConversation.IsEnabled) { return }
    $parent = ''
    if ($Sub) {
        if (!$state.ConversationId) { return }
        # Keep two levels: a sub-session created from another sub-session goes under the same session.
        $parent = if ($state.ConversationParents[$state.ConversationId]) { $state.ConversationParents[$state.ConversationId] } else { $state.ConversationId }
    }
    $title = if ($Sub) { 'Nova subsessão' } else { 'Nova sessão' }
    $entry = Read-ConcordFields $title @(@{ Key = 'name'; Label = $(if ($Sub) { 'Nome da subsessão' } else { 'Nome da sessão' }) })
    if (!$entry -or !$entry.name) { return }
    $item = [Windows.Controls.ComboBoxItem]::new()
    $item.Tag = [Guid]::NewGuid().ToString('N')
    $item.Content = $entry.name.Substring(0, [Math]::Min(70, $entry.name.Length))
    $preferences = @{ name = $item.Content; claudeModel = Get-ModelId $Claude; codexModel = Get-ModelId $Codex
        claudeEffort = $ClaudeEffort.SelectedValue; codexEffort = $CodexEffort.SelectedValue }
    if ($parent) {
        $preferences.parent = $parent
        $state.ConversationParents[$item.Tag] = $parent
    }
    Write-ConversationFile ((Get-ConversationStem $item.Tag) + '.settings.json') (ConvertTo-Json $preferences -Compress)
    $null = $ConversationPicker.Items.Add($item)
    $ConversationPicker.SelectedItem = $item
}

function Sync-SessionTree {
    if (!$SessionTree) { return }
    $state.SyncingTree = $true
    try {
        $signature = @($ConversationPicker.Items | ForEach-Object {
            "$($_.Tag)=$($_.Content)>$($state.ConversationParents[[string] $_.Tag])"
        }) -join '|'
        if ($signature -ne $state.SessionTreeSignature -or !$state.SessionNodes) {
            $state.SessionTreeSignature = $signature
            $state.SessionNodes = @{}
            $SessionTree.Items.Clear()
            foreach ($entry in $ConversationPicker.Items) {
                $node = [Windows.Controls.TreeViewItem]::new()
                $node.Tag = [string] $entry.Tag
                $label = [Windows.Controls.TextBlock]::new()
                $label.Text = [string] $entry.Content
                $label.TextTrimming = [Windows.TextTrimming]::CharacterEllipsis
                $node.Header = $label
                $node.ToolTip = [string] $entry.Content
                $state.SessionNodes[$node.Tag] = $node
            }
            foreach ($entry in $ConversationPicker.Items) {
                $id = [string] $entry.Tag
                $parent = [string] $state.ConversationParents[$id]
                # Only nest under a top-level session, so corrupted parent chains can never hide a node.
                $nest = $parent -and $parent -ne $id -and $state.SessionNodes.ContainsKey($parent) -and
                        !$state.ConversationParents[$parent]
                if ($nest) { $null = $state.SessionNodes[$parent].Items.Add($state.SessionNodes[$id]) }
                else { $null = $SessionTree.Items.Add($state.SessionNodes[$id]) }
            }
        }
        if ($state.ConversationId -and $state.SessionNodes.ContainsKey([string] $state.ConversationId)) {
            $current = $state.SessionNodes[[string] $state.ConversationId]
            if ($current.Parent -is [Windows.Controls.TreeViewItem]) { $current.Parent.IsExpanded = $true }
            if (!$current.IsSelected) { $current.IsSelected = $true }
        }
    } finally { $state.SyncingTree = $false }
}

function Set-ConcordSessionsVisible([bool] $Show) {
    $SessionSidebar.Visibility = if ($Show) { 'Visible' } else { 'Collapsed' }
    $ToggleSessions.Content = if ($Show) { '‹ Sessões' } else { 'Sessões ›' }
    $ToggleSessions.ToolTip = if ($Show) { 'Ocultar sessões' } else { 'Mostrar sessões' }
}

$NewConversation.Add_Click({ New-RoomSession })
if ($SessionTree) {
    $NewSession.Add_Click({ New-RoomSession })
    $NewSubSession.Add_Click({ New-RoomSession -Sub })
    $ConversationPicker.Add_SelectionChanged({ Sync-SessionTree })
    $SessionTree.Add_SelectedItemChanged({
        if ($state.SyncingTree -or !$SessionTree.SelectedItem) { return }
        $id = [string] $SessionTree.SelectedItem.Tag
        if ($id -eq $state.ConversationId) { return }
        $item = $ConversationPicker.Items | Where-Object { [string] $_.Tag -eq $id } | Select-Object -First 1
        if ($item) { $ConversationPicker.SelectedItem = $item; $Sections.SelectedItem = $RoomTab }
    })
    $syncSidebarEnabled = { $SessionTree.IsEnabled = $NewSession.IsEnabled = $NewSubSession.IsEnabled = $ConversationPicker.IsEnabled }
    $ConversationPicker.Add_IsEnabledChanged($syncSidebarEnabled)
    & $syncSidebarEnabled
    # Keep the conversation readable in the minimum 750 px window.
    $RoomShell.Add_SizeChanged({
        $SessionSidebar.Width = if ($RoomShell.ActualWidth -lt 980) { 180 } else { 264 }
        $ContextSidebar.Width = if ($RoomShell.ActualWidth -lt 1250) { 210 } else { 300 }
        if ($null -eq $state.ContextPreference) { Set-ConcordContextVisible ($RoomShell.ActualWidth -ge 1250) }
        elseif ($RoomShell.ActualWidth -lt 1050 -and $SessionSidebar.Visibility -eq 'Visible') { Set-ConcordContextVisible $false }
    })
    $ChatColumn.Add_SizeChanged({
        $compact = $ChatColumn.ActualWidth -lt 640
        $AgentPickers.Columns = if ($compact) { 1 } else { 2 }
        $AgentPickers.Children[0].Margin = if ($compact) { '0,0,0,5' } else { '0,0,5,0' }
        $AgentPickers.Children[1].Margin = if ($compact) { '0' } else { '5,0,0,0' }
        $fileBelow = $ChatColumn.ActualWidth -lt 790
        [Windows.Controls.Grid]::SetRow($DraftFiles, [int] $fileBelow)
        [Windows.Controls.Grid]::SetColumn($DraftFiles, [int] (!$fileBelow))
        $DraftFiles.MaxWidth = if ($fileBelow) { [double]::PositiveInfinity } else { 184 }
        $DraftFiles.Margin = if ($fileBelow) { '0,5,0,0' } else { '5,0,0,0' }
        $ProjectBadge.Visibility = if ($ChatColumn.ActualWidth -lt 790) { 'Collapsed' } else { 'Visible' }
    })
    $ToggleSessions.Add_Click({
        $show = $SessionSidebar.Visibility -ne 'Visible'
        if ($show -and $RoomShell.ActualWidth -lt 1050) { Set-ConcordContextVisible $false }
        Set-ConcordSessionsVisible $show
    })
}
