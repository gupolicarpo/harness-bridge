$dashboardRunner = Join-Path $PSScriptRoot 'Concord Workspace.mjs'
$dashboardState = @{ Root = $workspaceRoot; Job = $null; Data = $null; Notice = '' }
$dashboardOperator = 'local-ui:operator'

[xml] $dashboardMarkup = @'
<Grid xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
      xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
      Background="#111319" TextElement.Foreground="#E1E2EA" Margin="20,10,20,8">
  <Grid.Resources>
    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="#282A30"/><Setter Property="Foreground" Value="#ECF2FC"/>
      <Setter Property="Padding" Value="11,6"/><Setter Property="Margin" Value="0,0,7,0"/>
      <Setter Property="FontSize" Value="12"/><Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="BorderBrush" Value="#424752"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="Button">
          <Border x:Name="ActionSurface" Background="{TemplateBinding Background}" CornerRadius="8"
                  BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}"
                  Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ActionSurface" Property="Opacity" Value=".85"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="ActionSurface" Property="Opacity" Value=".38"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="ActionSurface" Property="BorderBrush" Value="#AEC6FF"/><Setter TargetName="ActionSurface" Property="BorderThickness" Value="1"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="PrimaryAction" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="#AEC6FF"/><Setter Property="Foreground" Value="#002E6B"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="ProjectCard" TargetType="Border">
      <Setter Property="Background" Value="#191B22"/><Setter Property="BorderBrush" Value="#424752"/>
      <Setter Property="BorderThickness" Value="1"/><Setter Property="CornerRadius" Value="12"/>
      <Setter Property="Padding" Value="12"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#282A30"/>
      <Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="Padding" Value="6,5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="IsReadOnly" Value="True"/><Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="SelectionMode" Value="Single"/><Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="CanUserAddRows" Value="False"/><Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#424752"/>
      <Setter Property="Background" Value="#191B22"/><Setter Property="Foreground" Value="#EDF2FD"/>
      <Setter Property="RowBackground" Value="#1D1F26"/><Setter Property="AlternatingRowBackground" Value="#191B22"/>
      <Setter Property="BorderBrush" Value="#424752"/><Setter Property="RowHeight" Value="42"/><Setter Property="FontSize" Value="12"/>
    </Style>
    <Style x:Key="Editor" TargetType="TextBox">
      <Setter Property="TextWrapping" Value="Wrap"/><Setter Property="AcceptsReturn" Value="True"/>
      <Setter Property="Padding" Value="8"/><Setter Property="Background" Value="#1D1F26"/>
      <Setter Property="Foreground" Value="#E1E2EA"/><Setter Property="CaretBrush" Value="#E1E2EA"/>
      <Setter Property="BorderBrush" Value="#424752"/><Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
    </Style>
  </Grid.Resources>
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <DockPanel Margin="0,0,0,10">
    <WrapPanel DockPanel.Dock="Right" Orientation="Horizontal" MaxWidth="530">
      <Button x:Name="PickFolder" Style="{StaticResource Action}" Content="Trocar pasta…"/>
      <Button x:Name="Prepare" Style="{StaticResource Action}" Content="Preparar pasta"/>
      <Button x:Name="Sync" Style="{StaticResource Action}" Content="Atualizar"/>
      <Button x:Name="ProjectChanges" Style="{StaticResource Action}" Content="Ver alterações"/>
    </WrapPanel>
    <StackPanel Margin="0,0,15,0">
      <TextBlock Text="Recursos do projeto" FontSize="20" FontFamily="{DynamicResource HeadingFont}"/>
      <TextBlock x:Name="ProjectPath" Foreground="#C3C6D4" TextTrimming="CharacterEllipsis" FontSize="12" FontFamily="{DynamicResource MonoFont}"/>
    </StackPanel>
  </DockPanel>
  <TabControl Grid.Row="1" Background="#111319" BorderThickness="0" Padding="0,10,0,0">
    <TabItem Header="Mensagens diretas">
      <Border Style="{StaticResource ProjectCard}">
      <Grid>
        <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <ListBox x:Name="Inbox" Background="Transparent" BorderThickness="0" Foreground="#E1E2EA"
                 ScrollViewer.HorizontalScrollBarVisibility="Disabled" VirtualizingPanel.IsVirtualizing="True">
          <ListBox.ItemContainerStyle>
            <Style TargetType="ListBoxItem"><Setter Property="HorizontalContentAlignment" Value="Stretch"/></Style>
          </ListBox.ItemContainerStyle>
          <ListBox.ItemTemplate>
            <DataTemplate>
              <Border Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="10" Padding="12,9" Margin="0,0,0,6">
                <StackPanel>
                  <DockPanel>
                    <TextBlock DockPanel.Dock="Right" Text="{Binding Receipt}" Foreground="#AFBCD3" FontSize="12" Margin="10,0,0,0"/>
                    <TextBlock Text="{Binding Route}" Foreground="#AEC8FF" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                  </DockPanel>
                  <TextBlock Text="{Binding Body}" TextWrapping="Wrap" Foreground="#E1E2EA" Margin="0,4,0,0"/>
                </StackPanel>
              </Border>
            </DataTemplate>
          </ListBox.ItemTemplate>
        </ListBox>
        <StackPanel Grid.Row="1" Margin="0,10,0,0">
          <DockPanel>
            <Button DockPanel.Dock="Right" x:Name="FindConcord" Style="{StaticResource Action}" Content="Buscar"/>
            <Button DockPanel.Dock="Right" x:Name="ThreadConcord" Style="{StaticResource Action}" Content="Ver conversa"/>
            <TextBlock Text="Para" Foreground="#C3C6D4" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <ComboBox x:Name="Destination" DisplayMemberPath="Label" SelectedValuePath="Id" MinWidth="190" HorizontalAlignment="Left"/>
          </DockPanel>
          <Grid Margin="0,7,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBox x:Name="MessageText" Style="{StaticResource Editor}" MinHeight="52" MaxHeight="100" MaxLength="16384"
                     AutomationProperties.Name="Mensagem do Concord" Margin="0,0,8,0"/>
            <Button x:Name="ReplyConcord" Grid.Column="1" Style="{StaticResource Action}" VerticalAlignment="Bottom" Content="Responder à seleção"/>
            <Button x:Name="SendConcord" Grid.Column="2" Style="{StaticResource PrimaryAction}" VerticalAlignment="Bottom" Content="Enviar"/>
          </Grid>
        </StackPanel>
      </Grid>
      </Border>
    </TabItem>
    <TabItem Header="Tarefas e repasses">
      <Grid>
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
        <DockPanel Margin="0,0,0,10">
          <WrapPanel DockPanel.Dock="Right" HorizontalAlignment="Right">
          <ComboBox x:Name="TaskAction" Margin="0,0,7,0" MinWidth="155" SelectedIndex="0"
                    AutomationProperties.Name="Ação na tarefa">
            <ComboBoxItem Content="Registrar nota" Tag="note"/>
            <ComboBoxItem Content="Atribuir" Tag="assign"/>
            <ComboBoxItem Content="Aceitar" Tag="accept"/>
            <ComboBoxItem Content="Recusar" Tag="decline"/>
            <ComboBoxItem Content="Liberar" Tag="release"/>
            <ComboBoxItem Content="Reatribuir" Tag="reassign"/>
            <ComboBoxItem Content="Oferecer repasse" Tag="offer"/>
            <ComboBoxItem Content="Reabrir" Tag="reopen"/>
            <ComboBoxItem Content="Registrar resultado" Tag="finish"/>
            <ComboBoxItem Content="Ver último repasse" Tag="handoff"/>
            <ComboBoxItem Content="Ver pacote de revisão" Tag="review-packet"/>
          </ComboBox>
          <Button x:Name="ApplyTask" Style="{StaticResource Action}" Content="Aplicar"/>
          </WrapPanel>
          <WrapPanel>
          <Button x:Name="NewTask" Style="{StaticResource PrimaryAction}" Content="Nova tarefa"/>
          <Button x:Name="OpenTask" Style="{StaticResource Action}" Content="Detalhes"/>
          </WrapPanel>
        </DockPanel>
        <Border Grid.Row="1" Style="{StaticResource ProjectCard}" Padding="4" Background="#1D1F26" MaxHeight="270">
        <DataGrid x:Name="Tasks" MinHeight="90" BorderThickness="0">
          <DataGrid.Columns>
            <DataGridTextColumn Header="Tarefa" Binding="{Binding task_id}" Width="110"/>
            <DataGridTextColumn Header="Título" Binding="{Binding title}" Width="*" MinWidth="135"/>
            <DataGridTemplateColumn Header="Estado" Width="120" SortMemberPath="status">
              <DataGridTemplateColumn.CellTemplate><DataTemplate>
                <Border x:Name="StatePill" Background="#33353B" CornerRadius="9" Padding="8,3" HorizontalAlignment="Left" VerticalAlignment="Center">
                  <TextBlock x:Name="StateLabel" Text="{Binding status}" Foreground="#E1E2EA" TextTrimming="CharacterEllipsis" MaxWidth="98"/>
                </Border>
                <DataTemplate.Triggers>
                  <DataTrigger Binding="{Binding status}" Value="proposed"><Setter TargetName="StateLabel" Property="Text" Value="Aberta"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="assigned"><Setter TargetName="StateLabel" Property="Text" Value="Atribuída"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="active"><Setter TargetName="StateLabel" Property="Text" Value="Em andamento"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="blocked"><Setter TargetName="StateLabel" Property="Text" Value="Bloqueada"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="handoff_offered"><Setter TargetName="StateLabel" Property="Text" Value="Repasse oferecido"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="handed_off"><Setter TargetName="StateLabel" Property="Text" Value="Repassada"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="closed"><Setter TargetName="StateLabel" Property="Text" Value="Encerrada"/></DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="review_ready">
                    <Setter TargetName="StateLabel" Property="Text" Value="Em revisão"/><Setter TargetName="StatePill" Property="Background" Value="#35466B"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding status}" Value="complete">
                    <Setter TargetName="StateLabel" Property="Text" Value="Concluída"/><Setter TargetName="StateLabel" Property="Foreground" Value="#4ADE80"/>
                  </DataTrigger>
                </DataTemplate.Triggers>
              </DataTemplate></DataGridTemplateColumn.CellTemplate>
            </DataGridTemplateColumn>
            <DataGridTextColumn Header="Responsável" Binding="{Binding agent_id}" Width="150"/>
            <DataGridTextColumn Header="Atribuída a" Binding="{Binding assigned_agent_id}" Width="135"/>
          </DataGrid.Columns>
        </DataGrid>
        </Border>
        <Border Grid.Row="2" Style="{StaticResource ProjectCard}" Padding="6" Margin="0,12,0,0" MaxHeight="220" VerticalAlignment="Top">
        <TextBox x:Name="TaskDetail" Style="{StaticResource Editor}" IsReadOnly="True" BorderThickness="0" MinHeight="74"
                 Text="Selecione uma tarefa para ver arquivos reservados, notas, repasses e evidências."/>
        </Border>
      </Grid>
    </TabItem>
    <TabItem Header="Agentes e arquivos">
      <Border Style="{StaticResource ProjectCard}">
      <Grid>
        <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="2*"/></Grid.RowDefinitions>
        <DataGrid x:Name="Agents">
          <DataGrid.Columns>
            <DataGridTextColumn Header="Agente" Binding="{Binding Id}" Width="*" MinWidth="240"/>
            <DataGridTextColumn Header="Tipo" Binding="{Binding Kind}" Width="160"/>
            <DataGridTextColumn Header="Mensagens" Binding="{Binding Reachability}" Width="150"/>
          </DataGrid.Columns>
        </DataGrid>
        <WrapPanel Grid.Row="1" Margin="0,9,0,9">
          <Button x:Name="ProjectStatus" Style="{StaticResource Action}" Content="Resumo do projeto"/>
          <Button x:Name="CheckClaims" Style="{StaticResource Action}" Content="Checar arquivos"/>
          <Button x:Name="Adapters" Style="{StaticResource Action}" Content="Integrações"/>
          <Button x:Name="Doctor" Style="{StaticResource Action}" Content="Diagnóstico"/>
          <Button x:Name="Export" Style="{StaticResource Action}" Content="Gerar arquivos de relatório"/>
        </WrapPanel>
        <TextBox Grid.Row="2" x:Name="Diagnostics" Style="{StaticResource Editor}" IsReadOnly="True"
                 Text="O resumo do projeto inclui reservas, sobreposições e tarefas prontas para revisão."/>
      </Grid>
      </Border>
    </TabItem>
  </TabControl>
  <TextBlock x:Name="ProjectNotice" Grid.Row="2" Foreground="#C3C6D4" TextWrapping="Wrap" Margin="0,8,0,0" FontSize="12"/>
