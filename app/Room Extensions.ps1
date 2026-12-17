$bridgeExtensionsPath = Join-Path $directory 'bridge.extensions.json'
$extensionEditor = @{ Loaded = $false; Dirty = $false; Snapshot = $null; PreviousView = $null
    Job = $null; Writing = $false; Workspace = $null; Items = @(); Unavailable = @(); InSettings = $false; ContextWasOpen = $false }

function Update-ExtensionEditor {
    $EmptyMcpSettings.Visibility = if ($McpSettingsRows.Children.Count) { 'Collapsed' } else { 'Visible' }
    $BridgeSkillsHeading.Visibility = if ($SkillSettingsRows.Children.Count) { 'Visible' } else { 'Collapsed' }
    $SaveExtensions.IsEnabled = $ResetExtensions.IsEnabled = $extensionEditor.Dirty
    $ExtensionActions.Visibility = if ($extensionEditor.Dirty) { 'Visible' } else { 'Collapsed' }
}

function Set-ExtensionEditorDirty { $extensionEditor.Dirty = $true; Update-ExtensionEditor }

function Add-ExtensionSettingsRow($Entry) {
    $list = if ($Entry.kind -eq 'mcp') { $McpSettingsRows } else { $SkillSettingsRows }
    if (@($list.Children | Where-Object { $_.Tag.name -eq $Entry.name }).Count) { return }
    $row = [Windows.Controls.DockPanel]::new()
    $row.Tag = $Entry
    $row.Margin = '0,0,0,7'
    $remove = [Windows.Controls.Button]::new()
    $remove.Content = Get-BridgeText 'Remover'
    $remove.Style = $window.Resources['SecondaryButton']
    [Windows.Controls.DockPanel]::SetDock($remove, 'Right')
    [void] $row.Children.Add($remove)
    $check = [Windows.Controls.CheckBox]::new()
    $check.Style = $window.Resources['SkillSwitch']
    $check.Content = $Entry.name
    $check.IsChecked = [bool] $Entry.enabled
    $check.ToolTip = $Entry.path
    [void] $row.Children.Add($check)
    [void] $list.Children.Add($row)
    $check.Add_Checked({ Set-ExtensionEditorDirty })
    $check.Add_Unchecked({ Set-ExtensionEditorDirty })
    $remove.Add_Click({
        [void] $list.Children.Remove($row)
        Set-ExtensionEditorDirty
    }.GetNewClosure())
}

function Open-ExtensionSettings([switch] $Reload) {
    if (!$Reload -and $extensionEditor.Loaded) { return }
    $extensionEditor.Loaded = $true
    $extensionEditor.Dirty = $false
    $extensionEditor.Snapshot = if ([IO.File]::Exists($bridgeExtensionsPath)) { [IO.File]::ReadAllText($bridgeExtensionsPath) }
    $McpSettingsRows.Children.Clear()
    $SkillSettingsRows.Children.Clear()
    $ExtensionStatus.Text = ''
    foreach ($entry in (Read-ConversationPreferences $bridgeExtensionsPath)) {
        if ($entry) { Add-ExtensionSettingsRow $entry }
    }
    Update-ExtensionEditor
}

function Show-NativeSkillRows {
    $NativeSkillRows.Children.Clear()
    foreach ($provider in 'codex','claude') {
        $label = if ($provider -eq 'codex') { 'Codex' } else { 'Claude Code' }
        $title = [Windows.Controls.TextBlock]::new()
        $title.Text = $label
        $title.FontWeight = 'SemiBold'
        $title.Margin = '0,10,0,6'
        [void] $NativeSkillRows.Children.Add($title)
        $items = @($extensionEditor.Items | Where-Object provider -eq $provider | Sort-Object name)
        foreach ($item in $items) {
            $check = [Windows.Controls.CheckBox]::new()
            $check.Style = $window.Resources['SkillSwitch']
            $check.Margin = '0,0,0,6'
            $check.Tag = $item
            $check.Content = if ($item.scope -eq 'project') { Get-BridgeText '{0} · Projeto' @($item.name) } else { $item.name }
            $check.IsChecked = [bool] $item.enabled
            $check.IsEnabled = !$item.locked
            $check.ToolTip = if ($item.locked) { Get-BridgeText 'Esta skill é controlada pelas configurações do projeto.' } else { $item.path }
            [void] $check.Add_Click({
                param($sender, $eventArgs)
                Start-NativeSkills $sender.Tag ([bool] $sender.IsChecked)
            })
            [void] $NativeSkillRows.Children.Add($check)
        }
        if (!$items.Count) {
            $empty = [Windows.Controls.TextBlock]::new()
            $empty.Text = if ($provider -in $extensionEditor.Unavailable) {
                Get-BridgeText 'Não foi possível carregar as skills deste harness.'
            } else { Get-BridgeText 'Nenhuma skill encontrada.' }
            [void] $NativeSkillRows.Children.Add($empty)
        }
    }
}

