$bridgeExtensionsPath = Join-Path $directory 'bridge.extensions.json'
$extensionEditor = @{ Loaded = $false; Dirty = $false; Snapshot = $null; PreviousView = $null
    Job = $null; Writing = $false; Workspace = $null; Items = @(); Unavailable = @(); InSettings = $false; ContextWasOpen = $false }

$sharedMcpLogin = @{ Job = $null }

function Start-SharedMcpLogin($Entry) {
    if ($sharedMcpLogin.Job) { return }
    $options = Read-ConcordFields (Get-BridgeText 'Conta do MCP compartilhado') @(
        @{ Key = 'action'; Label = (Get-BridgeText 'Ação'); Choices = @((Get-BridgeText 'Entrar'), (Get-BridgeText 'Desconectar')) },
        @{ Key = 'issuer'; Label = (Get-BridgeText 'Endereço HTTPS do servidor de login, se for diferente do endereço do MCP') },
        @{ Key = 'clientId'; Label = (Get-BridgeText 'Client ID OAuth (opcional)') },
        @{ Key = 'clientSecret'; Label = (Get-BridgeText 'Client secret OAuth (opcional)'); Secret = $true }
    )
    if (!$options) { return }
    try {
        $action = if ($options.action -eq (Get-BridgeText 'Desconectar')) { 'shared-mcp-disconnect' } else { 'shared-mcp-connect' }
        $sharedMcpLogin.Job = Start-RoomCall @{ action = $action; directory = $directory; url = $Entry.url; issuer = $options.issuer
            clientId = $options.clientId; clientSecret = $options.clientSecret }
        $NativeMcpStatus.Text = if ($action -eq 'shared-mcp-connect') { Get-BridgeText 'Conclua o login do MCP no navegador.' } else { Get-BridgeText 'Desconectando…' }
    } catch { $NativeMcpStatus.Text = Get-BridgeText 'Não foi possível iniciar o login do MCP.' }
}

function Receive-SharedMcpLogin {
    $job = $sharedMcpLogin.Job
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    try {
        $result = ConvertFrom-Json $job.Output.GetAwaiter().GetResult()
        $NativeMcpStatus.Text = if ($job.Process.ExitCode -or $result.error) {
            Get-BridgeText 'O login do MCP falhou. Confira o endereço e a origem do servidor de login.'
        } elseif ($result.connected) { Get-BridgeText 'Conta conectada para as salas do Bridge.' }
        else { Get-BridgeText 'Conta compartilhada desconectada.' }
    } finally {
        $job.Process.Dispose()
        $sharedMcpLogin.Job = $null
    }
}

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
    $actions = [Windows.Controls.StackPanel]::new()
    $actions.Orientation = 'Horizontal'
    if ($Entry.url -like 'https://*') {
        $account = [Windows.Controls.Button]::new()
        $account.Content = Get-BridgeText 'Conta'
        $account.Style = $window.Resources['SecondaryButton']
        $account.Margin = '0,0,6,0'
        $account.Add_Click({ Start-SharedMcpLogin $Entry }.GetNewClosure())
        [void] $actions.Children.Add($account)
    }
    [void] $actions.Children.Add($remove)
    [Windows.Controls.DockPanel]::SetDock($actions, 'Right')
    [void] $row.Children.Add($actions)
    $check = [Windows.Controls.CheckBox]::new()
    $check.Style = $window.Resources['SkillSwitch']
    $check.Content = $Entry.name
    $check.IsChecked = [bool] $Entry.enabled
    $check.ToolTip = if ($Entry.url) { $Entry.url } else { $Entry.path }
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

$nativeMcps = @{ Job = $null; Writing = $false; Workspace = $null; Items = @(); Unavailable = @(); Result = '' }