</Grid>
'@

Convert-BridgeMarkup $dashboardMarkup
$dashboardView = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($dashboardMarkup))
$WorkspaceTab.Content = $dashboardView
$dashboardView.FindName('ProjectChanges').Add_Click({ Show-ConcordChanges $dashboardState.Root })
foreach ($name in 'PickFolder','Prepare','Sync','ProjectPath','Inbox','Destination','MessageText','ReplyConcord',
    'SendConcord','FindConcord','ThreadConcord','NewTask','OpenTask','TaskAction','ApplyTask','Tasks','TaskDetail','Agents','ProjectStatus',
    'CheckClaims','Adapters','Doctor','Export','Diagnostics','ProjectNotice') {
    Set-Variable -Name "Dash$name" -Value $dashboardView.FindName($name)
}

function Update-DashboardControls {
    $idle = !$dashboardState.Job
    $ready = $null -ne $dashboardState.Data
    $DashProjectNotice.Text = $dashboardState.Notice
    $DashProjectPath.Text = $dashboardState.Root
    $DashProjectPath.ToolTip = $dashboardState.Root
    $DashSync.IsEnabled = $DashPrepare.IsEnabled = $idle
    $DashPickFolder.IsEnabled = $ChooseRoomFolder.IsEnabled = $NewProject.IsEnabled =
        $idle -and !$state.Round -and !$state.AttachmentJob -and !$state.Reload -and !$state.CompactJob
    $DashNewTask.IsEnabled = $idle -and $ready
    $DashOpenTask.IsEnabled = $DashApplyTask.IsEnabled = $idle -and ($null -ne $DashTasks.SelectedItem)
    foreach ($button in $DashProjectStatus, $DashCheckClaims, $DashAdapters, $DashDoctor, $DashExport) {
        $button.IsEnabled = $idle -and $ready
    }
    $writing = [bool] $DashMessageText.Text.Trim()
    $DashSendConcord.IsEnabled = $idle -and $writing -and [bool] $DashDestination.SelectedItem.Ready
    $DashReplyConcord.IsEnabled = $idle -and $writing -and ($DashInbox.SelectedItem.Recipient -eq $dashboardOperator)
    $DashFindConcord.IsEnabled = $idle -and $ready
    $DashThreadConcord.IsEnabled = $idle -and ($null -ne $DashInbox.SelectedItem)
}