function Start-NativeSkills($Item = $null, [bool] $Enabled = $false) {
    if ($extensionEditor.Job) { return }
    $workspace = $state.Workspace
    $request = @{ directory = $directory; workspace = $workspace; action = 'native-skill-list' }
    if ($Item -and $extensionEditor.Workspace -ne $workspace) { Start-NativeSkills; return }
    if ($Item) {
        $request.action = 'native-skill-write'
        $request.provider = $Item.provider
        $request.path = $Item.path
        $request.enabled = $Enabled
    }
    try {
        $extensionEditor.Job = Start-RoomCall $request
        $extensionEditor.Writing = [bool] $Item
        $extensionEditor.Workspace = $workspace
        if (!$Item) { $NativeSkillRows.Children.Clear() }
        $NativeSkillStatus.Text = if ($Item) { Get-BridgeText 'Salvando a skill…' } else { Get-BridgeText 'Carregando skills…' }
        $NativeSkillRows.IsEnabled = $RefreshSkills.IsEnabled = $false
        Show-Status
    } catch {
        $NativeSkillStatus.Text = Get-BridgeText 'Não foi possível atualizar as skills.'
        Show-NativeSkillRows
    }
}

function Receive-NativeSkills {
    $job = $extensionEditor.Job
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    try {
        $data = ConvertFrom-Json $job.Output.GetAwaiter().GetResult()
        if ($job.Process.ExitCode -or $data.error) { throw 'Skill operation failed' }
        if ($extensionEditor.Writing) {
            if (!$data.saved) { throw 'Missing saved skill' }
            $item = $extensionEditor.Items | Where-Object { $_.provider -eq $data.saved.provider -and $_.path -eq $data.saved.path } | Select-Object -First 1
            if ($item) { $item.enabled = $data.saved.enabled }
            $NativeSkillStatus.Text = Get-BridgeText 'Preferência da skill salva.'
        } else {
            $extensionEditor.Items = @($data.items | Where-Object { $_ })
            $extensionEditor.Unavailable = @($data.unavailable)
            $NativeSkillStatus.Text = Get-BridgeText 'As skills nativas listadas são do Codex e do Claude Code (pessoais e do projeto).'
        }
    } catch {
        $NativeSkillStatus.Text = Get-BridgeText 'Não foi possível atualizar as skills.'
        if (!$extensionEditor.Writing) {
            $extensionEditor.Items = @()
            $extensionEditor.Unavailable = @('codex','claude')
        }
    } finally {
        $job.Process.Dispose()
        $extensionEditor.Job = $null
        $extensionEditor.Writing = $false
        $NativeSkillRows.IsEnabled = $RefreshSkills.IsEnabled = $true
        Show-NativeSkillRows
        Show-Status
    }
    if ($Sections.SelectedItem -eq $SettingsTab -and $extensionEditor.Workspace -ne $state.Workspace) {
        Start-NativeSkills
    }
}

function Show-ExtensionPage {
    $skills = [bool] $ShowSkillSettings.IsChecked
    $SkillSettingsSection.Visibility = if ($skills) { 'Visible' } else { 'Collapsed' }
    $McpSettingsSection.Visibility = if ($skills) { 'Collapsed' } else { 'Visible' }
    if ($skills -and $Sections.SelectedItem -eq $SettingsTab -and $extensionEditor.Workspace -ne $state.Workspace) {
        Start-NativeSkills
    }
}

