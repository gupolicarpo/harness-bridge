function Invoke-ConcordGit([string] $Executable, [string] $Folder, [string] $Arguments, [hashtable] $Environment) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Executable
    $start.WorkingDirectory = $Folder
    $start.Arguments = "--no-pager --no-optional-locks -c core.quotepath=false $Arguments"
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    foreach ($key in $Environment.Keys) { $start.EnvironmentVariables[$key] = $Environment[$key] }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        $null = $errors.Result
        $lines = @($output.Result.TrimEnd("`r", "`n") -split '\r?\n' | Where-Object { $_ -ne '' })
        return @{ Code = $process.ExitCode; Lines = $lines }
    } finally { $process.Dispose() }
}

function Read-ConcordChanges([string] $Folder, [string] $Base) {
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (!$git) { return @{ Notice = (Get-BridgeText 'O Git precisa estar instalado para mostrar as alterações.') } }
    $inside = Invoke-ConcordGit $git.Source $Folder 'rev-parse --is-inside-work-tree'
    if ($inside.Code -ne 0 -or $inside.Lines[0] -ne 'true') {
        return @{ Notice = (Get-BridgeText 'A pasta selecionada precisa fazer parte de um repositório Git.') }
    }
    $result = Invoke-ConcordGit $git.Source $Folder 'status --short --untracked-files=all -- .'
    if ($result.Code -ne 0) { return @{ Notice = (Get-BridgeText 'O Git não conseguiu ler o estado desta pasta.') } }
    $status = $result.Lines
    $head = Invoke-ConcordGit $git.Source $Folder 'rev-parse --verify --quiet HEAD'
    $baseline = if ($Base -match '^[a-f0-9]{40,64}$') { $Base } elseif ($head.Code -eq 0) { 'HEAD' } else { '--cached' }
    if ($baseline -eq $Base) {
        $committed = Invoke-ConcordGit $git.Source $Folder "diff --name-status --no-ext-diff $Base HEAD -- ."
        $status = @($status + $committed.Lines | Where-Object { $_ })
    }
    $result = Invoke-ConcordGit $git.Source $Folder "diff --no-color --no-ext-diff --no-textconv --no-relative $baseline -- ."
    if ($result.Code -ne 0) { return @{ Notice = (Get-BridgeText 'O Git não conseguiu ler as diferenças nesta pasta.') } }
    $patch = $result.Lines
    $notice = if (!$status.Count) { (Get-BridgeText 'Nenhuma alteração no Git nesta pasta.') }
        elseif (!$patch.Count) { (Get-BridgeText 'Os arquivos listados ainda não têm diferenças registradas pelo Git.') }
        elseif ($status -match '^\?\? ') { (Get-BridgeText 'Arquivos com ?? são novos e aparecem na lista.') }
        elseif ($head.Code -ne 0) { (Get-BridgeText 'Alterações preparadas para o primeiro commit.') }
        else { (Get-BridgeText 'Alterações locais em relação ao último commit.') }
    $add = @($patch -cmatch '^\+(?!\+\+ )').Count
    $remove = @($patch -cmatch '^-(?!-- )').Count
    return @{ Status = $status; Patch = $patch; Notice = $notice; Add = $add; Remove = $remove }
}