function Start-WorkspaceAction($Action, $Payload, $DestinationView, [switch] $Quiet) {
    if ($dashboardState.Job) { return }
    $json = @{ workspace = $dashboardState.Root; action = $Action; payload = $Payload } | ConvertTo-Json -Depth 12 -Compress
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $node
    $start.Arguments = '"' + $dashboardRunner + '"'
    $start.WorkingDirectory = $dashboardState.Root
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($start)
    $dashboardState.Job = @{
        Process = $process; Output = $process.StandardOutput.ReadToEndAsync()
        Action = $Action; Destination = $DestinationView; Text = $DashMessageText.Text; Quiet = $Quiet
    }
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($json)
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
    } finally { $process.StandardInput.Close() }
    if (!$Quiet) { $dashboardState.Notice = (Get-BridgeText 'Consultando o Concord local…') }
    Update-DashboardControls
}

function Fill-Workspace($Data) {
    $dashboardState.Data = $Data
    $statusNames = @{queued=(Get-BridgeText 'Na fila');sent=(Get-BridgeText 'Enviada');delivered=(Get-BridgeText 'Entregue');read=(Get-BridgeText 'Lida');replied=(Get-BridgeText 'Respondida');failed=(Get-BridgeText 'Falhou');expired=(Get-BridgeText 'Expirada')}
    $agents = foreach ($source in $Data.agents) {
        $reach = if ($source.promptable) { (Get-BridgeText 'Disponível') } else { (Get-BridgeText 'Indisponível') }
        [pscustomobject] @{ Id = $source.id; Kind = $source.kind; Ready = [bool] $source.promptable; Reachability = $reach; Label = "$($source.id) · $reach" }
    }
    $messages = foreach ($source in @($Data.messages | Sort-Object createdAt -Descending)) {
        $status = $statusNames[$source.status]
        if (!$status) { $status = $source.status }
        $sender = if ($source.senderAgentId -eq $dashboardOperator) { (Get-BridgeText 'Você') } else { $source.senderAgentId }
        $recipient = if ($source.recipientAgentId -eq $dashboardOperator) { (Get-BridgeText 'Você') } else { $source.recipientAgentId }
        $date = ([DateTimeOffset] $source.createdAt).LocalDateTime.ToString('dd/MM HH:mm')
        [pscustomobject] @{
            Id = $source.messageId; Recipient = $source.recipientAgentId
            Route = "$sender → $recipient"; Body = $source.content; Receipt = "$date  ·  $status"
        }
    }
    $messageId = $DashInbox.SelectedItem.Id
    $agentId = $DashDestination.SelectedValue
    $taskId = $DashTasks.SelectedItem.task_id
    $DashAgents.ItemsSource = [object[]] @($agents | Where-Object { $_ })
    $DashDestination.ItemsSource = $DashAgents.ItemsSource
    $DashDestination.SelectedValue = $agentId
    if ($DashDestination.SelectedIndex -lt 0) {
        $DashDestination.SelectedItem = $DashAgents.ItemsSource | Where-Object Ready | Select-Object -First 1
        if ($DashDestination.SelectedIndex -lt 0 -and $DashDestination.Items.Count) { $DashDestination.SelectedIndex = 0 }
    }
    $DashInbox.ItemsSource = [object[]] @($messages | Where-Object { $_ })
    $DashInbox.SelectedItem = $DashInbox.ItemsSource | Where-Object Id -eq $messageId | Select-Object -First 1
    $DashTasks.ItemsSource = [object[]] @($Data.tasks | Where-Object { $_ })
    $DashTasks.SelectedItem = $DashTasks.ItemsSource | Where-Object task_id -eq $taskId | Select-Object -First 1
}

