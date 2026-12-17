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
function New-RoomSession([string] $Name) { $script:called = "new:$Name" }
function Save-ConversationPreferences([string] $Name) { $script:called = "rename:$Name" }
function Show-ConcordChanges($Path) { $script:called = "diff:$Path" }
function Start-ConnectionDiagnostics { $script:called = 'diagnostics' }
function Choose-RoomWorkspace { $script:called = 'project' }
function Open-BridgeAgent($Name) { $script:called = "agent:$Name" }
function Start-BridgeMailSearch($Query) { $script:called = "email:$Query" }
function Start-BridgeWebSearch($Query) { $script:called += ":$Query" }
function Show-ConcordText($Title,$Content) { $script:called = 'details' }
function Show-NativeTerminal($Session,$Command) { $script:called = "terminal:$Command" }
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

    function Start-RoomCall($Request) {
        $script:reportRequest = $Request
        $process = [pscustomobject] @{ HasExited = $true; ExitCode = 0 }
        $process | Add-Member ScriptMethod Dispose {}
        $output = switch ($Request.action) {
            'review' { '{"reviewed":1,"textAvailable":true,"flags":[],"excerpts":[{"text":"Example message"}]}' }
            'discord-answer' { '{"reply":"Example answer"}' }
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
        Assert-Equal $AgentHarness.Items.Count 3 "$agentId lists the three report harnesses"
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
    function Read-BridgeMailConnection($Provider) { return @{ backend = 'composio-connect' } }
    function Read-ConcordFields($Title, $Fields) {
        $script:discordSetupAsked = $true
        return @{ channel = 'https://discord.com/channels/111111111111111111/222222222222222222' }
    }
    $state.AgentView = 'discord-review'
    $AgentConversationDraft.Text = 'Confira as últimas mensagens'
    $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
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
    & $bridgeAgents['discord-review'].Submit '/review'
    Assert-Equal $script:reportRequest.includeText $false 'Rules-only command does not forward message text'
    Receive-DiscordReview
    Assert-Equal ($null -eq $state.WebJob) $true 'Rules-only command does not start a model'
    $state.AgentView = $null
    Assert-Equal ((Get-BridgeAgentHistory 'mail-watch') -eq (Get-BridgeAgentHistory 'discord-review')) $false 'New agents keep separate histories'
    Assert-Equal $SettingsTab.Visibility 'Collapsed' 'Settings is absent from room tabs'
    $OpenSettings.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
    $window.UpdateLayout()
    Assert-Equal $Sections.SelectedItem $SettingsTab 'Gear opens global settings'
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
    "PASS ($bridgeLanguage) Room routes, native routes, keyboard, and global settings"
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