function Show-NativeMcpRows {
    $NativeMcpRows.Children.Clear()
    foreach ($provider in 'codex','claude','gemini','qwen') {
        $title = [Windows.Controls.TextBlock]::new()
        $title.Text = @{codex='Codex';claude='Claude Code';gemini='Antigravity';qwen='Qwen Code'}[$provider]
        $title.FontWeight = 'SemiBold'
        $title.Margin = '0,8,0,4'
        [void] $NativeMcpRows.Children.Add($title)
        $items = @($nativeMcps.Items | Where-Object provider -eq $provider | Sort-Object name, scope)
        foreach ($item in $items) {
            $scope = switch ($item.scope) {
                'user' { Get-BridgeText 'Global' }
                'project' { Get-BridgeText 'Neste projeto' }
                'local' { Get-BridgeText 'Local' }
                'managed' { Get-BridgeText 'Gerenciado na origem' }
                default { Get-BridgeText 'Configuração efetiva' }
            }
            if ($item.writable) {
                $row = [Windows.Controls.CheckBox]::new()
                $row.Style = $window.Resources['SkillSwitch']
                $row.Tag = $item
                $row.Content = if ($item.controlScope -eq 'project' -and $item.scope -ne 'project') {
                    Get-BridgeText '{0} · {1} · chave deste projeto' @($item.name, $scope)
                } else { "$($item.name) · $scope" }
                if ($provider -eq 'claude') { $row.ToolTip = Get-BridgeText 'As aprovações do Claude Code continuam valendo.' }
                $row.IsChecked = [bool] $item.enabled
                $row.Add_Click({
                    param($sender, $eventArgs)
                    $enabled = [bool] $sender.IsChecked
                    $sender.IsChecked = [bool] $sender.Tag.enabled
                    Start-NativeMcpSettings $sender.Tag $enabled
                })
            } else {
                $row = [Windows.Controls.TextBlock]::new()
                $status = if ($null -eq $item.enabled) { Get-BridgeText 'Gerenciado na origem' }
                    elseif ($item.enabled) { Get-BridgeText 'Ativo' } else { Get-BridgeText 'Inativo' }
                $row.Text = "$($item.name) · $scope · $status"
                $row.ToolTip = Get-BridgeText 'Altere este MCP no harness original.'
            }
            $row.Margin = '0,0,0,5'
            [void] $NativeMcpRows.Children.Add($row)
        }
        if (!$items.Count) {
            $notice = [Windows.Controls.TextBlock]::new()
            $notice.Text = if ($provider -in $nativeMcps.Unavailable) {
                Get-BridgeText 'Não foi possível consultar os MCPs nativos.'
            } else { Get-BridgeText 'Nenhum MCP nativo encontrado.' }
            [void] $NativeMcpRows.Children.Add($notice)
        }
    }
}

function Start-NativeMcpSettings($Item = $null, [bool] $Enabled = $false, [switch] $Register) {
    if ($nativeMcps.Job) { return }
    $workspace = $state.Workspace
    if ($Item -and $nativeMcps.Workspace -ne $workspace) { Start-NativeMcpSettings; return }
    $request = @{ action='native-mcp-list'; directory=$directory; workspace=$workspace }
    if ($Register) {
        $request.action = 'native-mcp-add'
        $request.provider = [string] $NativeMcpProvider.SelectedValue
        $request.name = $NativeMcpName.Text.Trim()
        $request.url = $NativeMcpUrl.Text.Trim()
    } elseif ($Item) {
        $request.action = 'native-mcp-write'
        $request.provider = $Item.provider
        $request.name = $Item.name
        $request.enabled = $Enabled
    }
    try {
        $nativeMcps.Job = Start-RoomCall $request
        $nativeMcps.Writing = [bool] $Item -or $Register.IsPresent
        $nativeMcps.Registering = $Register.IsPresent
        $nativeMcps.Workspace = $workspace
        $NativeMcpRows.IsEnabled = $RefreshNativeMcps.IsEnabled = $ConnectNativeMcpPanel.IsEnabled = $false
        $NativeMcpStatus.Text = if ($nativeMcps.Writing) { Get-BridgeText 'Aplicando no harness original…' } else { Get-BridgeText 'Consultando MCPs nativos…' }
    } catch { $NativeMcpStatus.Text = Get-BridgeText 'Não foi possível consultar os MCPs nativos.' }
}

function Receive-NativeMcpSettings {
    $job = $nativeMcps.Job
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $writing = $nativeMcps.Writing
    $saved = $false
    $failure = Get-BridgeText 'O harness original não confirmou a alteração.'
    try {
        $data = ConvertFrom-Json $job.Output.GetAwaiter().GetResult()
        if ($job.Process.ExitCode -or $data.error) {
            if ($data.error) { $failure = Get-BridgeText ([string] $data.error) }
            throw 'Native MCP operation failed.'
        }
        if ($writing) {
            $saved = $data.saved -eq $true
            if ($saved -and $nativeMcps.Registering) {
                $NativeMcpName.Clear()
                $NativeMcpUrl.Clear()
                $ConnectNativeMcpPanel.IsExpanded = $false
            }
        }
        else {
            $nativeMcps.Items = @($data.items | Where-Object { $_ })
            $nativeMcps.Unavailable = @($data.unavailable)
            $NativeMcpStatus.Text = $nativeMcps.Result
            $nativeMcps.Result = ''
        }
    } catch {
        if (!$writing) {
            $nativeMcps.Items = @()
            $nativeMcps.Unavailable = @('codex','claude','gemini','qwen')
            $NativeMcpStatus.Text = Get-BridgeText 'Não foi possível consultar os MCPs nativos.'
        }
    } finally {
        $job.Process.Dispose()
        $nativeMcps.Job = $null
        $nativeMcps.Writing = $false
        $NativeMcpRows.IsEnabled = $RefreshNativeMcps.IsEnabled = $ConnectNativeMcpPanel.IsEnabled = $true
    }
    if ($writing) {
        $nativeMcps.Result = if ($saved -and $data.reused) { Get-BridgeText 'Conexão existente reutilizada no harness original: {0}' @($data.name) }
            elseif ($saved) { Get-BridgeText 'Alteração confirmada no harness original.' }
            else { $failure }
        Start-NativeMcpSettings
        return
    }
    Show-NativeMcpRows
    if ($McpSettingsSection.IsVisible -and $nativeMcps.Workspace -ne $state.Workspace) { Start-NativeMcpSettings }
}