function Format-ConcordTask($Value) {
    $task = $Value.task
    if (!$task) { return (ConvertTo-Json -InputObject $Value -Depth 10) }
    $title = if ($task.title) { $task.title } else { $task.task_id }
    $out = @($title, (Get-BridgeText 'Estado: {0}  ·  Versão: {1}' @(($task.status), ($task.version))))
    $files = @($task.expected_files | Where-Object { $_ })
    if (!$files.Count) { $files = @($task.expectedFiles | Where-Object { $_ }) }
    if ($files.Count) { $out += @('', (Get-BridgeText 'Arquivos reservados')) + $files }
    foreach ($section in @('updates','latest_handoff','pending_handoff','latest_review','ownership_history','overlaps','messages')) {
        $items = $Value.$section
        if ($items) {
            $sectionNames = @{ updates=(Get-BridgeText 'Notas e decisões');latest_handoff=(Get-BridgeText 'Último repasse');pending_handoff=(Get-BridgeText 'Repasse pendente')
                latest_review=(Get-BridgeText 'Evidências para revisão');ownership_history=(Get-BridgeText 'Histórico de responsáveis')
                overlaps=(Get-BridgeText 'Sobreposições');messages=(Get-BridgeText 'Mensagens da tarefa') }
            $out += @('', $sectionNames[$section])
            foreach ($item in $items) {
                if ($item.content) { $out += "$($item.kind): $($item.content)" }
                elseif ($item.what_changed) { $out += $item.what_changed }
                else { $out += ConvertTo-Json -InputObject $item -Depth 8 }
            }
        }
    }
    return ($out -join [Environment]::NewLine)
}

