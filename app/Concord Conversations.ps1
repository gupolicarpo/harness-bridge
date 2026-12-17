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
        catch { $state.Notice = (Get-BridgeText 'Não foi possível ler as preferências salvas desta conversa.') }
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
        geminiModel = Get-ModelId $Gemini
        geminiActive = [bool] $GeminiActive.IsChecked
        qwenModel = Get-ModelId $Qwen
        qwenActive = [bool] $QwenActive.IsChecked
        deepseekModel = Get-ModelId $DeepSeek
        deepseekActive = [bool] $DeepSeekActive.IsChecked
        deepseekEffort = $DeepSeekEffort.SelectedValue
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
    Close-NativeSession
    Stop-RoomSpeech
    $state.ConversationId = $Id
    $state.LastDispatch = $null
    $stem = Get-ConversationStem $Id
    $state.HistoryPath = "$stem.json"
    $state.Revision = $null
    $state.Notice = ''
    $state.LegacyModels = $null
    $state.RestoreEfforts = $null
    $updated = Get-BridgeSessionUpdated $Id
    Load-History
    $null = Set-SessionSeen (Get-BridgeSessionKey $Id) $updated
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
    $GeminiActive.IsChecked = [bool] $saved.geminiActive
    $QwenActive.IsChecked = [bool] $saved.qwenActive
    $DeepSeekActive.IsChecked = [bool] $saved.deepseekActive
    Select-ConversationModel $Claude $(if ($saved.claudeModel) { $saved.claudeModel } else { 'sonnet' })
    Select-ConversationModel $Codex $(if ($saved.codexModel) { $saved.codexModel } else { 'gpt-6.1-terra' })
    Select-ConversationModel $Gemini $(if ($saved.geminiModel) { $saved.geminiModel } else { 'gemini-4-carbon-medium' })
    Select-ConversationModel $Qwen $(if ($saved.qwenModel) { $saved.qwenModel } else { 'qwen-configured' })
    Select-ConversationModel $DeepSeek $(if ($saved.deepseekModel) { $saved.deepseekModel } else { 'deepseek-v4-pro' })
    Update-EffortPicker 'deepseek' $DeepSeek $DeepSeekEffort
    $DeepSeekEffort.SelectedIndex = 0
    if ($saved.deepseekEffort -in @($DeepSeekEffort.Items | ForEach-Object Tag | Where-Object { $_ })) {
        $DeepSeekEffort.SelectedValue = $saved.deepseekEffort
    }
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
    $first.Content = if ($original.name -in 'Conversa principal','Main conversation') { Get-BridgeText 'Conversa principal' }
        elseif ($original.name -in 'Conversa anterior','Previous conversation') { Get-BridgeText 'Conversa anterior' }
        elseif ($original.name) { $original.name }
        elseif ([IO.File]::Exists($state.ConversationBase + '.json')) { Get-BridgeText 'Conversa anterior' }
        else { Get-BridgeText 'Conversa principal' }
    $null = $ConversationPicker.Items.Add($first)
    $baseName = [IO.Path]::GetFileName($state.ConversationBase)
    $pattern = '^' + [regex]::Escape($baseName) + '\.([a-f0-9]{32})\.settings\.json$'
    foreach ($file in Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($state.ConversationBase)) -Filter "$baseName.*.settings.json" | Sort-Object CreationTime) {
        if ($file.Name -notmatch $pattern) { continue }
        $id = $Matches[1]
        $preferences = Read-ConversationPreferences $file.FullName
        $item = [Windows.Controls.ComboBoxItem]::new()
        $item.Tag = $id
        $item.Content = if ($preferences.name) { $preferences.name } else { (Get-BridgeText 'Conversa') }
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
            else { $state.Notice = (Get-BridgeText 'Não foi possível localizar {0} no catálogo. Escolha o modelo antes de enviar.' @($label)) }
        }
        $state.LegacyModels = $null
    }
    if (!$state.RestoreEfforts) { return }
    foreach ($pair in @(@{ Picker = $ClaudeEffort; Level = $state.RestoreEfforts.claude },
                        @{ Picker = $CodexEffort; Level = $state.RestoreEfforts.codex })) {
        if (!$pair.Level) { continue }
        if (@($pair.Picker.Items | Where-Object Tag -eq $pair.Level).Count) { $pair.Picker.SelectedValue = $pair.Level }
        else { $state.Notice = (Get-BridgeText 'Um nível de esforço salvo está indisponível. O app selecionou Padrão.') }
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
function New-RoomSession([switch] $Sub, [string] $Name) {
    if (!$NewConversation.IsEnabled) { return }
    $parent = ''
    if ($Sub) {
        if (!$state.ConversationId) { return }
        # Keep two levels: a sub-session created from another sub-session goes under the same session.
        $parent = if ($state.ConversationParents[$state.ConversationId]) { $state.ConversationParents[$state.ConversationId] } else { $state.ConversationId }
    }
    $title = if ($Sub) { (Get-BridgeText 'Nova subsessão') } else { (Get-BridgeText 'Nova sessão') }
    if (!$Name) {
        $entry = Read-ConcordFields $title @(@{ Key = 'name'; Label = $(if ($Sub) { (Get-BridgeText 'Nome da subsessão') } else { (Get-BridgeText 'Nome da sessão') }) })
        if (!$entry -or !$entry.name) { return }
        $Name = $entry.name
    }
    $item = [Windows.Controls.ComboBoxItem]::new()
    $item.Tag = [Guid]::NewGuid().ToString('N')
    $item.Content = $Name.Substring(0, [Math]::Min(70, $Name.Length))
    $preferences = @{ name = $item.Content; claudeModel = Get-ModelId $Claude; codexModel = Get-ModelId $Codex
        geminiModel = Get-ModelId $Gemini; geminiActive = [bool] $GeminiActive.IsChecked
        qwenModel = Get-ModelId $Qwen; qwenActive = [bool] $QwenActive.IsChecked
        deepseekModel = Get-ModelId $DeepSeek; deepseekActive = [bool] $DeepSeekActive.IsChecked; deepseekEffort = $DeepSeekEffort.SelectedValue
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
    $guard = $state.SyncingTree
    $state.SyncingTree = $true
    try {
        if (!$state.BridgeSessionFolder) {
            $state.BridgeSessionFolder = New-SessionNode (Get-BridgeText 'Salas do Bridge')
            [void] $SessionTree.Items.Add($state.BridgeSessionFolder)
            Add-NativeSessionFolders
        }
        $group = $state.BridgeSessionFolder
        $searching = [bool] $SessionSearch.Text.Trim()
        $rootIds = @{}
        foreach ($entry in $ConversationPicker.Items) {
            if (!$state.ConversationParents[[string] $entry.Tag]) { $rootIds[[string] $entry.Tag] = $true }
        }
        $rows = @(foreach ($entry in $ConversationPicker.Items) {
            $id = [string] $entry.Tag
            $parent = [string] $state.ConversationParents[$id]
            if (!$rootIds.ContainsKey($parent)) { $parent = '' }
            $key = Get-BridgeSessionKey $id
            [pscustomobject] @{ Id = $id; Parent = $parent; Title = [string] $entry.Content; Key = $key
                Pinned = $sidebar.pinned.ContainsKey($key)
                Matches = Test-SessionSearch $entry.Content $state.Workspace
                Unread = Test-SessionUnread $key (Get-BridgeSessionUpdated $id) }
        })
        $visible = @{}
        $pinnedFamilies = @{}
        foreach ($row in $rows) {
            if (!$searching -or $row.Matches) {
                $visible[$row.Id] = $true
                if ($row.Parent) { $visible[$row.Parent] = $true }
            }
            if ($row.Pinned) {
                $family = if ($row.Parent) { $row.Parent } else { $row.Id }
                $pinnedFamilies[$family] = $true
            }
        }
        $signature = ConvertTo-Json -InputObject @($searching, $state.Workspace, $rows) -Depth 4 -Compress
        if ($signature -cne $state.SessionTreeSignature) {
            $state.SessionTreeSignature = $signature
            $expanded = @{}
            foreach ($node in $state.SessionNodes.Values) { $expanded[$node.Tag] = $node.IsExpanded }
            $state.SessionNodes = @{}
            $group.Items.Clear()
            $ordered = @($rows | Where-Object { $visible.ContainsKey($_.Id) })
            foreach ($row in $ordered) {
                $promoted = if ($row.Parent) { $row.Pinned } else { $pinnedFamilies.ContainsKey($row.Id) }
                $row | Add-Member -NotePropertyName Promoted -NotePropertyValue $promoted
            }
            $ordered = @($ordered | Where-Object Promoted) + @($ordered | Where-Object { !$_.Promoted })
            foreach ($row in $ordered) {
                $state.SessionNodes[$row.Id] = New-SessionNode $row.Title $row.Id $state.Workspace $row.Key $row.Unread
            }
            foreach ($row in $ordered) {
                $node = $state.SessionNodes[$row.Id]
                $owner = if ($row.Parent) { $state.SessionNodes[$row.Parent] } else { $group }
                [void] $owner.Items.Add($node)
                $node.IsExpanded = $searching -or $expanded[$row.Id]
            }
            if (!$ordered.Count -and $searching) { [void] $group.Items.Add((New-SessionNode (Get-BridgeText 'Nenhum resultado'))) }
            $group.IsExpanded = $true
        }
        if (!$state.NativeHistory -and $state.ConversationId -and $state.SessionNodes.ContainsKey([string] $state.ConversationId)) {
            $current = $state.SessionNodes[[string] $state.ConversationId]
            if ($current.Parent -is [Windows.Controls.TreeViewItem]) { $current.Parent.IsExpanded = $true }
            if (!$current.IsSelected) { $current.IsSelected = $true }
        }
    } finally { $state.SyncingTree = $guard }
}

function Set-ConcordSessionsVisible([bool] $Show) {
    $SessionSidebar.Visibility = if ($Show) { 'Visible' } else { 'Collapsed' }
    $ToggleSessions.Content = if ($Show) { (Get-BridgeText '‹ Sessões') } else { (Get-BridgeText 'Sessões ›') }
    $ToggleSessions.ToolTip = if ($Show) { (Get-BridgeText 'Ocultar sessões') } else { (Get-BridgeText 'Mostrar sessões') }
}

$NewConversation.Add_Click({ New-RoomSession })
if ($SessionTree) {
    $NewSession.Add_Click({ New-RoomSession })
    $NewSubSession.Add_Click({ New-RoomSession -Sub })
    $ConversationPicker.Add_SelectionChanged({ Sync-SessionTree })
    $SessionSearch.Add_TextChanged({
        Sync-SessionTree
        foreach ($agent in 'codex','claude') {
            Show-NativeFolder $agent
            if ($SessionSearch.Text.Trim() -and $nativeFolderNodes[$agent]) { $nativeFolderNodes[$agent].IsExpanded = $true }
        }
    })
    $SessionTree.Add_SelectedItemChanged({
        if ($state.SyncingTree -or !$SessionTree.SelectedItem) { return }
        $tag = $SessionTree.SelectedItem.Tag
        if ($tag -in 'codex','claude') {
            $SessionTree.SelectedItem.IsExpanded = $true
            Start-NativeHistoryRead $tag
            return
        }
        if ($tag.NativeAgent) {
            if ($tag.Refresh -or $tag.Id -ne $state.NativeHistory.Id -or $tag.NativeAgent -ne $state.NativeHistory.NativeAgent) { Open-NativeSession $tag }
            return
        }
        if (!$tag -or !$state.SessionNodes.ContainsKey([string] $tag)) { return }
        Close-NativeSession
        $id = [string] $tag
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
        if ($show) { Sync-SessionSidebar }
    })
}
