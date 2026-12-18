. (Join-Path $PSScriptRoot 'Bridge Local Storage.ps1')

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
        isolatedWorktrees = [bool] $IsolatedWorktrees.IsChecked
        replyRounds = [int] $ReplyRounds.SelectedValue
        delegationEnabled = [bool] $DelegationEnabled.IsChecked
    }
    if ($state.Continuation) { $preferences.continuation = $state.Continuation }
    if ($state.Delegation) { $preferences.delegation = $state.Delegation }
    if ($state.Continuation -or $state.Delegation -or $DelegationEnabled.IsChecked) {
        $preferences.claudeActive = [bool] $ClaudeActive.IsChecked
        $preferences.codexActive = [bool] $CodexActive.IsChecked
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
    Close-BridgeAgent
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
    $state.Continuation = $saved.continuation
    $state.Delegation = $saved.delegation
    $Draft.Text = [string] $saved.draft
    $state.Attachments = @($saved.draftAttachments | Where-Object { $_ -and $_.id })
    Refresh-Attachments
    $ProjectMode.IsChecked = [bool] $state.Delegation.projectMode
    $IsolatedWorktrees.IsChecked = [bool] $saved.isolatedWorktrees
    $NativeTools.IsChecked = $false
    $PermissionProfile.SelectedValue = if ($saved.permissionProfile -in 'harness','default','read-only','review','workspace') {
        $saved.permissionProfile
    } else { 'harness' }
    $ReplyRounds.SelectedIndex = [Math]::Max(0, [Math]::Min(5, [int] $saved.replyRounds))
    $DelegationEnabled.IsChecked = [bool] $saved.delegationEnabled
    $ClaudeActive.IsChecked = $saved.claudeActive -ne $false
    $CodexActive.IsChecked = $saved.codexActive -ne $false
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
    if (!$original.deleted) { $null = $ConversationPicker.Items.Add($first) }
    $baseName = [IO.Path]::GetFileName($state.ConversationBase)
    $pattern = '^' + [regex]::Escape($baseName) + '\.([a-f0-9]{32})\.settings\.json$'
    foreach ($file in Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($state.ConversationBase)) -Filter "$baseName.*.settings.json" | Sort-Object CreationTime) {
        if ($file.Name -notmatch $pattern) { continue }
        $id = $Matches[1]
        $preferences = Read-ConversationPreferences $file.FullName
        if ($preferences.deleted) { continue }
        $item = [Windows.Controls.ComboBoxItem]::new()
        $item.Tag = $id
        $item.Content = if ($preferences.name) { $preferences.name } else { (Get-BridgeText 'Conversa') }
        if ($preferences.parent) { $state.ConversationParents[$id] = [string] $preferences.parent }
        $null = $ConversationPicker.Items.Add($item)
    }
    if (!$selected) { $selected = 'original' }
    Select-ActiveBridgeRoom $selected
}

function Select-ActiveBridgeRoom([string] $Preferred = '') {
    $rooms = @($ConversationPicker.Items | Where-Object { !$sidebar.archived.ContainsKey((Get-BridgeSessionKey $_.Tag)) })
    $item = $rooms | Where-Object Tag -eq $Preferred | Select-Object -First 1
    if (!$item -and $rooms.Count) { $item = $rooms[0] }
    if ($item) { $ConversationPicker.SelectedItem = $item }
    else { New-RoomSession -Name (Get-BridgeText 'Conversa principal') }
}