function Show-ExtensionPage {
    $skills = [bool] $ShowSkillSettings.IsChecked
    $SkillSettingsSection.Visibility = if ($skills) { 'Visible' } else { 'Collapsed' }
    $McpSettingsSection.Visibility = if ($ShowMcpSettings.IsChecked) { 'Visible' } else { 'Collapsed' }
    $CredentialSettingsSection.Visibility = if ($ShowCredentialSettings.IsChecked) { 'Visible' } else { 'Collapsed' }
    $CronSettingsSection.Visibility = if ($ShowCronSettings.IsChecked) { 'Visible' } else { 'Collapsed' }
    if ($ShowCronSettings.IsChecked -and $Sections.SelectedItem -eq $SettingsTab) { Update-BridgeCronRows }
    if ($McpSettingsSection.IsVisible -and !$nativeMcps.Job -and (!$NativeMcpRows.Children.Count -or $nativeMcps.Workspace -ne $state.Workspace)) {
        Start-NativeMcpSettings
    }
    if ($skills -and $Sections.SelectedItem -eq $SettingsTab -and $extensionEditor.Workspace -ne $state.Workspace) {
        Start-NativeSkills
    }
}

function Show-BridgeSettings([string] $Page = 'credentials') {
    if ($Sections.SelectedItem -ne $SettingsTab) { $extensionEditor.PreviousView = $Sections.SelectedItem }
    switch ($Page) {
        'mcp' { $ShowMcpSettings.IsChecked = $true }
        'skills' { $ShowSkillSettings.IsChecked = $true }
        'cron' { $ShowCronSettings.IsChecked = $true }
        default { $ShowCredentialSettings.IsChecked = $true }
    }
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
            $savedEntry = [ordered] @{ kind = $entry.kind; name = $entry.name; enabled = [bool] $row.Children[1].IsChecked }
            if ($entry.url) { $savedEntry.url = [string] $entry.url } else { $savedEntry.path = $entry.path }
            $savedEntry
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
$ShowCredentialSettings.Add_Checked({ Show-ExtensionPage })
$ShowCronSettings.Add_Checked({ Show-ExtensionPage })
$RefreshSkills.Add_Click({ Start-NativeSkills })
$RefreshNativeMcps.Add_Click({ Start-NativeMcpSettings })
$ConnectNativeMcp.Add_Click({
    if ($NativeMcpProvider.SelectedValue -ne 'bridge') { Start-NativeMcpSettings -Register; return }
    $name = $NativeMcpName.Text.Trim()
    $url = $null
    if ($name -notmatch '^[a-zA-Z0-9_-]{1,48}$' -or
        ![Uri]::TryCreate($NativeMcpUrl.Text.Trim(), [UriKind]::Absolute, [ref] $url)) {
        $NativeMcpStatus.Text = Get-BridgeText 'Informe um nome e um endereço MCP válidos.'
        return
    }
    $local = $url.Host -in 'localhost','127.0.0.1','[::1]'
    if (($url.Scheme -ne 'https' -and !($local -and $url.Scheme -eq 'http')) -or
        $url.UserInfo -or $url.Query -or $url.Fragment) {
        $NativeMcpStatus.Text = Get-BridgeText 'Use HTTPS ou HTTP local, sem credenciais, parâmetros ou fragmento no endereço.'
        return
    }
    if (@($McpSettingsRows.Children | Where-Object { $_.Tag.name -eq $name -or
        ($_.Tag.url -and [string] $_.Tag.url -ceq $url.AbsoluteUri) }).Count) {
        $NativeMcpStatus.Text = Get-BridgeText 'Já existe um MCP compartilhado com esse nome ou endereço.'
        return
    }
    Add-ExtensionSettingsRow @{ kind = 'mcp'; name = $name; url = $url.AbsoluteUri; enabled = $true }
    Set-ExtensionEditorDirty
    $NativeMcpName.Clear()
    $NativeMcpUrl.Clear()
    $ConnectNativeMcpPanel.IsExpanded = $false
    $NativeMcpStatus.Text = Get-BridgeText 'MCP adicionado à lista. Clique em Aplicar para salvar.'
})
$ImportMcp.Add_Click({ Import-ExtensionMcp })
$SaveExtensions.Add_Click({ Save-ExtensionSettings })
$ResetExtensions.Add_Click({ Open-ExtensionSettings -Reload })