function Complete-WorkspaceAction {
    $job = $dashboardState.Job
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $dashboardState.Job = $null
    $refresh = $false
    try {
        $result = ConvertFrom-Json -InputObject $job.Output.Result
        if ($result.error) { throw $result.error }
        if ($job.Process.ExitCode -ne 0) { throw (Get-BridgeText 'O Concord não concluiu a operação.') }
        switch ($job.Destination) {
            Snapshot {
                Fill-Workspace $result
                if (!$job.Quiet -or !$dashboardState.Notice -or $dashboardState.Notice -like '*ainda não tem*') {
                    $dashboardState.Notice = (Get-BridgeText '{0} agentes · {1} tarefas · {2} mensagens' @((@($result.agents).Count), (@($result.tasks).Count), (@($result.messages).Count)))
                }
            }
            Message {
                if ($DashMessageText.Text -ceq $job.Text) { $DashMessageText.Clear() }
                $dashboardState.Notice = if ($result.data.delivery -eq 'queued') { (Get-BridgeText 'Mensagem na fila.') } else { (Get-BridgeText 'Mensagem enviada.') }
                $refresh = $true
            }
            Task {
                $DashTaskDetail.Text = Format-ConcordTask $result.data
                $dashboardState.Notice = (Get-BridgeText 'Detalhes da tarefa atualizados.')
            }
            Mutation {
                $DashTaskDetail.Text = Format-ConcordTask $result.data
                $dashboardState.Notice = (Get-BridgeText 'Alteração registrada no Concord.')
                $refresh = $true
            }
            Report {
                $DashDiagnostics.Text = $result.text
                $dashboardState.Notice = (Get-BridgeText 'Relatório do projeto atualizado.')
            }
            TaskReport {
                $DashTaskDetail.Text = $result.text
                $dashboardState.Notice = (Get-BridgeText 'Relatório da tarefa atualizado.')
            }
            MessageDetails {
                $formatted = Format-ConcordMessageDetails $result.data
                Show-ConcordText (Get-BridgeText 'Mensagens do projeto') $formatted
                $dashboardState.Notice = (Get-BridgeText 'Consulta concluída.')
            }
            Setup {
                $dashboardState.Notice = (Get-BridgeText 'Pasta preparada para o Concord local.')
                $refresh = $true
            }
        }
    } catch { $dashboardState.Notice = $_.Exception.Message }
    finally { $job.Process.Dispose() }
    if ($refresh) { Start-WorkspaceAction snapshot $null Snapshot -Quiet }
    Update-DashboardControls
}