function Update-BridgeRoomSession($Action) {
    $id = [string] $Action.Session
    if ($id -ne 'original' -and $id -notmatch '^[a-f0-9]{32}$') { return }
    $key = Get-BridgeSessionKey $id
    if ($key -ne $Action.Key) { return }
    $item = $ConversationPicker.Items | Where-Object Tag -eq $id | Select-Object -First 1
    if (!$item) { return }
    $lock = Open-RoomOperationLock
    try {
        if ($Action.Operation -eq 'delete') {
            $stem = Get-ConversationStem $id
            # Keep session IDs reserved so the Bridge's own harness turns stay out of native history.
            foreach ($suffix in '.json','.json.extensions.json') { [IO.File]::Delete($stem + $suffix) }
            Write-ConversationFile ($stem + '.settings.json') '{"deleted":true}'
            if ($state.ConversationId -eq $id) { $state.ConversationId = $null }
            $ConversationPicker.Items.Remove($item)
            $sidebar.archived.Remove($key)
            $sidebar.pinned.Remove($key)
            $sidebar.seen.Remove($key)
            Save-SessionSidebar
        } else {
            $previous = $sidebar.archived.ContainsKey($key)
            if ($Action.Operation -eq 'archive') { $sidebar.archived[$key] = $true }
            else { $sidebar.archived.Remove($key) }
            try { Save-SessionSidebar -ThrowOnFailure }
            catch {
                if ($previous) { $sidebar.archived[$key] = $true }
                else { $sidebar.archived.Remove($key) }
                throw
            }
        }
        if (!$state.ConversationId -or ($state.ConversationId -eq $id -and $Action.Operation -eq 'archive')) {
            Select-ActiveBridgeRoom
        }
    } finally { $lock.Dispose() }
    Sync-SessionTree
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
function New-RoomSession([switch] $Sub, [string] $Name, [hashtable] $InitialPreferences) {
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
    foreach ($key in $InitialPreferences.Keys) { $preferences[$key] = $InitialPreferences[$key] }
    if ($parent) {
        $preferences.parent = $parent
        $state.ConversationParents[$item.Tag] = $parent
    }
    Write-ConversationFile ((Get-ConversationStem $item.Tag) + '.settings.json') (ConvertTo-Json $preferences -Depth 4 -Compress)
    $null = $ConversationPicker.Items.Add($item)
    $ConversationPicker.SelectedItem = $item
}

function Sync-SessionTree {
    if (!$SessionTree) { return }
    $guard = $state.SyncingTree
    $state.SyncingTree = $true
    try {
        if (!$state.BridgeSessionFolder) {
            $SessionTree.Items.Remove($AgentFolder)
            $state.BridgeSessionFolder = New-SessionNode (Get-BridgeText 'Salas do Bridge')
            [void] (Add-SessionHeaderPlus $state.BridgeSessionFolder (Get-BridgeText 'Salas do Bridge') 'bridge' {
                $_.Handled = $true
                New-RoomSession
            })
            [void] $SessionTree.Items.Add($state.BridgeSessionFolder)
            Add-NativeSessionFolders
            [void] $SessionTree.Items.Add($AgentFolder)
        }
        $group = $state.BridgeSessionFolder
        $searching = [bool] $SessionSearch.Text.Trim()
        $activeIds = @{}
        foreach ($entry in $ConversationPicker.Items) {
            if (!$sidebar.archived.ContainsKey((Get-BridgeSessionKey $entry.Tag))) {
                $activeIds[[string] $entry.Tag] = $true
            }
        }
        $rows = @(foreach ($entry in $ConversationPicker.Items) {
            $id = [string] $entry.Tag
            $parent = [string] $state.ConversationParents[$id]
            if (!$activeIds.ContainsKey($parent) -or $parent -eq $id) { $parent = '' }
            $key = Get-BridgeSessionKey $id
            [pscustomobject] @{ Id = $id; Parent = $parent; Title = [string] $entry.Content; Key = $key
                Pinned = $sidebar.pinned.ContainsKey($key); Archived = $sidebar.archived.ContainsKey($key)
                Matches = Test-SessionSearch $entry.Content $state.Workspace
                Unread = Test-SessionUnread $key (Get-BridgeSessionUpdated $id) }
        })
        $visible = @{}
        $pinnedFamilies = @{}
        foreach ($row in $rows | Where-Object { !$_.Archived }) {
            if (!$searching -or $row.Matches) {
                $visible[$row.Id] = $true
                $parent = $row.Parent
                while ($parent -and !$visible.ContainsKey($parent)) {
                    $visible[$parent] = $true
                    $parent = $state.ConversationParents[$parent]
                }
            }
            if ($row.Pinned) {
                $family = if ($row.Parent) { $row.Parent } else { $row.Id }
                $pinnedFamilies[$family] = $true
            }
        }
        $signature = ConvertTo-Json -InputObject @($searching, $state.Workspace, $rows) -Depth 4 -Compress
        if ($signature -cne $state.SessionTreeSignature) {
            $state.SessionTreeSignature = $signature
            $archiveExpanded = $state.BridgeArchiveFolder -and $state.BridgeArchiveFolder.IsExpanded
            $expanded = @{}
            foreach ($node in $state.SessionNodes.Values) { $expanded[$node.Tag] = $node.IsExpanded }
            $state.SessionNodes = @{}
            $group.Items.Clear()
            $ordered = @($rows | Where-Object { !$_.Archived -and $visible.ContainsKey($_.Id) })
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
                $owner = if ($row.Parent -and $state.SessionNodes[$row.Parent]) { $state.SessionNodes[$row.Parent] } else { $group }
                [void] $owner.Items.Add($node)
                $node.IsExpanded = $searching -or $expanded[$row.Id]
            }
            $archived = @($rows | Where-Object { $_.Archived -and (!$searching -or $_.Matches) })
            $state.BridgeArchiveFolder = $null
            if ($archived.Count) {
                $archive = New-SessionNode (Get-BridgeText 'Arquivadas')
                foreach ($row in $archived) {
                    [void] $archive.Items.Add((New-SessionNode $row.Title $row.Id $state.Workspace $row.Key $row.Unread $true))
                }
                [void] $group.Items.Add($archive)
                $archive.IsExpanded = $searching -or $archiveExpanded
                $state.BridgeArchiveFolder = $archive
            }
            if (!$ordered.Count -and !$archived.Count -and $searching) { [void] $group.Items.Add((New-SessionNode (Get-BridgeText 'Nenhum resultado'))) }
            $group.IsExpanded = $true
        }
        if ($state.AgentView) {
            $agentEntry = $bridgeAgents[$state.AgentView]
            $current = if ($state.AgentSession) { $agentEntry.Sessions[$state.AgentSession].Node } else { $agentEntry.OpenNode }
            if ($current -and !$current.IsSelected) { $current.IsSelected = $true }
        } elseif (!$state.NativeHistory -and $state.ConversationId -and $state.SessionNodes.ContainsKey([string] $state.ConversationId)) {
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
    $NewSubSession.Add_Click({ if (!$state.AgentView -and !$state.NativeHistory) { New-RoomSession -Sub } })
    $ConversationPicker.Add_SelectionChanged({ Sync-SessionTree })
    $SessionSearch.Add_TextChanged({
        Sync-SessionTree
        foreach ($agent in 'codex','claude') {
            Show-NativeFolder $agent
            Show-NativeFolder "archive:$agent"
            if ($SessionSearch.Text.Trim() -and $nativeFolderNodes[$agent]) { $nativeFolderNodes[$agent].IsExpanded = $true }
        }
    })
    $SessionTree.Add_SelectedItemChanged({
        if ($state.SyncingTree -or !$SessionTree.SelectedItem) { return }
        $tag = $SessionTree.SelectedItem.Tag
        if ($tag.BridgeAgent) {
            if ($bridgeAgents[$tag.BridgeAgent].OpenButton.IsEnabled) { Open-BridgeAgent $tag.BridgeAgent $tag.Session }
            else { Sync-SessionTree }
            return
        }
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
        Close-BridgeAgent
        Close-NativeSession
        $id = [string] $tag
        if ($id -eq $state.ConversationId) { return }
        $item = $ConversationPicker.Items | Where-Object { [string] $_.Tag -eq $id } | Select-Object -First 1
        if ($item) { $ConversationPicker.SelectedItem = $item; $Sections.SelectedItem = $RoomTab }
    })
    $syncSidebarEnabled = {
        $SessionTree.IsEnabled = $ConversationPicker.IsEnabled
        $NewSubSession.IsEnabled = $ConversationPicker.IsEnabled -and !$state.AgentView -and !$state.NativeHistory -and $Sections.SelectedItem -eq $RoomTab
    }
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
        Show-Status
    })
    $ToggleSessions.Add_Click({
        $show = $SessionSidebar.Visibility -ne 'Visible'
        if ($show -and $RoomShell.ActualWidth -lt 1050) { Set-ConcordContextVisible $false }
        Set-ConcordSessionsVisible $show
        if ($show) { Sync-SessionSidebar }
    })
}
