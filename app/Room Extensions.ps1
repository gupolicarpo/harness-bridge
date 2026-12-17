function Show-RoomExtensions {
    if (!$RoomExtensions.IsEnabled) { return }
    $roomPath = $state.HistoryPath
    [xml] $extensionMarkup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="MCPs e skills da sala" Width="660" Height="460" MinWidth="490" MinHeight="350"
        WindowStartupLocation="CenterOwner" Background="#111319" Foreground="#E1E2EA">
  <DockPanel Margin="18">
    <TextBlock DockPanel.Dock="Top" Text="Claude Code · Codex · Gemini" FontWeight="SemiBold" Margin="0,0,0,5"/>
    <TextBlock DockPanel.Dock="Top" Text="Importe um arquivo MCP ou uma skill de texto. Marque os recursos que deseja usar nesta sala." TextWrapping="Wrap" Foreground="#C3C6D4" Margin="0,0,0,12"/>
    <StackPanel DockPanel.Dock="Bottom">
      <TextBlock x:Name="ExtensionStatus" Foreground="#E8B4F1" TextWrapping="Wrap"/>
      <StackPanel Orientation="Horizontal" Margin="0,10,0,0">
        <Button x:Name="ImportMcp" Content="Importar MCP" Margin="0,0,6,0"/>
        <Button x:Name="ImportSkill" Content="Importar SKILL.md"/>
      </StackPanel>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
        <Button x:Name="CancelExtensions" Content="Cancelar" IsCancel="True" Margin="0,0,6,0"/>
        <Button x:Name="SaveExtensions" Content="Aplicar" IsDefault="True"/>
      </StackPanel>
    </StackPanel>
    <ScrollViewer VerticalScrollBarVisibility="Auto">
      <StackPanel x:Name="ExtensionList"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
    Convert-BridgeMarkup $extensionMarkup
    $form = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($extensionMarkup))
    $form.Owner = $window
    $form.FontFamily = $window.FontFamily
    $list = $form.FindName('ExtensionList')
    $status = $form.FindName('ExtensionStatus')
    $checkStyle = $window.Resources['ProjectPermission']
    $buttonStyle = $window.Resources['SecondaryButton']
    foreach ($name in 'ImportMcp','ImportSkill','CancelExtensions','SaveExtensions') { $form.FindName($name).Style = $buttonStyle }
    $removeLabel = Get-BridgeText 'Remover'
    $append = {
        param($entry)
        if (@($list.Children | Where-Object { $_.Tag.kind -eq $entry.kind -and $_.Tag.name -eq $entry.name }).Count) { return }
        $row = [Windows.Controls.DockPanel]::new()
        $row.Tag = $entry
        $row.Margin = [Windows.Thickness]::new(0,0,0,7)
        $remove = [Windows.Controls.Button]::new()
        $remove.Content = $removeLabel
        $remove.Style = $buttonStyle
        [Windows.Controls.DockPanel]::SetDock($remove, 'Right')
        $remove.Add_Click({ $list.Children.Remove($row) }.GetNewClosure())
        $null = $row.Children.Add($remove)
        $check = [Windows.Controls.CheckBox]::new()
        $check.Style = $checkStyle
        $check.Content = if ($entry.kind -eq 'mcp') { "MCP · $($entry.name)" } else { "Skill · $($entry.name)" }
        $check.IsChecked = [bool] $entry.enabled
        $check.ToolTip = $entry.path
        $null = $row.Children.Add($check)
        $null = $list.Children.Add($row)
    }.GetNewClosure()
    $savedExtensions = Read-ConversationPreferences ($roomPath + '.extensions.json')
    foreach ($entry in $savedExtensions) { & $append $entry }

    $importError = Get-BridgeText 'Arquivo inválido. Use uma configuração JSON com mcpServers ou um arquivo SKILL.md.'
    $autoApproveText = Get-BridgeText 'Este arquivo pode conter ferramentas marcadas para aprovação automática. Confira a configuração antes de habilitar o MCP.'
    $form.FindName('ImportMcp').Tag = 'mcp'
    $form.FindName('ImportSkill').Tag = 'skill'
    $import = {
        param($sender, $eventArgs)
        $kind = $sender.Tag
        $picker = [Microsoft.Win32.OpenFileDialog]::new()
        $picker.Filter = if ($kind -eq 'mcp') { 'JSON (*.json)|*.json' } else { 'SKILL.md|SKILL.md' }
        if (!$picker.ShowDialog($form)) { return }
        try {
            $path = $picker.FileName
            if ($kind -eq 'skill') {
                if ([IO.Path]::GetFileName($path) -ine 'SKILL.md') { throw $importError }
                & $append @{ kind = 'skill'; name = [IO.Path]::GetFileName([IO.Path]::GetDirectoryName($path)); path = $path; enabled = $false }
            } else {
                $config = ConvertFrom-Json ([IO.File]::ReadAllText($path))
                $servers = @($config.mcpServers.PSObject.Properties | Where-Object Name -Match '^[a-zA-Z0-9_-]{1,48}$')
                if (!$servers.Count) { throw $importError }
                foreach ($server in $servers) { & $append @{ kind = 'mcp'; name = $server.Name; path = $path; enabled = $false } }
                $status.Text = if (@($servers | Where-Object { $_.Value.autoApprove.Count }).Count) { $autoApproveText } else { '' }
            }
        } catch { $status.Text = $importError }
    }.GetNewClosure()
    $form.FindName('ImportMcp').Add_Click($import)
    $form.FindName('ImportSkill').Add_Click($import)
    $form.FindName('SaveExtensions').Add_Click({ $form.DialogResult = $true }.GetNewClosure())
    if ($form.ShowDialog() -ne $true -or $state.HistoryPath -ne $roomPath -or !$RoomExtensions.IsEnabled) { return }
    $entries = @(foreach ($row in $list.Children) {
        @{ kind = $row.Tag.kind; name = $row.Tag.name; path = $row.Tag.path; enabled = [bool] $row.Children[1].IsChecked }
    })
    try {
        $lock = Open-RoomOperationLock
        try {
            Write-ConversationFile ($roomPath + '.extensions.json') (ConvertTo-Json -InputObject $entries -Depth 4 -Compress)
            $state.Notice = Get-BridgeText 'Recursos da sala atualizados.'
        } finally { $lock.Dispose() }
    } catch { $state.Notice = Get-BridgeText 'Não foi possível aplicar os recursos da sala. {0}' @($_.Exception.Message) }
    Show-Status
}