function Format-ConcordMessageDetails($Result) {
    $lines = foreach ($item in @($Result.messages; $Result.results) | Where-Object { $_ }) {
        $body = if ($item.content) { $item.content } elseif ($item.snippet) { $item.snippet } else { ConvertTo-Json -InputObject $item -Depth 7 }
        if ($item.senderAgentId) { "$($item.senderAgentId) → $($item.recipientAgentId)`n$body" }
        else { "$body" }
    }
    if ($lines) { return ($lines -join ([Environment]::NewLine + [Environment]::NewLine)) }
    if ($Result.scope -eq 'search') { return (Get-BridgeText 'Nenhum resultado para essa busca.') }
    return (ConvertTo-Json -InputObject $Result -Depth 10)
}

function Show-ConcordText([string] $Title, [string] $Content) {
    $form = [Windows.Window]::new()
    $form.Owner = $window
    $form.Title = $Title
    $form.Width = 680
    $form.Height = 470
    $form.WindowStartupLocation = 'CenterOwner'
    $text = [Windows.Controls.TextBox]::new()
    $text.Text = $Content
    $text.IsReadOnly = $true
    $text.TextWrapping = 'Wrap'
    $text.Padding = [Windows.Thickness]::new(14)
    $text.VerticalScrollBarVisibility = 'Auto'
    $text.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#191B22')
    $text.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#E1E2EA')
    $form.Content = $text
    $null = $form.ShowDialog()
}

function Read-ConcordFields($Title, $Fields) {
    $form = [Windows.Window]::new()
    $form.Owner = $window
    $form.Title = $Title
    $form.Width = 490
    $form.MaxHeight = 660
    $form.SizeToContent = 'Height'
    $form.WindowStartupLocation = 'CenterOwner'
    $form.ResizeMode = 'NoResize'
    $form.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#191B22')
    $form.Foreground = [Windows.Media.BrushConverter]::new().ConvertFromString('#E1E2EA')
    $form.FontSize = 14
    $layout = [Windows.Controls.DockPanel]::new()
    $layout.Margin = [Windows.Thickness]::new(20)
    $save = [Windows.Controls.Button]::new()
    $save.Content = 'Confirmar'
    $save.Padding = [Windows.Thickness]::new(15, 6, 15, 6)
    $save.HorizontalAlignment = 'Right'
    [Windows.Controls.DockPanel]::SetDock($save, 'Bottom')
    $layout.Children.Add($save) | Out-Null
    $scroll = [Windows.Controls.ScrollViewer]::new()
    $scroll.VerticalScrollBarVisibility = 'Auto'
    $fieldsPanel = [Windows.Controls.StackPanel]::new()
    $scroll.Content = $fieldsPanel
    $layout.Children.Add($scroll) | Out-Null
    $inputs = @{}
    foreach ($field in $Fields) {
        $caption = [Windows.Controls.Label]::new()
        $caption.Content = $field.Label
        $caption.Foreground = $form.Foreground
        $fieldsPanel.Children.Add($caption) | Out-Null
        if ($field.Choices) {
            $control = [Windows.Controls.ComboBox]::new()
            $control.ItemsSource = [string[]] $field.Choices
            $control.IsEditable = [bool] $field.Editable
            $control.SelectedIndex = 0
        } elseif ($field.Secret) {
            $control = [Windows.Controls.PasswordBox]::new()
            $control.MaxLength = 512
        } else {
            $control = [Windows.Controls.TextBox]::new()
            $control.MinHeight = if ($field.Multiline) { 55 } else { 28 }
            $control.AcceptsReturn = [bool] $field.Multiline
            $control.MaxLength = 16384
            $control.TextWrapping = 'Wrap'
        }
        $control.Margin = [Windows.Thickness]::new(0, 0, 0, 12)
        $caption.Target = $control
        $fieldsPanel.Children.Add($control) | Out-Null
        $inputs[$field.Key] = $control
    }
    $save.Add_Click({ $form.DialogResult = $true }.GetNewClosure())
    $form.Content = $layout
    if (!$form.ShowDialog()) { return }
    $values = @{}
    foreach ($key in $inputs.Keys) {
        $inputControl = $inputs[$key]
        $values[$key] = if ($inputControl -is [Windows.Controls.PasswordBox]) { $inputControl.Password.Trim() } else { $inputControl.Text.Trim() }
    }
    return $values
}

