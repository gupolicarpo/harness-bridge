param([ValidateSet('en','pt')][string] $Language = 'en')

$ErrorActionPreference = 'Stop'
$app = Join-Path (Split-Path $PSScriptRoot) 'app'
$id = [Guid]::NewGuid().ToString('N')
$fixture = Join-Path $app "SlashChecks-$id.ps1"
$workspace = Join-Path $app "slash-checks-$id"
[void] [IO.Directory]::CreateDirectory($workspace)
try {
    $source = [IO.File]::ReadAllText((Join-Path $app 'Sala Concord.ps1'))
    $marker = $source.LastIndexOf('if ($Preview) {')
    if ($marker -lt 0) { throw 'No preview entry point found.' }
    $source = $source.Substring(0,$marker)
    $source = $source.Replace("Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HarnessBridge\room-runtime'", 'Join-Path $TestWorkspace "runtime"')
    $languageModule = ". (Join-Path " + '$PSScriptRoot' + " 'Bridge Language.ps1')"
    $source = $source.Replace($languageModule, ('$reloadData = @{language = "' + $Language + '"}') + [Environment]::NewLine + $languageModule)
    $checks = @'
function Assert-Equal($Actual, $Expected, [string] $Message) {
    if ($Actual -cne $Expected) { throw "$Message (expected '$Expected', got '$Actual')" }
}
function Start-NativeHistoryRead { }
function Start-NativeSkills { $extensionEditor.Workspace = $state.Workspace }
function Start-SessionCompaction { $script:called = 'compact'; return $true }
$makeRoom = ${function:New-RoomSession}
$saveRoom = ${function:Save-ConversationPreferences}
$chooseWorkspace = ${function:Choose-RoomWorkspace}
$openAgent = ${function:Open-BridgeAgent}
function New-RoomSession([string] $Name) { $script:called = "new:$Name" }
function Save-ConversationPreferences([string] $Name) { $script:called = "rename:$Name" }
function Show-ConcordChanges($Path) { $script:called = "diff:$Path" }
function Start-ConnectionDiagnostics { $script:called = 'diagnostics' }
function Choose-RoomWorkspace { $script:called = 'project' }
function Open-BridgeAgent($Name) { $script:called = "agent:$Name" }
function Start-BridgeMailSearch($Query) { $script:called = "email:$Query" }
function Start-BridgeWebSearch($Query) { $script:called += ":$Query" }
function Show-ConcordText($Title,$Content) { $script:called = 'details' }
function Show-NativeTerminal($Session,$Command) { $script:called = "terminal:$Command"; $script:terminalSession = $Session }
function Open-NativeCodexDesktop($Session,$Command) { $script:called = "desktop:$Command" }

Load-ConversationList
$window.ShowInTaskbar = $false
$window.Left = -1400
$window.Top = 10
$window.Show()
try {
    $Sections.SelectedItem = $RoomTab
    $ClaudeActive.IsChecked = $CodexActive.IsChecked = $GeminiActive.IsChecked = $true
    $QwenActive.IsChecked = $DeepSeekActive.IsChecked = $false
    $Draft.Text = '/'
    Update-RoomCommandMenu -Open
    Assert-Equal (($RoomCommandList.Items | ForEach-Object Command) -join ',') 'model,effort,compact,new,clear,rename,resume,copy,diff,mcp,skills,permissions,email,web' 'Shared room command menu'
    $Draft.Text = '/comp'
    Update-RoomCommandMenu -Open
    Remove-Variable called -Scope Script -ErrorAction SilentlyContinue
    Select-RoomCommand 'compact'
    Assert-Equal $Draft.Text '/compact' 'Selection should only fill the draft'
    Assert-Equal $script:called $null 'Selection should not execute a command'
    Assert-Equal (Test-ChatSendKey Return None) $true 'Enter sends'
    Assert-Equal (Test-ChatSendKey Return Shift) $false 'Shift+Enter does not send'
    Invoke-RoomSlashCommand '/compact'
    Assert-Equal $script:called 'compact' 'Compact route'
    foreach ($command in '/model','/effort') {
        Invoke-RoomSlashCommand $command
        Assert-Equal $ParticipantsPopup.IsOpen $true "$command opens participants"
        $ParticipantsPopup.IsOpen = $false
    }
    Invoke-RoomSlashCommand '/new Fixture'
    Assert-Equal $script:called 'new:Fixture' 'New route'
    Invoke-RoomSlashCommand '/clear'
    Assert-Equal $script:called 'new:' 'Clear route'
    Invoke-RoomSlashCommand '/rename Fixture'
    Assert-Equal $script:called 'rename:Fixture' 'Rename route'
    $SessionSidebar.Visibility = 'Collapsed'
    Invoke-RoomSlashCommand '/resume'
    Assert-Equal $SessionSidebar.Visibility 'Visible' 'Resume opens sidebar'
    Invoke-RoomSlashCommand '/copy 999'
    Assert-Equal $state.Notice (Get-BridgeText 'Não há resposta para copiar nessa posição.') 'Copy handles an empty reply slot'
    Invoke-RoomSlashCommand '/diff'
    Assert-Equal $script:called "diff:$($state.Workspace)" 'Diff targets the room folder'
    foreach ($command in '/mcp','/skills') {
        $Sections.SelectedItem = $RoomTab
        Invoke-RoomSlashCommand $command
        Assert-Equal $Sections.SelectedItem $SettingsTab "$command opens Settings"
        Assert-Equal $ShowMcpSettings.IsChecked ($command -eq '/mcp') "$command selects its global settings page"
    }
    $Sections.SelectedItem = $RoomTab
    Invoke-RoomSlashCommand '/permissions'
    Assert-Equal $ContextSidebar.Visibility 'Visible' 'Permissions opens context'
    $PermissionProfile.IsDropDownOpen = $false
    $CodexActive.IsChecked = $false
    Invoke-RoomSlashCommand '/context'
    Assert-Equal $ContextSidebar.Visibility 'Visible' 'Context route'
    $GeminiActive.IsChecked = $false
    Invoke-RoomSlashCommand '/status'
    Assert-Equal $ParticipantsPopup.IsOpen $true 'Status route'
    $ParticipantsPopup.IsOpen = $false
    Invoke-RoomSlashCommand '/doctor'
    Assert-Equal $script:called 'diagnostics' 'Doctor route'
    $ClaudeActive.IsChecked = $false
    $CodexActive.IsChecked = $true
    $AttachFile = [Windows.Controls.Button]::new()
    $AttachFile.Add_Click({ $script:called = 'attach' })
    Invoke-RoomSlashCommand '/mention'
    Assert-Equal $script:called 'attach' 'Mention route'
    $CodexActive.IsChecked = $false
    $GeminiActive.IsChecked = $true
    Invoke-RoomSlashCommand '/projects'
    Assert-Equal $script:called 'project' 'Project route'
    $Draft.Text = '/email sample'
    Submit-RoomMessage
    Assert-Equal $script:called 'email:sample' 'Email route uses the specialist'
    $Draft.Text = '/web sample'
    Submit-RoomMessage
    Assert-Equal $script:called 'agent:web:sample' 'Web route uses the specialist'
    Assert-Equal (Test-RoomCommandAvailable $roomSlashCommands.compact @('qwen','deepseek')) $false 'Unsupported compact'
    Assert-Equal (Test-RoomCommandAvailable $roomSlashCommands.compact @('qwen','codex')) $true 'Mixed-room compact'

    foreach ($agent in 'codex','claude') {
        $session = @{ NativeAgent=$agent; Id=[Guid]::NewGuid().ToString(); Title='Fixture'; Folder=$TestWorkspace }
        Open-NativeSession $session
        $NativeDraft.Text = '/'
        Update-NativeCommandMenu -Open
        Assert-Equal $NativeCommandPopup.IsOpen $true "$agent native menu"
        Assert-Equal ('desktop' -in @($NativeCommandList.Items | ForEach-Object Command)) ($agent -eq 'codex') 'Desktop-specific menu'
        Assert-Equal (Invoke-NativeSlashCommand '/compact' $session).action 'native-compact' "$agent compact route"
        Assert-Equal (Invoke-NativeSlashCommand '/rename Fixture' $session).name 'Fixture' "$agent rename route"
        Invoke-NativeSlashCommand '/copy 999' $session
        Assert-Equal $NativeHistoryStatus.Text (Get-BridgeText 'Não há resposta para copiar nessa posição.') "$agent copy route"
        Invoke-NativeSlashCommand '/diff' $session
        Assert-Equal $script:called "diff:$TestWorkspace" "$agent diff route"
        Invoke-NativeSlashCommand '/resume' $session
        Assert-Equal $nativeFolderNodes[$agent].IsExpanded $true "$agent resume route"
        Invoke-NativeSlashCommand '/refresh' $session
        Invoke-NativeSlashCommand '/terminal' $session
        Assert-Equal $script:called 'terminal:' "$agent terminal route"
        Invoke-NativeSlashCommand '/native:fixture' $session
        Assert-Equal $script:called 'terminal:/native:fixture' "$agent native extension route"
        if ($agent -eq 'codex') {
            Invoke-NativeSlashCommand '/status' $session
            Assert-Equal $script:called 'details' 'Codex status route'
            Invoke-NativeSlashCommand '/pet' $session
            Assert-Equal $script:called 'desktop:/pet' 'Codex Desktop route'
        } else {
            Assert-Equal (Invoke-NativeSlashCommand '/compact Keep decisions' $session).instructions 'Keep decisions' 'Claude compact instructions'
        }
        Close-NativeSession
    }

    $actualStartRoomCall = ${function:Start-RoomCall}
    function Start-RoomCall($Request, [string] $Script) {
        $script:reportRequest = $Request
        if ($Request.round) { $script:invitationDispatches.Add($Request) }
        $process = [pscustomobject] @{ HasExited = $true; ExitCode = 0 }
        $process | Add-Member ScriptMethod Dispose {}
        $output = switch ($Request.action) {
            { $Script -eq $patreonRunner -and $script:patreonRejected } {
                '{"error":"patreon-auth"}'
            }
            { $Script -eq $patreonRunner -and $_ -eq 'campaigns' } {
                '{"campaigns":[{"id":"123","title":"First campaign"},{"id":"456","title":"Fixture campaign"}]}'
            }
            { $Script -eq $patreonRunner -and $_ -eq 'snapshot' } {
                '{"memberCount":1,"chargeCounts":[["Paid",1]],"recentMembers":[{"name":"Fixture member","started":"2026-03-01T10:00:00Z"}],"recentCharges":[{"name":"Fixture member","charge":"Paid","chargedAt":"2026-04-04T10:00:00Z"}],"recentPosts":[{"title":"Fixture post","published":"2026-04-04T10:00:00Z"}]}'
            }
            { $Script -eq $patreonRunner -and $_ -eq 'members-since' } { '{"startedCount":15,"undatedCount":1}' }
            { $Script -eq $patreonRunner -and $_ -eq 'cancellations-since' } { '{"cancelledCount":3}' }
            'review' { '{"reviewed":1,"textAvailable":true,"flags":[],"excerpts":[{"text":"Example message"}]}' }
            'discord-answer' { '{"reply":"Example answer"}' }
            'moderation-intent' { ConvertTo-Json @{ reply = $script:moderationIntent } -Compress }
            { $_ -in 'native-archive','native-unarchive','native-delete' } {
                ConvertTo-Json @{ session = $Request.id; operation = $Request.action.Substring(7) } -Compress
            }
            default { '{}' }
        }
        return @{ Process = $process; Output = @{ IsCompleted = $true; Result = $output } }
    }
    $state.Models.claude = @(@{ id = 'sonnet'; name = 'Sonnet'; efforts = @('low','medium') })
    foreach ($agentId in @('mail-watch','discord-review')) {
        Assert-Equal ($bridgeAgents.Contains($agentId)) $true "$agentId is registered"
        Assert-Equal $bridgeAgents[$agentId].OpenButton.Tag $agentId "$agentId links to its own session"
        $state.AgentView = $agentId
        Sync-AgentModelControls $agentId
        Assert-Equal $AgentModelControls.Visibility 'Visible' "$agentId shows the selectors"
        Assert-Equal $AgentHarness.Items.Count 5 "$agentId lists the five report harnesses"
        $AgentModel.SelectedValue = 'sonnet'
        $AgentEffort.SelectedValue = 'low'
        $reportRole = if ($agentId -eq 'mail-watch') { 'mail' } else { 'assistant' }
        Add-BridgeAgentMessage $agentId $reportRole 'Fixture' "$agentId report"
        & $bridgeAgents[$agentId].Submit '/summarize'
        Assert-Equal $script:reportRequest.action 'report-summary' "$agentId routes to the report action"
        Assert-Equal $script:reportRequest.harness 'claude' "$agentId uses the selected harness"
        Assert-Equal $script:reportRequest.model 'sonnet' "$agentId uses the selected model"
        Assert-Equal $script:reportRequest.effort 'low' "$agentId uses the selected effort"
        Assert-Equal $script:reportRequest.question "$agentId report" "$agentId uses its own report"
        $state.WebJob.Lock.Dispose()
        $state.WebJob = $null
        $state.AgentView = $null
    }
    $readMailConnection = ${function:Read-BridgeMailConnection}
    function Read-BridgeMailConnection($Provider) { return @{ backend = 'composio-connect' } }
    function Read-ConcordFields($Title, $Fields) {
        $script:discordSetupAsked = $true
        return @{ channel = 'https://discord.com/channels/111111111111111111/222222222222222222' }
    }
    $state.AgentView = 'discord-review'
    $rulesReportLine = Get-BridgeText 'Nenhum sinal encontrado pelas regras desta revisão.'
    $script:moderationIntent = 'discord'
    $AgentConversationDraft.Text = 'Confira as últimas mensagens'
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal $script:reportRequest.action 'moderation-intent' 'The harness interprets the text before any connector runs'
    Assert-Equal $jobAgents.Discord $null 'Discord is not queried while classifying'
    Assert-Equal ($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content 'Confira as últimas mensagens' 'The composer shows the user message before the harness replies'
    Receive-BridgeWebSearch
    Assert-Equal $script:discordSetupAsked $true 'First Discord message opens channel setup'
    Assert-Equal $script:reportRequest.action 'review' 'Plain Discord message starts the review'
    Assert-Equal $script:reportRequest.channel '222222222222222222' 'Discord review accepts a copied channel link'
    Assert-Equal (Read-ConversationPreferences (Join-Path $directory 'discord-review.json')).channel '222222222222222222' 'Discord keeps the channel for future reviews'
    Assert-Equal $AgentConversationDraft.Text '' 'Discord clears the submitted draft'
    Assert-Equal $script:reportRequest.includeText $true 'Conversational review includes excerpts for the model'
    Assert-Equal $AgentConversationProgress.Visibility 'Visible' 'Activity is visible while Discord reads'
    Receive-DiscordReview
    Assert-Equal $script:reportRequest.action 'discord-answer' 'Normal message asks a model for an answer'
    Assert-Equal $script:reportRequest.request 'Confira as últimas mensagens' 'Discord passes the original request'
    Assert-Equal $script:reportRequest.model 'sonnet' 'Discord uses the selected model'
    Assert-Equal $script:reportRequest.effort 'low' 'Discord uses the selected effort'
    Assert-Equal ((ConvertFrom-Json $script:reportRequest.question).excerpts[0].text) 'Example message' 'Discord passes the read evidence'
    Assert-Equal $AgentConversationProgress.Visibility 'Visible' 'Activity stays visible during the model response'
    Receive-BridgeWebSearch
    Assert-Equal $AgentConversationProgress.Visibility 'Collapsed' 'Activity hides when the model responds'
    Assert-Equal ($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content 'Example answer' 'Model answer reaches the agent history'
    Assert-Equal (@($AgentConversationMessages.ItemsSource | Where-Object content -ceq 'Confira as últimas mensagens').Count) 1 'The question stays visible exactly once through reply'
    Assert-Equal (@($AgentConversationMessages.ItemsSource | Where-Object { $_.content.Contains($rulesReportLine) }).Count) 0 'A normal Discord question does not add a separate rules report'
    & $bridgeAgents['discord-review'].Submit '/review'
    Assert-Equal $script:reportRequest.includeText $false 'Rules-only command does not forward message text'
    Receive-DiscordReview
    Assert-Equal ($null -eq $state.WebJob) $true 'Rules-only command does not start a model'
    Assert-Equal (($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content.Contains($rulesReportLine)) $true '/review still adds the local rules report'
    $state.AgentView = $null
    Assert-Equal ((Get-BridgeAgentHistory 'mail-watch') -eq (Get-BridgeAgentHistory 'discord-review')) $false 'New agents keep separate histories'
    Assert-Equal $SettingsTab.Visibility 'Collapsed' 'Settings is absent from room tabs'
    $OpenSettings.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    $window.UpdateLayout()
    Assert-Equal $Sections.SelectedItem $SettingsTab 'Gear opens global settings'
    $ShowSkillSettings.IsChecked = $true
    $window.UpdateLayout()
    Assert-Equal $SkillSettingsSection.IsVisible $true 'Installed skills panel is visible'
    Assert-Equal $McpSettingsSection.IsVisible $false 'MCP list has its own page'
    $extensionEditor.Items = @([pscustomobject] @{ provider='codex'; name='fixture-native'; path='test'; enabled=$false })
    Show-NativeSkillRows
    Assert-Equal $NativeSkillRows.Children[1].IsChecked $false 'Disabled native skills remain listed'
    $BackFromSettings.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal $Sections.SelectedItem $RoomTab 'Back restores the previous view'
    Show-BridgeSettings 'mcp'
    Add-ExtensionSettingsRow @{ kind='mcp'; name='fixture'; path=(Join-Path $TestWorkspace 'mcp.json'); enabled=$true }
    Add-ExtensionSettingsRow @{ kind='skill'; name='fixture'; path=(Join-Path $TestWorkspace 'SKILL.md'); enabled=$true }
    $extensionEditor.Dirty = $true
    Save-ExtensionSettings
    $settings = Get-RoomSessionExtensions
    Assert-Equal $settings.Extensions.Count 2 'Both defaults saved'
    $defaultKey = $settings.ExtensionKey
    $legacy = @(@{ kind='mcp'; name='fixture'; path=(Join-Path $TestWorkspace 'mcp.json'); enabled=$true })
    Write-ConversationFile ($state.HistoryPath + '.extensions.json') (ConvertTo-Json -InputObject $legacy -Compress)
    $McpSettingsRows.Children[0].Children[1].IsChecked = $false
    Assert-Equal $SaveExtensions.IsEnabled $true 'Changing a Bridge toggle enables Apply'
    Save-ExtensionSettings
    $settings = Get-RoomSessionExtensions
    Assert-Equal ($settings.Extensions | Where-Object kind -eq 'mcp').enabled $false 'Global toggle is effective over legacy room choice'
    Assert-Equal ($settings.Extensions | Where-Object kind -eq 'skill').enabled $true 'Existing Bridge skill stays enabled'
    Assert-Equal ($settings.ExtensionKey -ne $defaultKey) $true 'Effective settings identify the harness context'

    Set-Item Function:\New-RoomSession $makeRoom
    Set-Item Function:\Save-ConversationPreferences $saveRoom
    $Sections.SelectedItem = $RoomTab
    New-RoomSession -Name 'Archive fixture'
    $parent = $state.ConversationId
    $key = Get-BridgeSessionKey $parent
    Assert-Equal $state.SessionNodes[$parent].ContextMenu.Items.Count 3 'Room menu offers pin, archive, and delete'
    New-RoomSession -Sub -Name 'Subsession fixture'
    $child = $state.ConversationId
    $action = @{ Session = $parent; Key = $key; Operation = 'archive' }
    Update-BridgeRoomSession $action
    Assert-Equal $state.SessionNodes.ContainsKey($parent) $false 'Archive removes a room from the active list'
    Assert-Equal $state.SessionNodes.ContainsKey($child) $true 'Archive keeps the subsession visible'
    Assert-Equal $state.BridgeArchiveFolder.Items[0].Tag $parent 'Archived room can be restored'
    $action.Operation = 'unarchive'
    Update-BridgeRoomSession $action
    Assert-Equal $state.SessionNodes[$child].Parent $state.SessionNodes[$parent] 'Restore puts the subsession under its parent'
    $stem = Get-ConversationStem $parent
    Write-ConversationFile "$stem.json" '[]'
    Write-ConversationFile "$stem.sessions.json" '{}'
    $action.Operation = 'delete'
    Update-BridgeRoomSession $action
    Assert-Equal ([IO.File]::Exists("$stem.json")) $false 'Delete removes the room history file'
    Assert-Equal ([IO.File]::Exists("$stem.sessions.json")) $true 'Harness IDs from the deleted room remain excluded from native history'
    $ConversationPicker.SelectedItem = $ConversationPicker.Items | Where-Object Tag -eq 'original'
    Update-BridgeRoomSession @{ Session = 'original'; Key = (Get-BridgeSessionKey 'original'); Operation = 'delete' }
    Assert-Equal $state.ConversationId $child 'Deleting the main conversation selects a surviving room'
    Load-ConversationList
    Assert-Equal $ConversationPicker.Items.Count 1 'Deleted rooms stay gone after reloading the session list'
    Assert-Equal $ConversationPicker.Items[0].Tag $child 'Subsession survives a deleted parent'
    Update-BridgeRoomSession @{ Session = $child; Key = (Get-BridgeSessionKey $child); Operation = 'delete' }
    Assert-Equal $ConversationPicker.Items.Count 1 'Deleting the last session opens a blank room'
    Assert-Equal ($state.ConversationId -eq $child) $false 'The blank room has a distinct ID'
    $nativeId = [Guid]::NewGuid().ToString()
    $sample = [pscustomobject] @{ id = $nativeId; title = 'Native fixture'; cwd = $TestWorkspace; updated = 1 }
    $nativeFolderResults.codex = [pscustomobject] @{ sessions = @($sample) }
    Show-NativeFolder 'codex'
    $nativeItem = $nativeFolderNodes.codex.Items | Where-Object { $_.Tag.Id -eq $nativeId }
    Assert-Equal $nativeItem.ContextMenu.Items.Count 3 'Native session menu offers pin, archive, and delete'
    Start-NativeSessionManagement $nativeItem.ContextMenu.Items[1].Tag
    Assert-Equal $script:reportRequest.action 'native-archive' 'Native archive uses the selected session'
    Assert-Equal $ConversationPicker.IsEnabled $false 'Native mutation locks the sidebar'
    Receive-NativeSessionManagement
    Assert-Equal $nativeFolderResults.codex.sessions.Count 0 'Native mutation refreshes active sessions'
    $nativeFolderResults['archive:codex'] = [pscustomobject] @{ sessions = @($sample) }
    Show-NativeFolder 'archive:codex'
    $archivedItem = $nativeFolderNodes['archive:codex'].Items | Where-Object { $_.Tag.Id -eq $nativeId }
    Assert-Equal $archivedItem.ContextMenu.Items.Count 2 'Archived native sessions offer restore and delete'
    Start-NativeSessionManagement $archivedItem.ContextMenu.Items[0].Tag
    Assert-Equal $script:reportRequest.action 'native-unarchive' 'Native restore targets the harness'
    Receive-NativeSessionManagement
    $sourceId = $state.ConversationId
    Add-Message 'user' 'Fixture' 'We decided to use src/example.ts.'
    Add-Message 'codex' 'Codex' 'TODO: verify the approved implementation.'
    Add-Message 'mail' 'Email' 'UNRELATED_PRIVATE_MAIL'
    $source = Get-SessionInvitationSource
    $review = Get-SessionInvitationReview $source.Messages
    $git = (Get-Command git.exe).Source
    $treeRepo = Join-Path $directory 'worktree-fixture'
    [void] [IO.Directory]::CreateDirectory($treeRepo)
    Assert-Equal (Invoke-ConcordGit $git $treeRepo 'init --quiet').Code 0 'Fixture repo initializes'
    $trackedFile = Join-Path $treeRepo 'tracked.txt'
    [IO.File]::WriteAllText($trackedFile, 'baseline')
    Assert-Equal (Invoke-ConcordGit $git $treeRepo 'add tracked.txt').Code 0 'Fixture file stages'
    Assert-Equal (Invoke-ConcordGit $git $treeRepo '-c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m initial').Code 0 'Fixture baseline commits'
    [IO.File]::WriteAllText($trackedFile, 'keep private uncommitted work')
    $claudeCopy = Get-AgentWorktree $treeRepo 'fixture' 'claude' -Create
    $codexCopy = Get-AgentWorktree $treeRepo 'fixture' 'codex' -Create
    Assert-Equal ($claudeCopy.Folder -ne $codexCopy.Folder) $true 'Each editing agent gets a distinct checkout'
    Assert-Equal (Get-AgentWorktree $treeRepo 'fixture' 'claude' -Create).Folder $claudeCopy.Folder 'Agent checkout is reused on the next turn'
    [IO.File]::WriteAllText((Join-Path $claudeCopy.Folder 'tracked.txt'), 'Claude changes')
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $codexCopy.Folder 'tracked.txt'))) 'baseline' 'Agent edits are isolated from other agents'
    Assert-Equal ([IO.File]::ReadAllText($trackedFile)) 'keep private uncommitted work' 'Agent edits leave original checkout alone'
    Assert-Equal (Invoke-ConcordGit $git $claudeCopy.Folder '-c user.name=Fixture -c user.email=fixture@example.invalid commit -am changes').Code 0 'Fixture edit commits'
    $treeDiff = Read-ConcordChanges $claudeCopy.Folder $claudeCopy.Base
    Assert-Equal ($treeDiff.Patch -contains '+Claude changes') $true 'Agent diff shows edits even after the agent commits'
    Assert-Equal (Invoke-ConcordGit $git $treeRepo '-c user.name=Fixture -c user.email=fixture@example.invalid commit -am later').Code 0 'Original checkout advances'
    foreach ($agent in 'gemini','qwen','deepseek') {
        $lateCopy = Get-AgentWorktree $treeRepo 'fixture' $agent -Create
        Assert-Equal $lateCopy.Base $claudeCopy.Base 'Additional agents share the original room commit'
        Assert-Equal ([IO.File]::ReadAllText((Join-Path $lateCopy.Folder 'tracked.txt'))) 'baseline' 'Additional agents receive the original room files'
    }
    $agentFile = Join-Path $claudeCopy.Folder 'tracked.txt'
    [IO.File]::WriteAllText($agentFile, 'change from an earlier turn')
    Assert-Equal (Invoke-ConcordGit $git $claudeCopy.Folder 'config filter.fixture.clean false').Code 0 'Fixture filter is configured'
    Assert-Equal (Invoke-ConcordGit $git $claudeCopy.Folder 'config filter.fixture.required true').Code 0 'Fixture filter would fail if invoked'
    [IO.File]::WriteAllText((Join-Path $claudeCopy.Folder '.gitattributes'), '*.txt filter=fixture')
    $snapshot = Start-WorktreeTurnSnapshot $claudeCopy.Folder
    try {
        Assert-Equal ($null -eq (Complete-WorktreeTurnSnapshot $snapshot)) $true 'An unchanged turn has no review'
        [IO.File]::WriteAllText($agentFile, 'change from this turn')
        [IO.File]::WriteAllText((Join-Path $claudeCopy.Folder 'new.txt'), 'new unstaged file')
        [IO.File]::WriteAllText((Join-Path $claudeCopy.Folder '.env.fixture'), 'SECRET_FIXTURE')
        $changesForReply = Complete-WorktreeTurnSnapshot $snapshot
        Assert-Equal ($changesForReply.Patch -contains '-change from an earlier turn') $true 'Diff starts from the actual working state before the reply'
        Assert-Equal ($changesForReply.Patch -contains '+new unstaged file') $true 'Diff includes new files from this turn'
        Assert-Equal ($changesForReply.Patch -contains '-baseline') $false 'Diff excludes the original room base'
        $staged = Invoke-ConcordGit $git $claudeCopy.Folder 'diff --cached --name-only'
        Assert-Equal $staged.Lines.Count 0 'Review leaves the original Git index untouched'
        Assert-Equal ($changesForReply.Patch -contains '+SECRET_FIXTURE') $false 'Local environment files are excluded from room history'
        Add-Message 'claude' 'Claude' 'Turn diff fixture' -TurnChanges $changesForReply
        $state.Revision = $null
        Load-History
        Refresh-Room
        $row = $Messages.ItemsSource | Select-Object -Last 1
        Assert-Equal $row.HasTurnChanges $true 'A saved reply keeps its review button after the history reloads'
        $savedChanges = $row.Message.turnChanges
        $reviewWindow = New-ConcordChangesWindow $savedChanges.Folder -TurnChanges $savedChanges
        try {
            Assert-Equal $reviewWindow.Title (Get-BridgeText 'Alterações desta resposta') 'Saved turn diff opens in the review UI'
            Assert-Equal $reviewWindow.FindName('PatchFiles').Items.Count 2 'Saved view exposes both files'
        } finally { $reviewWindow.Close() }
    } finally { Remove-WorktreeTurnSnapshot $snapshot }
    Assert-Equal ([IO.Directory]::Exists($snapshot.Path)) $false 'Temporary Git data is cleaned up'
    $longHistory = @(
        @{ role = 'user'; content = 'Initial request and project constraints' }
        @{ role = 'claude'; label = 'Claude'; content = ('a' * 8600) }
        @{ role = 'user'; content = 'Latest request' }
    )
    $longReview = Get-SessionInvitationReview $longHistory
    Assert-Equal ($longReview.History.Contains('Initial request and project constraints')) $true 'Long handoff preserves original request'
    Assert-Equal ($longReview.History.Contains('Latest request')) $true 'Long handoff preserves recent request'
    Assert-Equal ($longReview.History.Length -le 7500) $true 'Long handoff stays inside the history budget'
    Assert-Equal $source.Id $sourceId 'Bridge invitation tracks its original room'
    Assert-Equal $review.History.Contains('UNRELATED_PRIVATE_MAIL') $false 'Unrelated agent data stays out of the review'
    Assert-Equal $review.Decisions 'We decided to use src/example.ts.' 'Review suggests explicit decisions'
    Assert-Equal $review.Files 'src/example.ts' 'Review suggests files mentioned in the history'
    Assert-Equal $review.Pending 'TODO: verify the approved implementation.' 'Review suggests explicit open items'
    $script:invitationTimer = [Windows.Threading.DispatcherTimer]::new()
    $script:invitationTimer.Interval = [TimeSpan]::FromMilliseconds(100)
    $script:invitationTimer.Add_Tick({
        $dialog = $window.OwnedWindows | Where-Object Title -eq (Get-BridgeText 'Convidar participantes') | Select-Object -First 1
        if (!$dialog) { return }
        $script:invitationTimer.Stop()
        try {
            $guestRows = $dialog.FindName('Guests').Children
            Assert-Equal $guestRows.Count 5 'The invitation offers all five harnesses'
            if ($script:cancelInvitation) { $dialog.Close(); return }
            for ($i = 0; $i -lt $guestRows.Count; $i++) {
                $guestRows[$i].Children[0].IsChecked = $i -in 2,3,4
                Assert-Equal ($guestRows[$i].Children[1].Items.Count -gt 0) $true 'Every harness has model options'
                if ($guestRows[$i].Children[1].Items.Count -gt 1) { $guestRows[$i].Children[1].SelectedIndex = 1 }
            }
            $dialog.FindName('ReviewTabs').Items[0].Content.Text = 'Approved excerpt only'
            $dialog.FindName('ReviewTabs').Items[1].Content.Clear()
            $dialog.FindName('ReviewTabs').Items[2].Content.Clear()
            $dialog.FindName('ReviewTabs').Items[3].Content.Clear()
            $dialog.FindName('WorkInFolder').IsChecked = $true
            $dialog.FindName('Create').RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
            if ($dialog.IsVisible) { throw ('Continuation dialog stayed open. ' + $dialog.FindName('ErrorText').Text) }
        } catch { $script:invitationError = $_; if ($dialog.IsVisible) { $dialog.Close() } }
    })
    $script:reportRequest = $null
    $script:cancelInvitation = $true
    $script:invitationTimer.Start()
    $InviteRoomParticipants.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if ($script:invitationError) { throw $script:invitationError }
    Assert-Equal $state.ConversationId $sourceId 'Cancelling leaves the original room selected'
    $script:cancelInvitation = $false
    $script:invitationTimer.Start()
    $InviteRoomParticipants.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    if ($script:invitationError) { throw $script:invitationError }
    Assert-Equal $state.Continuation.id $sourceId 'The room stores the source link'
    Assert-Equal $state.ConversationParents[$state.ConversationId] $sourceId 'Bridge continuation is nested under the source'
    Assert-Equal $Draft.Text.Contains('Approved excerpt only') $true 'Approved edits reach the new draft'
    Assert-Equal $Draft.Text.Contains('approved implementation') $false 'Removed history stays out of the draft'
    Assert-Equal $state.History.Count 0 'The draft has not been sent'
    Assert-Equal $script:reportRequest $null 'No harness is called during the review'
    Assert-Equal ((Get-RoomParticipants) -join ',') 'gemini,qwen,deepseek' 'Only invited harnesses are active'
    Assert-Equal $ProjectMode.IsChecked $true 'The reviewed folder choice is applied'
    Save-ConversationPreferences
    $currentId = $state.ConversationId
    Open-Conversation $currentId
    Assert-Equal ((Get-RoomParticipants) -join ',') 'gemini,qwen,deepseek' 'Participants survive a room reload'
    Assert-Equal $state.Continuation.id $sourceId 'Source links survive a room reload'

    $script:invitationDispatches = [Collections.Generic.List[object]]::new()
    $approvedDraft = $Draft.Text
    Submit-RoomMessage
    Assert-Equal (($script:invitationDispatches | ForEach-Object agent) -join ',') 'gemini,qwen,deepseek' 'Send calls only the invited harnesses'
    foreach ($dispatch in $script:invitationDispatches) {
        Assert-Equal @($dispatch.transcript).Count 1 'The new round starts with only the approved message'
        Assert-Equal $dispatch.transcript[0].content $approvedDraft 'Each participant receives exactly the approved draft'
        Assert-Equal $dispatch.session $null 'An invitation never resumes a source harness session'
    }
    $state.Round.Lock.Dispose()
    $state.Round = $null
    Show-Status

    Set-Item Function:\Choose-RoomWorkspace $chooseWorkspace
    $nativeWorkspace = Join-Path $TestWorkspace 'native-project'
    [void] [IO.Directory]::CreateDirectory($nativeWorkspace)
    foreach ($provider in 'claude','codex') {
        $script:reportRequest = $null
        $native = @{ NativeAgent = $provider; Id = [Guid]::NewGuid().ToString(); Title = "Native $provider fixture"; Folder = $nativeWorkspace }
        Open-NativeSession $native
        Assert-Equal $InviteNativeParticipants.IsEnabled $false 'Unloaded native history cannot be invited'
        $state.NativeHistoryPayload = 'loaded'
        $NativeHistoryMessages.ItemsSource = @([pscustomobject] @{ role = 'agent'; label = $provider; content = 'Native fixture history' })
        Show-Status
        Assert-Equal $InviteNativeParticipants.IsEnabled $true 'Native session offers the invitation once loaded'
        $script:invitationTimer.Start()
        $InviteNativeParticipants.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        if ($script:invitationError) { throw $script:invitationError }
        Assert-Equal $state.Continuation.id $native.Id 'Native continuation is linked to the exact session'
        Assert-Equal $state.Continuation.harness $provider 'Origin harness is retained'
        Assert-Equal $state.Workspace $nativeWorkspace 'Continuation switches to the actual source folder'
        Assert-Equal $script:reportRequest $null 'Native invitations also avoid a model call'
    }
    $state.AgentView = 'discord-review'
    Show-Status
    Assert-Equal $PatreonSettings.IsVisible $false 'Patreon credentials are outside the agent view'
    $script:reportRequest = $null
    $jobAgents.DiscordNotice = Get-BridgeText 'Não foi possível iniciar a revisão do Discord.'
    $weeklyPrompt = 'vc pode analisar quantbtas pessoas entraram no patreo essa semana?'
    $script:moderationIntent = 'patreon-weekly'
    & $bridgeAgents['discord-review'].Submit $weeklyPrompt
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'moderation-intent' 'An unconnected agent classifies the request but does not call Patreon'
    Assert-Equal $patreon.Notice (Get-BridgeText 'Conecte o Patreon em Configurações → Credenciais.') 'The agent points to global credentials'
    $OpenSettings.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    $window.UpdateLayout()
    Assert-Equal $Sections.SelectedItem $SettingsTab 'The gear opens app settings'
    Assert-Equal $ShowCredentialSettings.IsChecked $true 'Credentials opens by default'
    foreach ($page in $ShowCredentialSettings,$ShowSkillSettings,$ShowMcpSettings) {
        [void] $page.ApplyTemplate()
        Assert-Equal ($page.ActualHeight -ge 40) $true 'Each Settings page has a large click target'
        $check = $page.Template.FindName('PageCheck', $page)
        Assert-Equal $check.Visibility $(if ($page.IsChecked) { 'Visible' } else { 'Hidden' }) 'Only the selected page displays its checkmark'
    }
    Assert-Equal $PatreonSettings.IsVisible $true 'Patreon has a visible action in global credentials'
    Assert-Equal $ComposioCredentials.IsVisible $true 'Composio has a visible action in global credentials'
    Assert-Equal $MailCredentials.IsVisible $true 'Direct mail OAuth is available in global credentials'
    $ShowSkillSettings.IsChecked = $true
    Assert-Equal $PatreonSettings.IsVisible $false 'Skills has no credential controls'
    $ShowMcpSettings.IsChecked = $true
    Assert-Equal $PatreonSettings.IsVisible $false 'MCP list has no credential controls'
    Open-ExtensionSettings -Reload
    $beforeShared = $McpSettingsRows.Children.Count
    $NativeMcpProvider.SelectedValue = 'bridge'
    $NativeMcpName.Text = 'shared-fixture'
    $NativeMcpUrl.Text = 'https://example.invalid/mcp'
    $ConnectNativeMcp.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal $McpSettingsRows.Children.Count ($beforeShared + 1) 'Shared MCP is added from its URL'
    $NativeMcpName.Text = 'duplicate-fixture'
    $NativeMcpUrl.Text = 'https://example.invalid/mcp'
    $ConnectNativeMcp.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal $McpSettingsRows.Children.Count ($beforeShared + 1) 'Duplicate shared MCP address is rejected'
    Save-ExtensionSettings
    Assert-Equal $ExtensionStatus.Text (Get-BridgeText 'Configurações de MCPs e skills aplicadas.') 'Shared MCP settings save succeeds'
    $savedMcp = foreach ($entry in (Read-ConversationPreferences $bridgeExtensionsPath)) {
        if ($entry.name -eq 'shared-fixture') { $entry }
    }
    Assert-Equal $savedMcp.url 'https://example.invalid/mcp' 'Shared MCP URL is saved and reloaded'
    Assert-Equal $savedMcp.enabled $true 'Shared MCP is enabled after Apply'
    $accountRow = $McpSettingsRows.Children | Where-Object { $_.Tag.name -eq 'shared-fixture' }
    Assert-Equal $accountRow.Children[0].Children[0].Content (Get-BridgeText 'Conta') 'HTTPS MCP exposes shared login'
    $approveStub = Join-Path $directory 'approval-fixture.mjs'
    [IO.File]::WriteAllText($approveStub, 'import readline from "node:readline"; let first = true; readline.createInterface({input:process.stdin}).on("line", line=>{if(first){first=false;console.log(JSON.stringify({kind:"approval",id:"fixture",tool:"Read",details:{path:"fixture.txt"}}));} else {console.log(line);process.exit(0);}});')
    $turn = & $actualStartRoomCall @{ action='native-send' } -Script $approveStub
    try {
        $state.NativeTurn = $turn
        Assert-Equal ($turn.Output.Wait(5000)) $true 'Native test process emitted request'
        Read-NativeRoomCall $turn 'Claude Code'
        Assert-Equal $NativeApprovalCards.Children.Count 1 'Native approval appears in the chat'
        $NativeApprovalCards.Children[0].Child.Children[2].Children[1].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        Assert-Equal ($turn.Output.Wait(5000)) $true 'Inline decision reaches harness stdin'
        Read-NativeRoomCall $turn 'Claude Code'
        Assert-Equal $turn.Result.allow $true 'Inline card accepts once'
        Assert-Equal $NativeApprovalCards.Children.Count 0 'Answered approval leaves the chat'
    } finally {
        $state.NativeTurn = $null
        if (!$turn.Process.HasExited) { $turn.Process.Kill() }
        $turn.Process.Dispose()
    }
    Assert-Equal $ShowMcpSettings.Template.FindName('PageCheck', $ShowMcpSettings).Visibility 'Visible' 'Checkmark follows a Settings page change'
    Assert-Equal $ShowSkillSettings.Template.FindName('PageCheck', $ShowSkillSettings).Visibility 'Hidden' 'Previous Settings page clears its checkmark'
    $ShowCredentialSettings.IsChecked = $true
    $showFields = ${function:Read-ConcordFields}
    function Read-ConcordFields($Title, $Fields) {
        switch ($Fields[0].Key) {
            'action' {
                if ($patreon.Pending) {
                    Assert-Equal ($Fields[0].Choices[0]) (Get-BridgeText 'Verificar token salvo') 'Retry is available first'
                    @{ action = (Get-BridgeText 'Verificar token salvo') }
                } else { @{ action = (Get-BridgeText 'Conectar campanha do Patreon') } }
            }
            'campaign' { @{ campaign = 'Fixture campaign · 456' } }
            'key' {
                Assert-Equal $Fields[0].Secret $true 'Composio key uses a masked field'
                @{ key = 'synthetic-composio-key' }
            }
            default { throw "Unexpected Patreon dialog: $Title" }
        }
    }
    Set-Item Function:\Read-BridgeMailConnection $readMailConnection
    $ComposioCredentials.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal (Read-BridgeMailConnection 'composio').apiKey 'synthetic-composio-key' 'Global Settings saves the Composio key'
    Assert-Equal ($PatreonTokenInput -is [Windows.Controls.PasswordBox]) $true 'Credentials uses a masked Patreon field'
    Assert-Equal $PatreonTokenInput.IsVisible $true 'The Patreon field is immediately visible under Credentials'
    Assert-Equal (Get-PatreonStorageStatus).available $true 'The Windows credential storage round-trips a synthetic value'
    $legacyFixture = Join-Path $directory 'legacy-patreon.dpapi'
    $legacySecret = ConvertTo-SecureString '{"pendingToken":"legacy-synthetic"}' -AsPlainText -Force
    try { Write-ConversationFile $legacyFixture (ConvertFrom-SecureString $legacySecret) }
    finally { $legacySecret.Dispose() }
    Assert-Equal (Read-PatreonConnection $legacyFixture).pendingToken 'legacy-synthetic' 'The reader accepts the legacy encrypted format'
    $legacySecret = ConvertTo-SecureString '{"backend":"composio-connect","accountId":"legacy-synthetic"}' -AsPlainText -Force
    try { Write-ConversationFile (Get-BridgeMailPath 'discordbot') (ConvertFrom-SecureString $legacySecret) }
    finally { $legacySecret.Dispose() }
    Assert-Equal (Read-BridgeMailConnection 'discordbot').accountId 'legacy-synthetic' 'Discord opens a connection saved by the old Windows reader'
    Write-BridgeMailConnection 'discordbot' @{ backend = 'composio-connect'; accountId = 'synthetic-replacement' }
    Assert-Equal (Read-BridgeMailConnection 'discordbot').accountId 'synthetic-replacement' 'Discord can update its saved connection'
    Assert-Equal ([IO.File]::ReadAllText((Get-BridgeMailPath 'discordbot')).Contains('synthetic-replacement')) $false 'The updated Discord connection is encrypted'
    $SavePatreonToken.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal $patreon.Notice (Get-BridgeText 'Cole o token de acesso do criador para conectar o Patreon.') 'An empty save gives explicit feedback'
    $PatreonTokenInput.Password = ' synthetic-fixture-token '
    $SavePatreonToken.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal ($PatreonTokenInput.Password.Length) 0 'The field clears after the token is saved'
    Assert-Equal $script:reportRequest.action 'campaigns' 'Connect requests the creator campaign list'
    Assert-Equal ($script:reportRequest.token -ceq 'synthetic-fixture-token') $true 'The confirmed token is trimmed and reaches verification'
    Assert-Equal ((Read-PatreonConnection).pendingToken -ceq 'synthetic-fixture-token') $true 'The pending token is saved before the worker returns'
    Assert-Equal ([IO.File]::ReadAllText($patreonPath).Contains('synthetic-fixture-token')) $false 'The pending token is encrypted'
    $patreon.Job.Call.Output.Result = '{"error":"patreon-auth"}'
    Receive-Patreon
    Assert-Equal $PatreonCredentialStatus.Text (Get-BridgeText 'O Patreon recusou o acesso. Verifique ou substitua o token do criador.') 'The Settings card displays the actual rejection'
    try { throw 'Synthetic error text with private data' }
    catch { Write-BridgeEvent 'test.failure' 'failed' -Failure $_ }
    $diagnosticLog = [IO.File]::ReadAllText($bridgeLogPath)
    Assert-Equal $diagnosticLog.Contains('patreon-auth') $true 'The log identifies the provider rejection'
    Assert-Equal $diagnosticLog.Contains('synthetic-fixture-token') $false 'The log does not include credentials'
    Assert-Equal $diagnosticLog.Contains('Synthetic error text with private data') $false 'The log does not include raw exception messages'
    Assert-Equal ((Get-BridgeLogTail) | Select-Object -Last 1).operation 'test.failure' 'Recent records can be read locally'
    Close-BridgeSettings
    & $bridgeAgents['discord-review'].Submit '/patreon'
    Assert-Equal $AgentConversationStatus.Text (Get-BridgeText 'O Patreon recusou o acesso. Verifique ou substitua o token do criador.') 'The agent preserves the actual rejection'
    Show-BridgeSettings
    $PatreonSettings.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    Assert-Equal ($script:reportRequest.token -ceq 'synthetic-fixture-token') $true 'Retry reuses the saved token'
    Receive-Patreon
    Assert-Equal $script:reportRequest.campaignId '456' 'Only the chosen campaign is queried'
    Assert-Equal (Read-PatreonConnection).id '456' 'Campaign is persisted before the initial report'
    $patreon.Job.Call.Output.Result = '{"error":"patreon-posts-forbidden"}'
    Receive-Patreon
    Assert-Equal (Read-PatreonConnection).id '456' 'A failed first report preserves the chosen campaign'
    Assert-Equal $patreon.Notice.Contains('campaigns.posts') $true 'A scope failure identifies the missing permission'
    [void] (Start-PatreonSnapshot)
    Receive-Patreon
    Assert-Equal ([IO.File]::ReadAllText($patreonPath).Contains('synthetic-fixture-token')) $false 'The token is encrypted on disk'
    $reportPath = Get-BridgeAgentHistory 'discord-review'
    $reportText = [IO.File]::ReadAllText($reportPath)
    Assert-Equal $reportText.Contains('Fixture post') $true 'Published posts appear in the agent'
    Assert-Equal $reportText.Contains('Fixture member') $true 'Recent members appear in the agent'
    Assert-Equal $reportText.Contains('Paid') $true 'Last charge status appears in the agent'
    Assert-Equal $reportText.Contains('synthetic-fixture-token') $false 'The token stays out of agent history'
    Close-BridgeSettings
    & $bridgeAgents['discord-review'].Submit '/patreon'
    Assert-Equal $script:reportRequest.action 'snapshot' '/patreon refreshes instead of sending a Discord or model request'
    Receive-Patreon
    $script:moderationIntent = 'patreon'
    & $bridgeAgents['discord-review'].Submit 'Confira os pagamentos do Patreon'
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'snapshot' 'A natural Patreon request reads the campaign instead of reviewing Discord'
    $reportText = [IO.File]::ReadAllText($reportPath)
    Receive-Patreon
    Assert-Equal ([IO.File]::ReadAllText($reportPath)) $reportText 'An identical snapshot creates no duplicate report'
    $patreon.NextCheck = [DateTime]::MinValue
    Sync-PatreonSnapshot
    Assert-Equal $patreon.Job.Quiet $true 'The open agent quietly monitors the selected campaign'
    $script:patreonRejected = $true
    $patreon.Job.Call.Output.Result = '{"error":"patreon-auth"}'
    Receive-Patreon
    Assert-Equal $patreon.NextCheck ([DateTime]::MaxValue) 'An invalid token pauses automatic retries'
    Assert-Equal (Read-PatreonConnection).id '456' 'Rejection does not discard the saved campaign'
    $script:patreonRejected = $false
    & $bridgeAgents['discord-review'].Submit '/summarize'
    Assert-Equal $script:reportRequest.action 'report-summary' 'Discord summary still routes to the model'
    Assert-Equal $script:reportRequest.question.Contains('Fixture member') $false 'Discord summaries do not forward private Patreon reports'
    Receive-BridgeWebSearch
    Set-Item Function:\Read-ConcordFields $showFields
    Set-Item Function:\Open-BridgeAgent $openAgent
    Close-BridgeAgent
    $click = [Windows.Controls.Button]::ClickEvent
    $roomBefore = $state.ConversationId
    $roomCount = $ConversationPicker.Items.Count
    $roomPath = $state.HistoryPath
    $roomHistory = if ([IO.File]::Exists($roomPath)) { [IO.File]::ReadAllText($roomPath) }
    foreach ($provider in 'codex','claude') {
        $nativeFolderNodes[$provider].Header.Children[1].RaiseEvent([Windows.RoutedEventArgs]::new($click))
        Assert-Equal $script:terminalSession.NativeAgent $provider 'Native plus targets its own harness'
        Assert-Equal $script:terminalSession.Id $null 'Native plus starts fresh'
        Assert-Equal $script:terminalSession.Folder $state.Workspace 'Native plus uses the current project'
    }
    foreach ($agentId in 'email','web','mail-watch','discord-review') {
        $entry = $bridgeAgents[$agentId]
        $entry.Plus.RaiseEvent([Windows.RoutedEventArgs]::new($click))
        Assert-Equal $entry.Node.Header.Children[1] $entry.Plus 'The plus is on the agent header'
        Assert-Equal $entry.Node.IsExpanded $true 'The plus expands its own group'
        Assert-Equal $state.AgentView $agentId 'The plus opens the selected specialist'
        Assert-Equal $entry.Sessions.ContainsKey($state.AgentSession) $true 'The new session belongs to its own agent'
        Sync-SessionTree
        Assert-Equal $SessionTree.SelectedItem $entry.Sessions[$state.AgentSession].Node 'Refresh keeps the agent session selected'
        Assert-Equal $ContextAttachments.Visibility 'Collapsed' 'An agent session does not display the room attachments'
        Assert-Equal $CompactSession.IsEnabled $false 'An agent session cannot compact the background room'
        Assert-Equal $AgentConversationMessages.Items.Count 0 'The transcript starts empty'
        Assert-Equal $NewSubSession.IsEnabled $false 'New subsession cannot create a room from an agent'
    }
    Assert-Equal $state.ConversationId $roomBefore 'Agent and native plus buttons leave the existing room untouched'
    Assert-Equal $ConversationPicker.Items.Count $roomCount 'Agent and native plus buttons create no Bridge room'
    $first = $state.AgentSession
    $firstPath = Get-BridgeAgentHistory 'discord-review'
    $previousReportHistory = [IO.File]::ReadAllText($reportPath)
    $entry = $bridgeAgents['discord-review']
    $script:moderationIntent = 'patreon-weekly'
    $AgentConversationDraft.Text = $weeklyPrompt
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'members-since' 'The screenshot wording reaches the weekly Patreon count'
    Assert-Equal ([DateTimeOffset] $script:reportRequest.since).DayOfWeek 'Monday' 'The current week starts on Monday'
    Assert-Equal $jobAgents.Discord $null 'The Patreon typo never starts a Discord review'
    Receive-Patreon
    $weeklyAnswer = ($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content
    Assert-Equal (($weeklyAnswer -split '\r?\n')[0]) (Get-BridgeText 'Novos inscritos no Patreon nesta semana: {0}.' @(15)) 'The weekly count is the first line of the answer'
    Assert-Equal $weeklyAnswer.Contains('Fixture campaign') $false 'The weekly count does not repeat the campaign title'
    $currentRoomHistory = if ([IO.File]::Exists($roomPath)) { [IO.File]::ReadAllText($roomPath) }
    Assert-Equal ($currentRoomHistory -ceq $roomHistory) $true 'A Patreon reply does not write to the Bridge room history'
    $AgentConversationDraft.Text = 'checque wauntos subscritores entraram essa semana'
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'members-since' 'A weekly subscriber question without the platform name reads Patreon'
    Assert-Equal $jobAgents.Discord $null 'An implicit Patreon question never starts Discord'
    Receive-Patreon
    $script:moderationIntent = 'patreon-cancellations'
    . (Join-Path $PSScriptRoot 'Bridge Control.ps1')
    $moderationTarget = Get-BridgeControlState
    [void] (Invoke-BridgeControl @{ action = 'send-moderation'; arguments = @{
        workspace = $moderationTarget.workspace; session = $moderationTarget.agentSession
        message = 'qunatos membros terminaram uam subscricao essa semana em poatreon?'
    } })
    Assert-Equal $script:reportRequest.question 'qunatos membros terminaram uam subscricao essa semana em poatreon?' 'The original wording is sent to the harness'
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'cancellations-since' 'The cancellation question reads Patreon pledge history'
    Assert-Equal $jobAgents.Discord $null 'The cancellation question never starts Discord'
    Receive-Patreon
    $cancellationAnswer = Get-BridgeText 'Membros que cancelaram uma assinatura paga no Patreon nesta semana: {0}.' @(3)
    Assert-Equal ($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content $cancellationAnswer 'The agent displays the cancellation count'
    $script:moderationIntent = 'unexpected response'
    & $entry.Submit 'Confira isso'
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'moderation-intent' 'An unexpected model response does not trigger a connector'
    Assert-Equal ($AgentConversationMessages.ItemsSource | Select-Object -Last 1).content (Get-BridgeText 'Você quer consultar o Patreon ou o Discord? Diga qual serviço e o que deseja conferir.') 'An unrecognized decision asks for clarification'
    $script:moderationIntent = 'patreon'
    & $entry.Submit 'Confira poatreon'
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'snapshot' 'The Patreon typo alone reaches the Patreon worker'
    Receive-Patreon
    $script:moderationIntent = 'discord'
    & $entry.Submit 'Quantos inscritos entraram no servidor do Discord esta semana?'
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'review' 'An explicit Discord target overrides the subscriber wording'
    Receive-DiscordReview
    Receive-BridgeWebSearch
    $AgentConversationDraft.Text = 'Confira os pagamentos do Patreon'
    $script:moderationIntent = 'patreon'
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Receive-BridgeWebSearch
    Assert-Equal $script:reportRequest.action 'snapshot' 'The visible composer routes Patreon to the Patreon worker'
    Assert-Equal $AgentConversationProgress.Visibility 'Visible' 'The agent shows activity while waiting'
    $patreon.Job.Call.Output.Result = '{"error":"patreon-auth"}'
    Receive-Patreon
    Assert-Equal $window.IsVisible $true 'A rejected Patreon token leaves the actual WPF window open'
    Assert-Equal $AgentConversationProgress.Visibility 'Collapsed' 'Progress clears after rejection'
    Assert-Equal $AgentConversationStatus.Text (Get-BridgeText 'O Patreon recusou o acesso. Verifique ou substitua o token do criador.') 'The Patreon error is visible inside the agent'
    $AgentConversationDraft.Text = '/patreon'
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Receive-Patreon
    Assert-Equal ([IO.File]::Exists($firstPath)) $true 'A successful Patreon response stays in its specialist session'
    Assert-Equal ([IO.File]::ReadAllText($reportPath) -ceq $previousReportHistory) $true 'The original report history stays untouched'
    $entry.Plus.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal ($state.AgentSession -ne $first) $true 'The second plus creates an independent session'
    Assert-Equal $AgentConversationMessages.Items.Count 0 'The second session has no Patreon messages from the first'
    [IO.File]::WriteAllText($firstPath, '{invalid')
    $entry.Sessions[$first].Node.IsSelected = $true
    Assert-Equal $state.AgentSession $first 'Selecting the sidebar item reopens the exact agent session'
    Assert-Equal $window.IsVisible $true 'A malformed history leaves the actual WPF window open'
    Assert-Equal ([IO.File]::ReadAllText($firstPath)) '{invalid' 'A malformed history is preserved'
    Assert-Equal $AgentConversationStatus.Text (Get-BridgeText 'Não foi possível ler o histórico desta sessão.') 'History failure is visible inside the agent'
    function Read-ConcordFields($Title, $Fields) { @{ name = 'Room via plus' } }
    $state.BridgeSessionFolder.Header.Children[1].RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal $ConversationPicker.Items.Count ($roomCount + 1) 'The Bridge Rooms plus creates one Bridge room'
    Assert-Equal $ConversationPicker.SelectedItem.Content 'Room via plus' 'The Bridge Rooms plus opens the named room'
    Assert-Equal $state.AgentView $null 'The Bridge Rooms plus leaves the specialist view'
    foreach ($agentId in 'email','web','mail-watch','discord-review') {
        Open-BridgeAgent $agentId
        $AgentHarness.SelectedValue = 'deepseek'
        Assert-Equal $AgentModel.SelectedValue 'deepseek-v4-pro' "$agentId selects a concrete default DeepSeek model"
        $AgentModel.SelectedValue = 'deepseek-flash'
        $AgentEffort.SelectedValue = 'high'
        Start-BridgeSpecialistCall $agentId 'Synthetic request'
        Assert-Equal $script:reportRequest.action $bridgeAgents[$agentId].ModelAction "$agentId keeps its specialist action"
        Assert-Equal $script:reportRequest.harness 'deepseek' "$agentId calls DeepSeek"
        Assert-Equal $script:reportRequest.model 'deepseek-flash' "$agentId sends the selected DeepSeek model"
        Assert-Equal $script:reportRequest.effort 'high' "$agentId sends the selected DeepSeek effort"
        Receive-BridgeWebSearch
        Close-BridgeAgent
        Open-BridgeAgent $agentId
        Assert-Equal $AgentHarness.SelectedValue 'deepseek' "$agentId restores the selected harness"
        Assert-Equal $AgentEffort.SelectedValue 'high' "$agentId restores the selected effort"
        if ($agentId -ne 'web') {
            $AgentHarness.SelectedValue = 'qwen'
            $AgentModel.SelectedValue = 'qwen4-max'
            Start-BridgeSpecialistCall $agentId 'Synthetic request'
            Assert-Equal $script:reportRequest.harness 'qwen' "$agentId calls Qwen Code"
            Assert-Equal $script:reportRequest.model 'qwen4-max' "$agentId sends the selected Qwen model"
            Assert-Equal $script:reportRequest.effort '' "$agentId leaves effort to Qwen Code"
            Receive-BridgeWebSearch
        }
        Close-BridgeAgent
    }
    function Find-TestAgentCard($Element) {
        if ($Element -is [Windows.Controls.Border] -and $Element.Name -eq 'AgentMessageCard') { return $Element }
        for ($i = 0; $i -lt [Windows.Media.VisualTreeHelper]::GetChildrenCount($Element); $i++) {
            $card = Find-TestAgentCard ([Windows.Media.VisualTreeHelper]::GetChild($Element, $i))
            if ($card) { return $card }
        }
    }
    Assert-Equal ((ConvertTo-BridgeScheduleTimes '22:00, 09:00, 18:00, 09:00') -join ',') '09:00,18:00,22:00' 'Scheduled jobs accept multiple daily times'
    $invalidSchedule = $false
    try { ConvertTo-BridgeScheduleTimes '24:00' | Out-Null } catch { $invalidSchedule = $true }
    Assert-Equal $invalidSchedule $true 'Scheduled jobs reject invalid times'
    Open-BridgeAgent 'schedules'
    Assert-Equal $AgentHarness.Items.Count 5 'Scheduled tasks use the same five harness selectors'
    & $bridgeAgents.schedules.Submit 'Synthetic scheduled prompt'
    Assert-Equal $script:reportRequest.action 'scheduled-prompt' 'A manual preview uses the same worker action as a recurring task'
    Receive-BridgeWebSearch
    Show-BridgeSettings 'cron'
    $window.UpdateLayout()
    Assert-Equal $CronSettingsSection.IsVisible $true 'Cron Jobs has its own global settings page'
    Assert-Equal $McpSettingsSection.IsVisible $false 'MCPs do not occupy the Cron Jobs page'
    $CronNew.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal $CronEditor.Visibility 'Visible' 'New job opens the inline editor'
    $CronName.Text = 'Example job'
    $CronPrompt.Text = 'Write a summary.'
    $CronTimes.Text = '09:00, 18:00'
    $CronHarness.SelectedValue = 'claude'
    Assert-Equal (@($CronModel.Items | ForEach-Object Tag) -contains 'sonnet') $true 'The Cron editor populates Claude model choices'
    $CronModel.SelectedValue = 'sonnet'
    Assert-Equal $CronModel.SelectedItem.Tag 'sonnet' 'The Cron editor selects Sonnet'
    $CronEffort.SelectedValue = 'low'
    $CronDay.SelectedValue = 'Monday'
    Assert-Equal (Get-BridgeSpecialistModel 'Example job' $CronHarness $CronModel $CronEffort).model 'sonnet' 'The editor passes the selected model to the scheduler'
    function Save-BridgeSchedule($Name,$Id,$Path,$Prompt,$Times,$Day,$Model,$Title,[switch]$Paused) {
        Write-ConversationFile $Path (ConvertTo-Json @{
            name=$Title; prompt=$Prompt; times=$Times; day=$Day; harness=$Model.harness
            model=$Model.model; pickerModel=$Model.pickerModel; effort=$Model.effort
        } -Compress)
    }
    $CronSave.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal $CronRows.Items.Count 1 'The saved job appears in the table'
    Assert-Equal $CronRows.SelectedItem.name 'Example job' 'The table lists the job name'
    Assert-Equal $CronRows.SelectedItem.prompt 'Write a summary.' 'The table lists the instructions'
    Assert-Equal $CronRows.SelectedItem.config.model 'sonnet' 'The job retains the selected model'
    Assert-Equal $CronRows.SelectedItem.config.effort 'low' 'The job retains the selected effort'
    Assert-Equal $CronRows.SelectedItem.config.day 'Monday' 'The job retains the scheduled weekday'
    Assert-Equal ($CronRows.SelectedItem.config.times -join ',') '09:00,18:00' 'The job retains both times'
    $savedCron = $CronRows.SelectedItem.id
    $CronEdit.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal $CronPrompt.Text 'Write a summary.' 'Edit restores the original instructions'
    $CronPrompt.Text = 'Write a shorter summary.'
    $CronSave.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal $CronRows.Items.Count 1 'Editing does not duplicate the job'
    Assert-Equal $CronRows.SelectedItem.id $savedCron 'Editing keeps the original run history'

    $codexFixture = Join-Path $directory 'cron-codex'
    $claudeFixture = Join-Path $directory 'cron-claude-app'
    $claudeHomeFixture = Join-Path $directory 'cron-claude-home'
    $geminiFixture = Join-Path $directory 'cron-antigravity'
    $codexJob = Join-Path $codexFixture 'automations/codex-job/automation.toml'
    $claudeCatalog = Join-Path $claudeFixture 'claude-code-sessions/account/workspace/scheduled-tasks.json'
    $claudePrompt = Join-Path $claudeHomeFixture 'scheduled-tasks/claude-job/SKILL.md'
    $geminiJob = Join-Path $geminiFixture 'sidecars/gemini-job/sidecar.json'
    foreach ($path in @($codexJob, $claudeCatalog, $claudePrompt, $geminiJob)) {
        [void] [IO.Directory]::CreateDirectory((Split-Path $path))
    }
    $codexRecord = 'id = "codex-job"', 'name = "Codex job"', 'prompt = """First line', 'status = "PAUSED"', 'Last line"""',
        'rrule = "RRULE:FREQ=DAILY;BYHOUR=10;BYMINUTE=0"', 'model = "configured-model"', 'reasoning_effort = "low"', 'status = "ACTIVE"'
    Write-ConversationFile $codexJob ($codexRecord -join [Environment]::NewLine)
    $registry = ConvertTo-Json -Depth 4 @{scheduledTasks=@(@{
        id='claude-job';displayName='Claude job';cronExpression='0 18 * * 1';enabled=$false;model='sonnet'
    })}
    Write-ConversationFile $claudeCatalog $registry
    $claudeHeader = @('---','name: claude-job','description: Local test','---','') -join [Environment]::NewLine
    Write-ConversationFile $claudePrompt ($claudeHeader + 'Original instructions.')
    Write-ConversationFile $geminiJob (ConvertTo-Json @{display_name='Antigravity job';builtin='schedule';args=@(
        'CRON_TZ=Europe/Berlin 0 9 * * 1','agentapi','new-conversation','--','Check the weekly report.'
    )})
    Write-ConversationFile (Join-Path $geminiFixture 'config.json') (ConvertTo-Json -Depth 4 @{sidecars=@{'gemini-job'=@{enabled=$true}}})
    function Read-BridgeNativeCronSources { Get-BridgeNativeCronRows @($codexFixture) $claudeFixture $claudeHomeFixture $geminiFixture }
    Update-BridgeCronRows
    Assert-Equal $CronRows.Items.Count 4 'Bridge and the three native sources are listed once'
    $codexRow = $CronRows.Items | Where-Object origin -eq 'Codex'
    Assert-Equal $codexRow.status (Get-BridgeText 'Ativo') 'Codex reads status after a multiline prompt'
    Assert-Equal $codexRow.modelLabel 'configured-model · low' 'Codex reads model and effort'
    Assert-Equal ($codexRow.prompt -like '*Last line') $true 'Codex reads the full multiline prompt'
    $geminiRow = $CronRows.Items | Where-Object origin -eq 'Antigravity'
    Assert-Equal $geminiRow.scheduleSource 'CRON_TZ=Europe/Berlin 0 9 * * 1' 'Antigravity retains the schedule timezone'
    Assert-Equal $geminiRow.status (Get-BridgeText 'Ativo') 'Antigravity reads enabled status from config'
    $CronRows.SelectedItem = $geminiRow
    Assert-Equal $CronRun.IsEnabled $false 'Native jobs do not run again through the Windows scheduler'
    Assert-Equal $CronEdit.IsEnabled $false 'A native job without an edit interface is read-only'
    $CronRows.SelectedItem = $CronRows.Items | Where-Object origin -eq 'Claude Code'
    Assert-Equal $CronRows.SelectedItem.status (Get-BridgeText 'Pausado') 'Claude reads the registry state'
    Assert-Equal $CronEdit.IsEnabled $true 'A supported Claude Code prompt can be edited in place'
    $CronEdit.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    $CronPrompt.Text = 'Updated in Bridge.'
    $CronSave.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal ([IO.File]::ReadAllText($claudePrompt).TrimEnd()) ($claudeHeader + 'Updated in Bridge.') 'Only the native prompt body changes'
    Assert-Equal ([IO.File]::ReadAllText($claudeCatalog)) $registry 'The native schedule and state are preserved'
    Write-ConversationFile $claudeCatalog ($registry.Replace('0 18 * * 1','0 21 * * 1'))
    Update-BridgeCronRows
    Assert-Equal $CronRows.SelectedItem.recurrence "$(Get-BridgeCronDay 'Monday') · 21:00" 'An edit in the origin is reflected without a new job'
    $CronEdit.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Write-ConversationFile $claudePrompt ($claudeHeader + 'Changed in Claude.')
    $CronPrompt.Text = 'Stale change.'
    $CronSave.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    Assert-Equal ([IO.File]::ReadAllText($claudePrompt)) ($claudeHeader + 'Changed in Claude.') 'An origin edit is never overwritten by a stale editor'
    $CronCancel.RaiseEvent([Windows.RoutedEventArgs]::new($click))
    [IO.File]::Delete($geminiJob)
    Update-BridgeCronRows
    Assert-Equal $CronRows.Items.Count 3 'Removal in the original app also removes the synced row'
    Assert-Equal @(Get-ChildItem -LiteralPath $directory -Filter 'agent-schedules*.schedule.json').Count 1 'Native jobs never become Bridge scheduler definitions'
    Close-BridgeSettings
    $window.Width = 1880
    Open-BridgeAgent 'discord-review'
    $longReport = ((1..100 | ForEach-Object { "Report line $_" }) + 'Final report line') -join [Environment]::NewLine
    Add-BridgeAgentMessage 'discord-review' 'patreon' 'Patreon' $longReport
    $window.UpdateLayout()
    $scroll = $AgentConversationMessages.Template.FindName('AgentMessagesScroll', $AgentConversationMessages)
    Assert-Equal ($scroll.ScrollableHeight -gt $scroll.ViewportHeight) $true 'The last report is taller than the viewport'
    Assert-Equal ([Math]::Abs($scroll.VerticalOffset - $scroll.ScrollableHeight) -lt 1) $true 'A long agent reply scrolls to the actual bottom'
    $lastItem = $AgentConversationMessages.ItemContainerGenerator.ContainerFromIndex($AgentConversationMessages.Items.Count - 1)
    $card = Find-TestAgentCard $lastItem
    Assert-Equal ($scroll.ViewportWidth -gt 780 -and $card.ActualWidth -gt 768) $true 'The report expands past the old width limit on a wide window'
    $presenter = $scroll.Template.FindName('PART_ScrollContentPresenter', $scroll)
    $bottom = $card.TranslatePoint([Windows.Point]::new(0, $card.ActualHeight), $presenter).Y
    Assert-Equal ($bottom -gt 0 -and $bottom -le ($presenter.ActualHeight + 1)) $true 'The bottom of the report is visible above the composer'
    Close-BridgeAgent
    $ReplyRounds.SelectedValue = '3'
    Assert-Equal ([int] $ReplyRounds.SelectedValue) 3 'Select three reply rounds'
    $startPhase = ${function:Start-ConversationPhase}
    $finishRound = ${function:Finish-Round}
    $phases = [Collections.Generic.List[int]]::new()
    function Start-ConversationPhase { $phases.Add($state.Round.Phase); $state.Round.Pending['fixture'] = $true }
    function Finish-Round { $state.Round = $null }
    try {
        $state.Round = @{ Phase = 1; ReplyRounds = [int] $ReplyRounds.SelectedValue; Pending = @{}; Errors = @() }
        foreach ($index in 1..4) {
            $state.Round.Pending.Clear()
            Receive-Participants
        }
        Assert-Equal ($phases -join ',') '2,3,4' 'Three reply rounds follow the initial response'
        Assert-Equal $state.Round $null 'The room stops after the selected rounds'
    } finally {
        $state.Round = $null
        Set-Item Function:\Start-ConversationPhase $startPhase
        Set-Item Function:\Finish-Round $finishRound
    }
    $parentRoom = $state.ConversationId
    $childRoom = [Guid]::NewGuid().ToString('N')
    $state.Round = @{ Delegation = $true; DelegateSessions = @{}; Pending = @{}; ProjectMode = $false
        claude = @{ Label = 'Claude Test'; Model = 'sonnet' }; codex = @{ Label = 'Codex Test'; Model = 'codex-test' } }
    try {
        Receive-BridgeDelegation @{ kind = 'delegation-start'; id = $childRoom; parent = $parentRoom; agent = 'codex'; task = 'Child task' }
        Assert-Equal $state.ConversationId $parentRoom 'The selected room stays on the parent during the run'
        Assert-Equal $state.ConversationParents[$childRoom] $parentRoom 'The child is grouped under the parent'
        Receive-BridgeDelegation @{ kind = 'delegation-result'; id = $childRoom; parent = $parentRoom; agent = 'codex'; reply = 'Child result' }
        Assert-Equal $state.History[-1].content 'Child result' 'The result appears in the parent timeline'
        Assert-Equal $state.History[-1].childRoom $childRoom 'The timeline links to the child'
    } finally { $state.Round = $null }
    Show-Status
    Open-BridgeDelegatedRoom $childRoom
    Assert-Equal $state.ConversationId $childRoom 'The link opens the child conversation'
    Assert-Equal $state.History[-1].content 'Child result' 'Child history persists its answer'
    Assert-Equal ([bool] $ClaudeActive.IsChecked) $false 'The parent provider is inactive in the child'
    Assert-Equal ([bool] $CodexActive.IsChecked) $true 'The assigned provider is active in the child'
    "PASS ($bridgeLanguage) Room routes, native routes, keyboard, settings, session management, invitations, grouped session buttons, Patreon, specialist models, long agent reports, reply rounds and delegation"
} finally { $window.Close() }
'@
    [IO.File]::WriteAllText($fixture,$source + $checks,[Text.UTF8Encoding]::new($true))
    $winPS = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    & $winPS -NoProfile -STA -File $fixture -Preview 'fixture' -TestWorkspace $workspace
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
} finally {
    [IO.File]::Delete($fixture)
    $resolved = (Resolve-Path -LiteralPath $workspace).Path
    if ($resolved -eq $workspace -and (Split-Path $resolved) -eq $app) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