function Show-BridgeSettings([string] $Page = 'skills') {
    if ($Sections.SelectedItem -ne $SettingsTab) { $extensionEditor.PreviousView = $Sections.SelectedItem }
    if ($Page -eq 'mcp') { $ShowMcpSettings.IsChecked = $true } else { $ShowSkillSettings.IsChecked = $true }
    $Sections.SelectedItem = $SettingsTab
    Open-ExtensionSettings
    Show-ExtensionPage
}

function Close-BridgeSettings {
    $Sections.SelectedItem = if ($extensionEditor.PreviousView) { $extensionEditor.PreviousView } else { $RoomTab }
}

function Import-ExtensionMcp {
    $picker = [Microsoft.Win32.OpenFileDialog]::new()
    $picker.Filter = 'JSON (*.json)|*.json'
    if (!$picker.ShowDialog($window)) { return }
    $importError = Get-BridgeText 'Arquivo inválido. Use uma configuração JSON com mcpServers.'
    try {
        $path = $picker.FileName
        $config = ConvertFrom-Json ([IO.File]::ReadAllText($path))
        $servers = @($config.mcpServers.PSObject.Properties | Where-Object Name -Match '^[a-zA-Z0-9_-]{1,48}$')
        if (!$servers.Count) { throw $importError }
        foreach ($server in $servers) { Add-ExtensionSettingsRow @{ kind = 'mcp'; name = $server.Name; path = $path; enabled = $false } }
        $ExtensionStatus.Text = ''
        if (@($servers | Where-Object { $_.Value.autoApprove.Count }).Count) {
            $ExtensionStatus.Text = Get-BridgeText 'Este arquivo pode conter ferramentas marcadas para aprovação automática. Confira a configuração antes de habilitar o MCP.'
        }
        Set-ExtensionEditorDirty
    } catch { $ExtensionStatus.Text = $importError }
}

function Save-ExtensionSettings {
    $lock = $null
    try {
        $path = $bridgeExtensionsPath
        $lock = [IO.File]::Open($path + '.lock', 'OpenOrCreate', 'ReadWrite', 'None')
        $current = if ([IO.File]::Exists($path)) { [IO.File]::ReadAllText($path) }
        if ($current -cne $extensionEditor.Snapshot) {
            throw (Get-BridgeText 'Os recursos foram alterados em outra janela. Descarte as alterações para recarregar.')
        }
        $entries = @(foreach ($row in @($McpSettingsRows.Children) + @($SkillSettingsRows.Children)) {
            $entry = $row.Tag
            [ordered] @{ kind = $entry.kind; name = $entry.name; path = $entry.path; enabled = [bool] $row.Children[1].IsChecked }
        })
        Write-ConversationFile $path (ConvertTo-Json -InputObject $entries -Depth 4 -Compress)
        Open-ExtensionSettings -Reload
        $ExtensionStatus.Text = Get-BridgeText 'Configurações de MCPs e skills aplicadas.'
        Show-Status
    } catch { $ExtensionStatus.Text = Get-BridgeText 'Não foi possível aplicar os recursos. {0}' @($_.Exception.Message) }
    finally { if ($lock) { $lock.Dispose() } }
}

$Sections.Add_SelectionChanged({
    if ($_.Source -ne $Sections) { return }
    if ($Sections.SelectedItem -eq $SettingsTab -and !$extensionEditor.InSettings) {
        $extensionEditor.ContextWasOpen = $ContextSidebar.Visibility -eq 'Visible'
        $extensionEditor.InSettings = $true
        Set-ConcordContextVisible $false
    } elseif ($Sections.SelectedItem -ne $SettingsTab -and $extensionEditor.InSettings) {
        $extensionEditor.InSettings = $false
        Set-ConcordContextVisible $extensionEditor.ContextWasOpen
    }
})

$OpenSettings.Add_Click({
    if ($Sections.SelectedItem -eq $SettingsTab) { Close-BridgeSettings } else { Show-BridgeSettings }
})
$BackFromSettings.Add_Click({ Close-BridgeSettings })
$ShowSkillSettings.Add_Checked({ Show-ExtensionPage })
$ShowMcpSettings.Add_Checked({ Show-ExtensionPage })
$RefreshSkills.Add_Click({ Start-NativeSkills })
$ImportMcp.Add_Click({ Import-ExtensionMcp })
$SaveExtensions.Add_Click({ Save-ExtensionSettings })
$ResetExtensions.Add_Click({ Open-ExtensionSettings -Reload })