function Split-ConcordLines([string] $Text) {
    return @($Text -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Send-DashboardMessage([bool] $Reply) {
    $text = $DashMessageText.Text.Trim()
    if (!$text) { return }
    $payload = @{ content = $text; idempotency_key = [Guid]::NewGuid().ToString() }
    if ($Reply) {
        if (!$DashReplyConcord.IsEnabled) { return }
        $payload.operation = 'reply'
        $payload.reply_to_message_id = $DashInbox.SelectedItem.Id
    } else {
        if (!$DashSendConcord.IsEnabled) { return }
        $payload.operation = 'prompt'
        $payload.to_agent_id = $DashDestination.SelectedValue
    }
    Start-WorkspaceAction update $payload Message
}

function Invoke-SelectedTaskAction {
    $task = $DashTasks.SelectedItem
    if (!$task) { return }
    $action = $DashTaskAction.SelectedItem.Tag
    $payload = @{ task_id = $task.task_id; expected_version = [int] $task.version }
    switch ($action) {
        { $_ -in 'handoff','review-packet' } { Start-WorkspaceAction $action @{task_id=$task.task_id} TaskReport; return }
        note {
            $types = [ordered] @{ (Get-BridgeText 'Progresso')='progress'; (Get-BridgeText 'Decisão')='decision'; (Get-BridgeText 'Descoberta')='finding'; (Get-BridgeText 'Bloqueio')='blocker'
                (Get-BridgeText 'Pergunta')='question'; (Get-BridgeText 'Resposta')='answer'; (Get-BridgeText 'Intenção')='intent'; (Get-BridgeText 'Suposição')='assumption' }
            $entry = Read-ConcordFields (Get-BridgeText 'Registrar nota') @(
                @{Key='kind';Label=(Get-BridgeText 'Tipo de nota');Choices=@($types.Keys)},
                @{Key='body';Label=(Get-BridgeText 'Nota');Multiline=$true}
            )
            if ($entry -and $entry.body) { Start-WorkspaceAction update @{operation='record';task_id=$task.task_id;kind=$types[$entry.kind];content=$entry.body} Mutation }
            return
        }
        finish {
            $states = [ordered] @{ (Get-BridgeText 'Concluída')='complete'; (Get-BridgeText 'Pronta para revisão')='review_ready'; (Get-BridgeText 'Evidência para repasse')='handoff'; (Get-BridgeText 'Encerrada')='closed' }
            $entry = Read-ConcordFields (Get-BridgeText 'Registrar resultado') @(
                @{Key='outcome';Label=(Get-BridgeText 'Resultado');Choices=@($states.Keys)},
                @{Key='summary';Label=(Get-BridgeText 'O que mudou');Multiline=$true},
                @{Key='files';Label=(Get-BridgeText 'Arquivos alterados, um por linha');Multiline=$true},
                @{Key='tests';Label=(Get-BridgeText 'Testes executados, um por linha');Multiline=$true},
                @{Key='risks';Label=(Get-BridgeText 'Riscos ou pendências, um por linha');Multiline=$true}
            )
            if (!$entry -or !$entry.summary) { return }
            $payload.outcome = $states[$entry.outcome]
            $payload.what_changed = $entry.summary
            $payload.changed_files = @(Split-ConcordLines $entry.files)
            $payload.tests_run = @(Split-ConcordLines $entry.tests)
            $payload.known_risks = @(Split-ConcordLines $entry.risks)
            Start-WorkspaceAction finish $payload Mutation
            return
        }
    }
    $payload.action = $action
    $fields = @()
    if ($action -in 'assign','reassign','offer') {
        $fields += @{ Key='to'; Label=(Get-BridgeText 'Agente de destino'); Choices=@($dashboardState.Data.agents.id); Editable=$true }
    }
    if ($action -eq 'offer') {
        $fields += @{ Key='summary'; Label=(Get-BridgeText 'O que mudou'); Multiline=$true }
        $fields += @{ Key='next'; Label=(Get-BridgeText 'Próximos passos'); Multiline=$true }
    }
    $fields += @{ Key='reason'; Label='Motivo' }
    $entry = Read-ConcordFields $DashTaskAction.Text $fields
    if (!$entry) { return }
    if ($entry.to) { $payload.to_agent_id = $entry.to }
    if ($entry.summary) { $payload.what_changed = $entry.summary }
    if ($entry.next) { $payload.next_steps = @(Split-ConcordLines $entry.next) }
    if ($entry.reason) { $payload.reason = $entry.reason }
    Start-WorkspaceAction transfer $payload Mutation
}

function Reset-WorkspaceView([string] $Folder) {
    $dashboardState.Root = $Folder
    $dashboardState.Data = $null
    $dashboardState.Notice = ''
    $DashInbox.ItemsSource = $DashDestination.ItemsSource = $DashAgents.ItemsSource = $DashTasks.ItemsSource = $null
    $DashTaskDetail.Clear()
    $DashDiagnostics.Clear()
    if (Test-ProjectToolsVisible) { Start-WorkspaceAction snapshot $null Snapshot }
    Update-DashboardControls
}

$DashPickFolder.Add_Click({ Choose-RoomWorkspace })
$DashPrepare.Add_Click({ Start-WorkspaceAction setup $null Setup })
$DashSync.Add_Click({ Start-WorkspaceAction snapshot $null Snapshot })
$DashSendConcord.Add_Click({ Send-DashboardMessage $false })
$DashReplyConcord.Add_Click({ Send-DashboardMessage $true })
$DashThreadConcord.Add_Click({
    if ($DashInbox.SelectedItem) { Start-WorkspaceAction thread @{message_id=$DashInbox.SelectedItem.Id} MessageDetails }
})
$DashFindConcord.Add_Click({
    $entry = Read-ConcordFields (Get-BridgeText 'Buscar no projeto') @(@{Key='term';Label=(Get-BridgeText 'Palavra ou frase em mensagens, decisões ou repasses')})
    if ($entry -and $entry.term) { Start-WorkspaceAction search @{query=$entry.term} MessageDetails }
})
$DashMessageText.Add_TextChanged({ Update-DashboardControls })
$DashDestination.Add_SelectionChanged({ Update-DashboardControls })
$DashInbox.Add_SelectionChanged({ Update-DashboardControls })
$DashTasks.Add_SelectionChanged({ Update-DashboardControls })
$DashNewTask.Add_Click({
    $entry = Read-ConcordFields (Get-BridgeText 'Nova tarefa') @(
        @{ Key='id'; Label=(Get-BridgeText 'Identificador da tarefa (ex.: revisar-docs)') },
        @{ Key='title'; Label=(Get-BridgeText 'Título') },
        @{ Key='files'; Label=(Get-BridgeText 'Arquivos a reservar, um por linha'); Multiline=$true }
    )
    if ($entry -and $entry.id -and $entry.title) {
        Start-WorkspaceAction start @{
            task_id=$entry.id; title=$entry.title; expected_files=@(Split-ConcordLines $entry.files)
        } Mutation
    }
})
$DashOpenTask.Add_Click({ if ($DashTasks.SelectedItem) { Start-WorkspaceAction inspect @{task_id=$DashTasks.SelectedItem.task_id} Task } })
$DashApplyTask.Add_Click({ Invoke-SelectedTaskAction })
$DashProjectStatus.Add_Click({ Start-WorkspaceAction status $null Report })
$DashAdapters.Add_Click({ Start-WorkspaceAction adapters $null Report })
$DashDoctor.Add_Click({ Start-WorkspaceAction doctor $null Report })
$DashExport.Add_Click({ Start-WorkspaceAction export $null Report })
$DashCheckClaims.Add_Click({
    $entry = Read-ConcordFields (Get-BridgeText 'Checar reserva de arquivos') @(@{Key='files';Label=(Get-BridgeText 'Caminhos no projeto, um por linha');Multiline=$true})
    if ($entry -and $entry.files) { Start-WorkspaceAction check @{files=@(Split-ConcordLines $entry.files)} Report }
})
Update-DashboardControls