function ConvertTo-ConcordPatchFile($Section) {
    $name = $Section[0] -replace '^diff --git .* b/', ''
    $target = $Section | Where-Object { $_ -clike '+++ *' } | Select-Object -First 1
    if ($target -and $target -ne '+++ /dev/null') { $name = $target.Substring(4) -replace '^b/', '' }
    $columns = [Collections.Generic.List[object]]::new()
    $before = [Collections.Generic.List[string]]::new()
    $after = [Collections.Generic.List[string]]::new()
    $oldNumber = $newNumber = 0
    foreach ($line in @($Section | Select-Object -Skip 1) + @('')) {
        if ($line -match '^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@') {
            $heading = @([int]$Matches[1], [int]$Matches[2])
        } else { $heading = $null }
        if ($oldNumber -or $newNumber) {
            if ($line.StartsWith('-')) { $before.Add(("$oldNumber  " + $line)); $oldNumber++; continue }
            if ($line.StartsWith('+')) { $after.Add(("$newNumber  " + $line)); $newNumber++; continue }
            if ($line.StartsWith('\')) { continue }
            for ($n = 0; $n -lt [Math]::Max($before.Count, $after.Count); $n++) {
                $columns.Add([pscustomobject] @{
                    Before = if ($n -lt $before.Count) { $before[$n] }; Removed = $n -lt $before.Count
                    After = if ($n -lt $after.Count) { $after[$n] }; Added = $n -lt $after.Count
                })
            }
            $before.Clear()
            $after.Clear()
            if ($line.StartsWith(' ')) {
                $columns.Add([pscustomobject] @{ Before = "$oldNumber  $line"; After = "$newNumber  $line" })
                $oldNumber++
                $newNumber++
            }
        }
        if ($heading) { $oldNumber, $newNumber = $heading }
    }
    return [pscustomobject] @{ Name = $name; Lines = $Section; Columns = $columns }
}

function New-ConcordChangesWindow([string] $Folder, [string] $Base, $TurnChanges) {
    [xml] $changesMarkup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ver alterações · Harness Bridge" Width="1140" Height="710" MinWidth="690" MinHeight="410"
        WindowStartupLocation="CenterOwner" Background="#111319" Foreground="#E1E2EA" FontSize="13">
  <Window.Resources>
    <Style x:Key="ReviewButton" TargetType="Button">
      <Setter Property="Background" Value="#282A30"/><Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="BorderBrush" Value="#424752"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="10,6"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="Surface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
          <ContentPresenter/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Surface" Property="Background" Value="#33353B"/></Trigger>
          <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Surface" Property="BorderBrush" Value="#AEC6FF"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#282A30"/><Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="Padding" Value="10,5"/><Setter Property="FontWeight" Value="Medium"/>
    </Style>
    <Style TargetType="RadioButton"><Setter Property="Foreground" Value="#C3C6D4"/><Setter Property="Margin" Value="0,0,11,0"/></Style>
  </Window.Resources>
  <Grid>
    <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="235"/></Grid.ColumnDefinitions>
    <DockPanel>
      <Border DockPanel.Dock="Top" BorderBrush="#424752" BorderThickness="0,0,0,1" Padding="20,12">
        <DockPanel>
          <Button DockPanel.Dock="Left" Content="‹  Voltar à sala" IsCancel="True" Style="{StaticResource ReviewButton}" Margin="0,0,12,0"/>
          <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock x:Name="AddedLines" Foreground="#4ADE80" Margin="0,0,9,0" FontFamily="{DynamicResource ReviewMono}"/>
            <TextBlock x:Name="RemovedLines" Foreground="#F87171" FontFamily="{DynamicResource ReviewMono}"/>
          </StackPanel>
          <TextBlock x:Name="FilesHeading" FontWeight="SemiBold" FontSize="16" VerticalAlignment="Center"/>
        </DockPanel>
      </Border>
      <Border DockPanel.Dock="Top" Background="#191B22" BorderBrush="#424752" BorderThickness="0,0,0,1" Padding="20,12">
        <StackPanel>
          <ListBox x:Name="PatchFiles" DisplayMemberPath="Name" Background="Transparent" BorderThickness="0" Foreground="#AEC6FF"
                   FontFamily="{DynamicResource ReviewMono}" FontSize="12" Margin="0,0,0,10" MaxHeight="86">
            <ListBox.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ListBox.ItemsPanel>
            <ListBox.ItemContainerStyle><Style TargetType="ListBoxItem">
              <Setter Property="Padding" Value="9,5"/><Setter Property="Margin" Value="0,0,6,4"/>
              <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem">
                <Border x:Name="FileTab" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
                  <ContentPresenter/>
                </Border>
                <ControlTemplate.Triggers>
                  <Trigger Property="IsSelected" Value="True"><Setter TargetName="FileTab" Property="Background" Value="#35466B"/></Trigger>
                  <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="FileTab" Property="BorderBrush" Value="#AEC6FF"/></Trigger>
                </ControlTemplate.Triggers>
              </ControlTemplate></Setter.Value></Setter>
            </Style></ListBox.ItemContainerStyle>
          </ListBox>
          <StackPanel Orientation="Horizontal">
            <RadioButton x:Name="SideBySide" Content="Lado a lado" IsChecked="True"/>
            <RadioButton x:Name="Unified" Content="Unificado"/>
          </StackPanel>
        </StackPanel>
      </Border>
      <Border Margin="20" Background="#191B22" BorderBrush="#424752" BorderThickness="1" CornerRadius="12">
        <DockPanel>
          <TextBlock x:Name="SelectedFile" DockPanel.Dock="Top" Background="#282A30" Foreground="#E1E2EA"
                     FontFamily="{DynamicResource ReviewMono}" FontSize="12" Margin="4,4,4,0" Padding="8,7" TextTrimming="CharacterEllipsis"/>
          <Grid Margin="4">
            <DataGrid x:Name="SplitDiff" IsReadOnly="True" AutoGenerateColumns="False" CanUserAddRows="False" HeadersVisibility="Column"
                      GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#424752" Background="Transparent" Foreground="#C3C6D4"
                      RowBackground="#191B22" AlternatingRowBackground="#1D1F26" BorderThickness="0" FontFamily="{DynamicResource ReviewMono}" FontSize="12">
              <DataGrid.Columns>
                <DataGridTemplateColumn Header="Antes" Width="*"><DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <Border x:Name="Cell" Padding="8,3"><TextBlock x:Name="Line" Text="{Binding Before}" TextWrapping="Wrap"/></Border>
                  <DataTemplate.Triggers><DataTrigger Binding="{Binding Removed}" Value="True">
                    <Setter TargetName="Cell" Property="Background" Value="#460E18"/><Setter TargetName="Line" Property="Foreground" Value="#FFB4AB"/>
                  </DataTrigger></DataTemplate.Triggers>
                </DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
                <DataGridTemplateColumn Header="Depois" Width="*"><DataGridTemplateColumn.CellTemplate><DataTemplate>
                  <Border x:Name="Cell" Padding="8,3"><TextBlock x:Name="Line" Text="{Binding After}" TextWrapping="Wrap"/></Border>
                  <DataTemplate.Triggers><DataTrigger Binding="{Binding Added}" Value="True">
                    <Setter TargetName="Cell" Property="Background" Value="#152E25"/><Setter TargetName="Line" Property="Foreground" Value="#4ADE80"/>
                  </DataTrigger></DataTemplate.Triggers>
                </DataTemplate></DataGridTemplateColumn.CellTemplate></DataGridTemplateColumn>
              </DataGrid.Columns>
            </DataGrid>
            <RichTextBox x:Name="ChangesDiff" Visibility="Collapsed" Background="Transparent" Foreground="#E1E2EA"
                         BorderThickness="0" IsReadOnly="True" FontFamily="{DynamicResource ReviewMono}" FontSize="12"
                         VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto"/>
          </Grid>
        </DockPanel>
      </Border>
    </DockPanel>
    <Border Grid.Column="1" BorderBrush="#424752" BorderThickness="1,0,0,0" Background="#191B22" Padding="13,16">
      <DockPanel>
        <TextBlock DockPanel.Dock="Top" Text="Resumo da revisão" FontSize="15" FontWeight="SemiBold" Margin="2,0,0,13"/>
        <Border DockPanel.Dock="Top" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="8" Padding="9" Margin="0,0,0,13">
          <StackPanel>
            <TextBlock x:Name="ChangesPath" TextTrimming="CharacterEllipsis" Foreground="#AEC6FF" FontSize="12" Margin="0,0,0,7"/>
            <TextBlock x:Name="ChangesNotice" TextWrapping="Wrap" Foreground="#C3C6D4"/>
          </StackPanel>
        </Border>
        <TextBox x:Name="FilesStatus" Background="Transparent" Foreground="#C3C6D4" BorderThickness="0" IsReadOnly="True"
                 FontFamily="{DynamicResource ReviewMono}" FontSize="12" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"/>
      </DockPanel>
    </Border>
  </Grid>
</Window>
'@
    Convert-BridgeMarkup $changesMarkup
    $form = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($changesMarkup))
    $form.FontFamily = $window.FontFamily
    $form.Resources['ReviewMono'] = $window.Resources['MonoFont']
    $changes = if ($TurnChanges) { $TurnChanges } else { Read-ConcordChanges $Folder $Base }
    if ($TurnChanges) { $form.Title = Get-BridgeText 'Alterações desta resposta' }
    $form.FindName('ChangesPath').Text = $Folder
    $form.FindName('ChangesPath').ToolTip = $Folder
    $form.FindName('FilesHeading').Text = (Get-BridgeText 'Alterações do projeto · {0} arquivo(s)' @(($changes.Status.Count)))
    $form.FindName('FilesStatus').Text = ($changes.Status | Select-Object -First 500) -join "`n"
    if ($changes.Patch.Count) {
        $form.FindName('AddedLines').Text = "+$($changes.Add)"
        $form.FindName('RemovedLines').Text = "−$($changes.Remove)"
    }
    $notice = if ($TurnChanges) { Get-BridgeText 'Alterações desta resposta' } else { $changes.Notice }
    if ($changes.Truncated -or $changes.Patch.Count -gt 1500 -or $changes.Status.Count -gt 500) { $notice += (Get-BridgeText ' A visualização mostra apenas o início da lista ou do diff.') }
    $form.FindName('ChangesNotice').Text = $notice
    $sections = [Collections.Generic.List[object]]::new()
    $part = [Collections.Generic.List[string]]::new()
    foreach ($line in $changes.Patch | Select-Object -First 1500) {
        if ($line.StartsWith('diff --git ') -and $part.Count) {
            $sections.Add((ConvertTo-ConcordPatchFile $part.ToArray()))
            $part.Clear()
        }
        $part.Add($line)
    }
    if ($part.Count) { $sections.Add((ConvertTo-ConcordPatchFile $part.ToArray())) }
    $fileList = $form.FindName('PatchFiles')
    $split = $form.FindName('SplitDiff')
    $split.Add_SizeChanged({
        $width = [Math]::Max(150, ($this.ActualWidth - 16) / 2)
        foreach ($column in $this.Columns) { $column.Width = [Windows.Controls.DataGridLength]::new($width) }
    })
    $unified = $form.FindName('ChangesDiff')
    $fileTitle = $form.FindName('SelectedFile')
    $radio = $form.FindName('SideBySide')
    $fileList.ItemsSource = $sections
    $brush = [Windows.Media.BrushConverter]::new()
    $added = $brush.ConvertFromString('#4ADE80')
    $removed = $brush.ConvertFromString('#F87171')
    $info = $brush.ConvertFromString('#AEC6FF')
    $muted = $brush.ConvertFromString('#C3C6D4')
    $render = {
        $file = $fileList.SelectedItem
        $split.ItemsSource = $file.Columns
        $fileTitle.Text = if ($file) { $file.Name } else { (Get-BridgeText 'Diferenças no Git') }
        $showSplit = $file -and $radio.IsChecked -and $file.Columns.Count
        $split.Visibility = if ($showSplit) { 'Visible' } else { 'Collapsed' }
        $unified.Visibility = if ($showSplit) { 'Collapsed' } else { 'Visible' }
        if ($showSplit) { return }
        $doc = $unified.Document
        $doc.Blocks.Clear()
        $doc.PagePadding = [Windows.Thickness]::new(10)
        $paragraph = [Windows.Documents.Paragraph]::new()
        $paragraph.Margin = [Windows.Thickness]::new(0)
        $lines = if ($file) { $file.Lines } else { $notice }
        foreach ($line in $lines) {
            $run = [Windows.Documents.Run]::new([string] $line)
            $run.Foreground = switch -Regex ($line) {
                '^(diff --git|@@|--- |\+\+\+ )' { $info; break }
                '^\+' { $added; break }
                '^-' { $removed; break }
                default { $muted }
            }
            $paragraph.Inlines.Add($run)
            $paragraph.Inlines.Add([Windows.Documents.LineBreak]::new())
        }
        $doc.Blocks.Add($paragraph)
    }.GetNewClosure()
    $fileList.Add_SelectionChanged($render)
    $radio.Add_Checked($render)
    $form.FindName('Unified').Add_Checked($render)
    if ($sections.Count) { $fileList.SelectedIndex = 0 } else { & $render }
    return $form
}

function Show-ConcordChanges([string] $Folder, [string] $Base, $TurnChanges) {
    try {
        $form = New-ConcordChangesWindow $Folder $Base $TurnChanges
        $form.Owner = $window
        $null = $form.ShowDialog()
    } catch { Show-ConcordText (Get-BridgeText 'Ver alterações') $_.Exception.Message }
}

function Update-ConcordReviewCard {
    try { $changes = Read-ConcordChanges $state.Workspace }
    catch { $changes = $null }
    if (!$changes.Status.Count) {
        $ProjectReviewCard.Visibility = 'Collapsed'
        return
    }
    $ReviewCardTitle.Text = (Get-BridgeText 'Alterações do projeto · {0} arquivo(s)' @(($changes.Status.Count)))
    $ReviewCardFiles.ItemsSource = @($changes.Status | Select-Object -First 4)
    $ProjectReviewCard.Visibility = 'Visible'
    $Timeline.UpdateLayout()
    $Timeline.ScrollToEnd()
}
