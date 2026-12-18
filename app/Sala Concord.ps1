param([string] $TestMessage, [string] $Preview, [string] $TestWorkspace, [switch] $TestProjectMode, [switch] $TestCatalog, [string] $TestClaudeModel, [string] $TestCodexModel, [string] $TestClaudeEffort, [string] $TestCodexEffort, [string] $ReloadId)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$node = (Get-Command node.exe).Source
$runner = Join-Path $PSScriptRoot 'Concord Room.mjs'
$directory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'HarnessBridge\room-runtime'
$demoRoot = Join-Path (Split-Path $directory) 'demo'
[IO.Directory]::CreateDirectory($directory) | Out-Null
[IO.Directory]::CreateDirectory($demoRoot) | Out-Null
. (Join-Path $PSScriptRoot 'Bridge Log.ps1')
Write-BridgeEvent 'app.start' 'started'
$projectPreference = Join-Path $directory 'projeto-selecionado.txt'
$reloadFile = if ($ReloadId -match '^[a-f0-9]{32}$') { Join-Path $directory "reload-$ReloadId.json" }
$reloadData = if ($reloadFile -and [IO.File]::Exists($reloadFile)) {
    ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($reloadFile, [Text.Encoding]::UTF8))
}
$workspaceRoot = if ($TestWorkspace) { (Resolve-Path -LiteralPath $TestWorkspace).Path }
    elseif ($reloadData.workspace -and [IO.Directory]::Exists($reloadData.workspace)) { $reloadData.workspace }
    elseif (!$TestMessage -and !$Preview -and [IO.File]::Exists($projectPreference)) {
        $lastFolder = [IO.File]::ReadAllText($projectPreference).Trim()
        if ([IO.Directory]::Exists($lastFolder)) { $lastFolder } else { $demoRoot }
    } else { $demoRoot }

. (Join-Path $PSScriptRoot 'Bridge Language.ps1')
[xml] $markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Harness Bridge" Width="1400" Height="900" MinWidth="750" MinHeight="530"
        WindowStartupLocation="Manual" Background="#111319" Foreground="#E1E2EA"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True">
  <Window.Resources>
    <Style TargetType="TabItem">
      <Setter Property="Foreground" Value="#C3C6D4"/>
      <Setter Property="Padding" Value="12,4"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="TabItem">
          <Border x:Name="HeaderSurface" Background="Transparent" Padding="{TemplateBinding Padding}"
                  BorderBrush="Transparent" CornerRadius="6" BorderThickness="1" Margin="0">
            <ContentPresenter ContentSource="Header" RecognizesAccessKey="True"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="HeaderSurface" Property="Background" Value="#282A30"/></Trigger>
            <Trigger Property="IsSelected" Value="True">
              <Setter TargetName="HeaderSurface" Property="Background" Value="#282A30"/>
              <Setter Property="Foreground" Value="#F2F5FF"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="HeaderSurface" Property="BorderBrush" Value="#F2F5FF"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="ComboBoxItem">
          <Border x:Name="Option" Padding="9,5" Background="Transparent"><ContentPresenter/></Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsSelected" Value="True"><Setter TargetName="Option" Property="Background" Value="#283B57"/></Trigger>
            <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Option" Property="Background" Value="#384E70"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ComboBox">
      <Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="Background" Value="#1D1F26"/><Setter Property="BorderBrush" Value="#424752"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="MinHeight" Value="25"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="ComboBox">
          <Grid>
            <Border x:Name="Field" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6"/>
            <ToggleButton Focusable="False" ClickMode="Press"
                          IsChecked="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
              <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
                <Border Background="Transparent">
                  <Path Data="M0,0 L4,4 L8,0" Stroke="#BBCBE4" StrokeThickness="1.5" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,9,0"/>
                </Border>
              </ControlTemplate></ToggleButton.Template>
            </ToggleButton>
            <ContentPresenter x:Name="Value" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" ContentTemplateSelector="{TemplateBinding ItemTemplateSelector}"
                              Margin="8,0,25,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
            <TextBox x:Name="PART_EditableTextBox" Visibility="Collapsed" Background="Transparent" BorderThickness="0"
                     Foreground="#E1E2EA" CaretBrush="#E1E2EA" Margin="5,0,24,0" VerticalContentAlignment="Center"/>
            <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True" Focusable="False" IsOpen="{TemplateBinding IsDropDownOpen}">
              <Border MinWidth="{Binding ActualWidth, ElementName=Field}" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="5" Padding="3">
                <ScrollViewer MaxHeight="{TemplateBinding MaxDropDownHeight}" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
              </Border>
            </Popup>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsEditable" Value="True">
              <Setter TargetName="Value" Property="Visibility" Value="Collapsed"/>
              <Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocusWithin" Value="True"><Setter TargetName="Field" Property="BorderBrush" Value="#AEC6FF"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".65"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ModelPicker" TargetType="ComboBox" BasedOn="{StaticResource {x:Type ComboBox}}">
      <Setter Property="Padding" Value="9,4"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="IsEditable" Value="True"/>
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="ToolTip" Value="Escolha um modelo ou digite seu identificador exato."/>
    </Style>
    <Style TargetType="Button">
      <Setter Property="Foreground" Value="#002E6B"/><Setter Property="Background" Value="#AEC6FF"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FontWeight" Value="Medium"/><Setter Property="FontSize" Value="13"/><Setter Property="Padding" Value="16,4"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="Button">
          <Border x:Name="Surface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                  BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}, FallbackValue=8, TargetNullValue=8}" Padding="{TemplateBinding Padding}">
            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Surface" Property="Opacity" Value=".85"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Surface" Property="Opacity" Value=".45"/></Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Surface" Property="BorderBrush" Value="#FFFFFF"/><Setter TargetName="Surface" Property="BorderThickness" Value="1"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
      <Setter Property="Background" Value="#1D1F26"/><Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="FontSize" Value="12"/><Setter Property="Padding" Value="10,6"/>
      <Setter Property="BorderBrush" Value="#424752"/><Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="SettingsNavigationButton" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#DDE4F1"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="MinHeight" Value="42"/>
      <Setter Property="MinWidth" Value="116"/>
      <Setter Property="Padding" Value="13,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="RadioButton">
          <Border x:Name="PageSurface" Background="#1D222C" BorderBrush="#48546A" BorderThickness="1"
                  CornerRadius="9" Padding="{TemplateBinding Padding}">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Center" VerticalAlignment="Center">
              <Border x:Name="PageIndicator" Width="18" Height="18" CornerRadius="9" BorderBrush="#8491A9"
                      BorderThickness="1" Margin="0,0,8,0" VerticalAlignment="Center">
                <Path x:Name="PageCheck" Data="M0,4 L3,7 L9,0" Stroke="#10223E" StrokeThickness="1.8"
                      StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round"
                      HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Hidden"/>
              </Border>
              <ContentPresenter VerticalAlignment="Center" RecognizesAccessKey="True"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Setter TargetName="PageSurface" Property="Background" Value="#2A3343"/>
              <Setter TargetName="PageSurface" Property="BorderBrush" Value="#8799B7"/>
            </Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter Property="Foreground" Value="#F6F8FF"/>
              <Setter TargetName="PageSurface" Property="Background" Value="#253B5B"/>
              <Setter TargetName="PageSurface" Property="BorderBrush" Value="#A7C2FF"/>
              <Setter TargetName="PageIndicator" Property="Background" Value="#A7C2FF"/>
              <Setter TargetName="PageIndicator" Property="BorderBrush" Value="#A7C2FF"/>
              <Setter TargetName="PageCheck" Property="Visibility" Value="Visible"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True">
              <Setter TargetName="PageSurface" Property="BorderBrush" Value="#FFFFFF"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False">
              <Setter TargetName="PageSurface" Property="Opacity" Value=".65"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SettingsActionButton" TargetType="Button" BasedOn="{StaticResource SecondaryButton}">
      <Setter Property="Background" Value="#253247"/>
      <Setter Property="BorderBrush" Value="#687D9E"/>
      <Setter Property="Foreground" Value="#F0F5FF"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="MinHeight" Value="36"/>
      <Setter Property="Padding" Value="12,6"/>
    </Style>
    <Style x:Key="SkillSwitch" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#E1E2EA"/>
      <Setter Property="Padding" Value="0,5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="SwitchTrack" Width="32" Height="18" CornerRadius="9" Padding="2" Margin="0,0,10,0"
                      Background="#383E4D" VerticalAlignment="Center">
                <Ellipse x:Name="SwitchThumb" Width="14" Height="14" HorizontalAlignment="Left" Fill="#C3C6D4"/>
              </Border>
              <ContentPresenter VerticalAlignment="Center" Margin="{TemplateBinding Padding}" RecognizesAccessKey="True"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="SwitchTrack" Property="Background" Value="#5862A2"/>
                <Setter TargetName="SwitchThumb" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="SwitchThumb" Property="Fill" Value="White"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="SwitchTrack" Property="BorderBrush" Value="#AEC6FF"/>
                <Setter TargetName="SwitchTrack" Property="BorderThickness" Value="1"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.6"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="IconButton" TargetType="Button" BasedOn="{StaticResource SecondaryButton}">
      <Setter Property="Width" Value="32"/><Setter Property="Height" Value="32"/>
      <Setter Property="Padding" Value="0"/><Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderThickness" Value="0"/><Setter Property="FontSize" Value="15"/>
    </Style>
    <Style x:Key="RoomSwitch" TargetType="CheckBox">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="CheckBox">
          <DockPanel Background="Transparent">
            <Border x:Name="SwitchTrack" DockPanel.Dock="Left" Width="32" Height="18" CornerRadius="9" Background="#3A4153"
                    BorderBrush="Transparent" BorderThickness="1" Margin="0,0,9,0" VerticalAlignment="Center">
              <Ellipse x:Name="SwitchThumb" Width="12" Height="12" Fill="#C3C6D4" HorizontalAlignment="Left"
                       VerticalAlignment="Center" Margin="2,0"/>
            </Border>
            <ContentPresenter VerticalAlignment="Center"/>
          </DockPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="HorizontalContentAlignment" Value="Right">
              <Setter TargetName="SwitchTrack" Property="DockPanel.Dock" Value="Right"/>
              <Setter TargetName="SwitchTrack" Property="Margin" Value="9,0,0,0"/>
            </Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="SwitchTrack" Property="Background" Value="#5E68A5"/>
              <Setter TargetName="SwitchThumb" Property="Fill" Value="#FFFFFF"/>
              <Setter TargetName="SwitchThumb" Property="HorizontalAlignment" Value="Right"/>
            </Trigger>
            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="SwitchTrack" Property="BorderBrush" Value="#FFFFFF"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".62"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="ScrollBar">
          <Track x:Name="PART_Track" IsDirectionReversed="True">
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
              <Border Background="#424752" CornerRadius="4" Margin="1,0"/>
            </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </ControlTemplate></Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/><Setter Property="Height" Value="8"/><Setter Property="MinHeight" Value="8"/>
          <Setter Property="Template">
            <Setter.Value><ControlTemplate TargetType="ScrollBar">
              <Track x:Name="PART_Track">
                <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
                  <Border Background="#424752" CornerRadius="4" Margin="0,1"/>
                </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
              </Track>
            </ControlTemplate></Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="TreeViewItem">
      <Setter Property="Foreground" Value="#C3CDDD"/>
      <Setter Property="IsExpanded" Value="True"/>
      <Setter Property="Template">
        <Setter.Value><ControlTemplate TargetType="TreeViewItem">
          <StackPanel>
            <Border x:Name="Row" Background="Transparent" CornerRadius="6" Padding="4,6,8,6" Margin="0,1">
              <DockPanel>
                <ToggleButton x:Name="Expander" DockPanel.Dock="Left" Width="16" Focusable="False" ClickMode="Press"
                              IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
                  <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
                    <Border Background="Transparent">
                      <Path x:Name="Arrow" Data="M0,0 L4,4 L0,8" Stroke="#9DA1B0" StrokeThickness="1.5"
                            HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsChecked" Value="True"><Setter TargetName="Arrow" Property="Data" Value="M0,0 L4,4 L8,0"/></Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate></ToggleButton.Template>
                </ToggleButton>
                <ContentPresenter ContentSource="Header" Margin="4,0,0,0" VerticalAlignment="Center"/>
              </DockPanel>
            </Border>
            <ItemsPresenter x:Name="ItemsHost" Margin="16,0,0,0"/>
          </StackPanel>
          <ControlTemplate.Triggers>
            <Trigger Property="IsExpanded" Value="False"><Setter TargetName="ItemsHost" Property="Visibility" Value="Collapsed"/></Trigger>
            <Trigger Property="HasItems" Value="False"><Setter TargetName="Expander" Property="Visibility" Value="Hidden"/></Trigger>
            <Trigger SourceName="Row" Property="IsMouseOver" Value="True"><Setter TargetName="Row" Property="Background" Value="#282A30"/></Trigger>
            <Trigger Property="IsSelected" Value="True">
              <Setter TargetName="Row" Property="Background" Value="#282A30"/>
              <Setter Property="Foreground" Value="#F2F5FF"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".6"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid x:Name="RoomShell" Background="#111319">
    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
      <Border x:Name="SessionSidebar" Grid.Column="0" Width="264" Background="#191B22" BorderBrush="#424752" BorderThickness="0,0,1,0">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top" Margin="14,16,14,9">
            <StackPanel Orientation="Horizontal" Margin="1,3,0,6">
              <Ellipse Width="10" Height="10" Fill="#AEC6FF" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBlock Text="Harness Bridge" FontFamily="{DynamicResource HeadingFont}" FontSize="16"/>
            </StackPanel>
            <Button x:Name="NewSubSession" Content="+ Subsessão" Style="{StaticResource SecondaryButton}" Padding="8,6"
                    Margin="0,7,0,0" ToolTip="Cria uma subsessão dentro da sala do Bridge selecionada."/>
            <DockPanel Margin="6,18,0,5">
              <Button x:Name="ChooseRoomFolder" DockPanel.Dock="Right" Content="Abrir pasta" Style="{StaticResource SecondaryButton}"
                      Padding="4,2" BorderThickness="0" Background="Transparent" Foreground="#AEC6FF"
                      ToolTip="Abrir outra pasta e retomar as conversas dela"/>
              <TextBlock Text="PROJETO" VerticalAlignment="Center" Foreground="#C3C6D4" FontSize="11" FontWeight="SemiBold"/>
            </DockPanel>
            <DockPanel>
              <Button x:Name="NewProject" DockPanel.Dock="Right" Content="+ Novo" Margin="6,0,0,0"
                          Style="{StaticResource SecondaryButton}" ToolTip="Escolher uma pasta para começar um projeto"/>
              <Border Background="#1D1F26" CornerRadius="6" Padding="8,5">
              <TextBlock x:Name="RoomFolderPath" Foreground="#E1E2EA" FontSize="13" FontWeight="Medium" TextTrimming="CharacterEllipsis"/>
            </Border>
            </DockPanel>
            <Grid Margin="0,12,0,0">
              <TextBox x:Name="SessionSearch" Background="#23262E" Foreground="#E1E2EA" CaretBrush="#E1E2EA"
                       BorderBrush="#424752" Padding="8,5" AutomationProperties.Name="Buscar sessões"
                       ToolTip="Buscar por nome ou pasta"/>
              <TextBlock Text="Buscar sessões" Foreground="#A5A9B7" Margin="9,0" VerticalAlignment="Center" IsHitTestVisible="False">
                <TextBlock.Style>
                  <Style TargetType="TextBlock">
                    <Setter Property="Visibility" Value="Collapsed"/>
                    <Style.Triggers>
                      <DataTrigger Binding="{Binding Text, ElementName=SessionSearch}" Value="">
                        <Setter Property="Visibility" Value="Visible"/>
                      </DataTrigger>
                    </Style.Triggers>
                  </Style>
                </TextBlock.Style>
              </TextBlock>
            </Grid>
          </StackPanel>
          <Border DockPanel.Dock="Bottom" BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="14,9">
            <DockPanel>
              <Button x:Name="OpenSettings" DockPanel.Dock="Right" Content="⚙" Style="{StaticResource IconButton}"
                      AutomationProperties.Name="Configurações" ToolTip="Configurações"/>
              <Button x:Name="ReloadApp" DockPanel.Dock="Right" Content="↻" Style="{StaticResource IconButton}"
                      AutomationProperties.Name="Recarregar app" ToolTip="Recarregar app mantendo o rascunho"/>
              <ComboBox x:Name="LanguagePicker" DockPanel.Dock="Right" Width="87" Margin="4,0,4,0"
                        AutomationProperties.Name="Idioma da interface" ToolTip="Idioma da interface" SelectedValuePath="Tag">
                <ComboBoxItem Content="English" Tag="en"/>
                <ComboBoxItem Content="Português" Tag="pt"/>
              </ComboBox>
              <TextBlock Text="{Binding Text, ElementName=RoomFolderPath}" FontFamily="{DynamicResource MonoFont}"
                         Foreground="#C3C6D4" FontSize="12" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
          </Border>
          <TreeView x:Name="SessionTree" Background="Transparent" BorderThickness="0" Padding="10,2,10,10"
                    ScrollViewer.HorizontalScrollBarVisibility="Disabled" AutomationProperties.Name="Salas e sessões dos harnesses">
            <TreeView.Template>
              <ControlTemplate TargetType="TreeView">
                <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                        BorderThickness="{TemplateBinding BorderThickness}">
                  <ScrollViewer Focusable="False" Padding="{TemplateBinding Padding}"
                                HorizontalScrollBarVisibility="{TemplateBinding ScrollViewer.HorizontalScrollBarVisibility}"
                                VerticalScrollBarVisibility="{TemplateBinding ScrollViewer.VerticalScrollBarVisibility}"
                                CanContentScroll="{TemplateBinding ScrollViewer.CanContentScroll}">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </Border>
              </ControlTemplate>
            </TreeView.Template>
            <TreeViewItem x:Name="AgentFolder" IsExpanded="False" AutomationProperties.Name="Agentes">
              <TreeViewItem.Header>
                <StackPanel Orientation="Horizontal">
                  <TextBlock FontFamily="Segoe MDL2 Assets" Text="&#xE8B7;" Margin="0,0,7,0" VerticalAlignment="Center"/>
                  <TextBlock Text="Agentes"/>
                </StackPanel>
              </TreeViewItem.Header>
            </TreeViewItem>
          </TreeView>
        </DockPanel>
      </Border>
    <Grid x:Name="ChatColumn" Grid.Column="1">
        <DockPanel Margin="0,6,0,0" Visibility="Collapsed">
          <Button x:Name="NewConversation" DockPanel.Dock="Right" Content="Nova conversa" Style="{StaticResource SecondaryButton}" Margin="8,0,0,0"/>
          <TextBlock DockPanel.Dock="Left" Text="Conversa" Foreground="#C3C6D4" VerticalAlignment="Center" Margin="0,0,8,0"/>
          <ComboBox x:Name="ConversationPicker" VerticalAlignment="Center" AutomationProperties.Name="Conversa desta pasta"/>
        </DockPanel>
        <Popup x:Name="ParticipantsPopup" Placement="Bottom" VerticalOffset="5" AllowsTransparency="True" StaysOpen="False">
          <Border x:Name="ParticipantsMenu" Background="#23262E" BorderBrush="#424752" BorderThickness="1" CornerRadius="12" Padding="14" Width="462"
                  KeyboardNavigation.TabNavigation="Cycle">
            <StackPanel>
              <TextBlock Text="Quem responde" FontSize="15" FontWeight="SemiBold" Margin="0,0,0,8"/>
              <Grid Margin="0,0,0,4">
                <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                <TextBlock Text="Participante" Foreground="#A5A9B6"/>
                <TextBlock Grid.Column="1" Text="Modelo" Foreground="#A5A9B6"/>
                <TextBlock Grid.Column="2" Text="Esforço" Foreground="#A5A9B6" Margin="5,0,0,0"/>
              </Grid>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                  <CheckBox x:Name="ClaudeActive" Content="Claude Code" IsChecked="True" Foreground="#E8B4F1"
                      Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Left" VerticalAlignment="Center" Margin="0,0,5,0"
                      ToolTip="Incluir Claude Code no próximo envio" AutomationProperties.Name="Incluir Claude Code"/>
                  <ComboBox Grid.Column="1" VerticalAlignment="Center" x:Name="Claude" Style="{StaticResource ModelPicker}" SelectedIndex="0" AutomationProperties.Name="Modelo do Claude Code">
                <ComboBoxItem Content="Sonnet" Tag="sonnet"/><ComboBoxItem Content="Haiku" Tag="haiku"/><ComboBoxItem Content="Opus" Tag="opus"/>
              </ComboBox>
                  <ComboBox x:Name="ClaudeEffort" Grid.Column="2" Width="96" VerticalAlignment="Center" Margin="5,0,0,0" ToolTip="Nível de esforço" SelectedValuePath="Tag"
                        Background="Transparent" BorderThickness="0"
                        AutomationProperties.Name="Nível de esforço do Claude Code"/>
                </Grid>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                  <CheckBox x:Name="CodexActive" Content="Codex" IsChecked="True" Foreground="#ACC6FF"
                      Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Left" VerticalAlignment="Center" Margin="0,0,5,0"
                      ToolTip="Incluir Codex no próximo envio" AutomationProperties.Name="Incluir Codex"/>
                  <ComboBox Grid.Column="1" VerticalAlignment="Center" x:Name="Codex" Style="{StaticResource ModelPicker}" SelectedIndex="0" AutomationProperties.Name="Modelo do Codex">
                <ComboBoxItem Content="6.1 Terra" Tag="gpt-6.1-terra"/><ComboBoxItem Content="6 Luna" Tag="gpt-6-luna"/>
              </ComboBox>
                  <ComboBox x:Name="CodexEffort" Grid.Column="2" Width="96" VerticalAlignment="Center" Margin="5,0,0,0" ToolTip="Nível de esforço" SelectedValuePath="Tag"
                        Background="Transparent" BorderThickness="0"
                        AutomationProperties.Name="Nível de esforço do Codex"/>
                </Grid>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                  <CheckBox x:Name="GeminiActive" Content="Gemini" Foreground="#A6DDBA" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Left"
                        VerticalAlignment="Center" Margin="0,0,5,0" AutomationProperties.Name="Incluir Gemini"
                        ToolTip="Antigravity CLI com sua conta Google. No projeto, o Gemini pode consultar arquivos."/>
                  <ComboBox Grid.Column="1" VerticalAlignment="Center" x:Name="Gemini" Style="{StaticResource ModelPicker}" SelectedIndex="0" Visibility="Collapsed"
                        AutomationProperties.Name="Modelo e esforço do Gemini">
                <ComboBoxItem Content="Gemini 4 Carbon (Medium)" Tag="gemini-4-carbon-medium"/>
              </ComboBox>
                  <ComboBox x:Name="GeminiFamily" Grid.Column="1" VerticalAlignment="Center" SelectedValuePath="Tag"
                            AutomationProperties.Name="Modelo do Gemini"/>
                  <ComboBox x:Name="GeminiEffort" Grid.Column="2" Width="96" VerticalAlignment="Center" Margin="5,0,0,0"
                            SelectedValuePath="Tag" AutomationProperties.Name="Nível de esforço do Gemini"/>

                </Grid>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                  <CheckBox x:Name="QwenActive" Content="Qwen" Foreground="#F0C48C" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Left"
                        VerticalAlignment="Center" Margin="0,0,5,0" AutomationProperties.Name="Incluir Qwen Code"
                        ToolTip="Usa a configuração do Qwen Code. No projeto, o Qwen participa em modo de consulta."/>
                  <ComboBox Grid.Column="1" VerticalAlignment="Center" x:Name="Qwen" Style="{StaticResource ModelPicker}" SelectedIndex="0"
                        AutomationProperties.Name="Modelo do Qwen Code">
                <ComboBoxItem Content="Padrão" Tag="qwen-configured"/>
                <ComboBoxItem Content="3.8 Flash" Tag="qwen3.8-flash"/>
                <ComboBoxItem Content="4 Max" Tag="qwen4-max"/>
              </ComboBox>

                </Grid>
                <Grid Margin="0,2">
                  <Grid.ColumnDefinitions><ColumnDefinition Width="138"/><ColumnDefinition Width="*"/><ColumnDefinition Width="104"/></Grid.ColumnDefinitions>
                  <CheckBox x:Name="DeepSeekActive" Content="DeepSeek" Foreground="#9DDCEF" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Left"
                        VerticalAlignment="Center" Margin="0,0,5,0" AutomationProperties.Name="Incluir DeepSeek"/>
                  <ComboBox Grid.Column="1" VerticalAlignment="Center" x:Name="DeepSeek" Style="{StaticResource ModelPicker}" SelectedIndex="0"
                        AutomationProperties.Name="Modelo do DeepSeek">
                <ComboBoxItem Content="V4 Pro" Tag="deepseek-v4-pro"/>
                <ComboBoxItem Content="V4.1 Flash" Tag="deepseek-flash"/>
              </ComboBox>
                  <ComboBox x:Name="DeepSeekEffort" Grid.Column="2" Width="96" VerticalAlignment="Center" Margin="5,0,0,0" SelectedValuePath="Tag"
                        Background="Transparent" BorderThickness="0" AutomationProperties.Name="Nível de esforço do DeepSeek"/>
                </Grid>
              <Button x:Name="InviteRoomParticipants" Content="Convidar participantes" Style="{StaticResource SecondaryButton}"
                      HorizontalAlignment="Left" Margin="0,10,0,0"/>
            </StackPanel>
          </Border>
        </Popup>
      <TabControl x:Name="Sections" Background="#111319" Foreground="#E1E2EA" BorderThickness="0" Padding="0">
        <TabControl.Template>
          <ControlTemplate TargetType="TabControl">
            <DockPanel KeyboardNavigation.TabNavigation="Local">
              <Border DockPanel.Dock="Top" BorderBrush="#424752" BorderThickness="0,0,0,1" Padding="20,0" Height="56">
                <DockPanel VerticalAlignment="Center">
                  <Button x:Name="ToggleSessions" DockPanel.Dock="Left" Content="◧" Style="{StaticResource IconButton}" Margin="0,0,12,0"
                          AutomationProperties.Name="Alternar sessões" ToolTip="Ocultar sessões"/>
                  <Button x:Name="MinimizeRoom" DockPanel.Dock="Right" Content="−" Style="{StaticResource IconButton}"
                          AutomationProperties.Name="Minimizar janela" ToolTip="Minimizar janela"/>
                  <Button x:Name="MoveRoomToPrimary" DockPanel.Dock="Right" Content="▣" Style="{StaticResource IconButton}"
                          AutomationProperties.Name="Mover para a tela principal" ToolTip="Mover para a tela principal"/>
                  <Button x:Name="ToggleContext" DockPanel.Dock="Right" Content="◨  Fontes" Margin="8,0,0,0"
                          Style="{StaticResource SecondaryButton}" ToolTip="Mostrar fontes e contexto"/>
                  <Button x:Name="ParticipantsButton" DockPanel.Dock="Right" Margin="8,0,0,0" MaxWidth="220"
                          Content="Participantes" AutomationProperties.Name="Participantes" Style="{StaticResource SecondaryButton}"/>
                  <Border DockPanel.Dock="Right" Background="#191B22" BorderBrush="#424752" BorderThickness="1"
                          CornerRadius="8" Padding="2" VerticalAlignment="Center">
                    <TabPanel IsItemsHost="True" KeyboardNavigation.TabIndex="1"/>
                  </Border>
                  <TextBlock x:Name="RoomTitle" Text="Sala de conversa" FontFamily="{DynamicResource HeadingFont}" FontSize="16"
                             TextTrimming="CharacterEllipsis" VerticalAlignment="Center" Margin="0,0,10,0"/>
                </DockPanel>
              </Border>
              <ContentPresenter x:Name="PART_SelectedContentHost" ContentSource="SelectedContent"/>
            </DockPanel>
          </ControlTemplate>
        </TabControl.Template>
        <TabItem Header="Sala de conversa" x:Name="RoomTab">
          <Grid>
          <Grid x:Name="RoomBody">
          <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
    <Grid Grid.Row="0" Margin="24,20,16,4">
      <StackPanel x:Name="Empty" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="420">
        <TextBlock Text="A sala está vazia" FontSize="17" FontWeight="SemiBold" HorizontalAlignment="Center"/>
        <TextBlock Text="Marque quem deve responder e escreva uma mensagem abaixo."
                   Foreground="#9DA1B0" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0"/>
      </StackPanel>
      <ScrollViewer x:Name="Timeline" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
        <StackPanel MaxWidth="768">
        <ItemsControl x:Name="Messages">
          <ItemsControl.ItemTemplate>
            <DataTemplate>
              <Grid Margin="0,0,8,18">
                <Border x:Name="MessageBubble" Padding="8,5" CornerRadius="12">
                  <StackPanel>
                    <DockPanel>
                  <StackPanel x:Name="AgentByline" Orientation="Horizontal">
                    <Ellipse Width="8" Height="8" Fill="{Binding Color}" VerticalAlignment="Center" Margin="0,0,8,0"/>
                    <TextBlock Text="{Binding Label}" Foreground="{Binding Color}" FontWeight="Medium" FontSize="12" TextTrimming="CharacterEllipsis"/>
                    <TextBlock Text="{Binding Time}" Foreground="#C3C6D4" FontFamily="{DynamicResource MonoFont}" FontSize="11"
                               Margin="9,0,0,0" VerticalAlignment="Center"/>
                  </StackPanel>
                    </DockPanel>
                    <TextBox x:Name="MessageText" Text="{Binding Content, Mode=OneWay}" TextWrapping="Wrap" IsReadOnly="True" BorderThickness="0"
                             Padding="0" Background="Transparent" Foreground="#E1E2EA" Margin="0,8,0,0" FontSize="14"/>
                    <TextBlock x:Name="MessageFiles" Text="{Binding Files}" TextWrapping="Wrap" Foreground="#B4CBF8" FontSize="12" Margin="0,7,0,0"/>
                    <StackPanel Orientation="Horizontal">
                    <Button x:Name="SecondOpinion" Content="Pedir segunda opinião" Style="{StaticResource SecondaryButton}"
                            HorizontalAlignment="Left" Margin="0,6,0,0" Padding="8,3" Visibility="Collapsed"
                            IsEnabled="{Binding Tag, RelativeSource={RelativeSource AncestorType=ItemsControl}}"/>
                    <Button x:Name="OpenDelegatedRoom" Content="Abrir conversa filha" Style="{StaticResource SecondaryButton}"
                            HorizontalAlignment="Left" Margin="6,6,0,0" Padding="8,3" Visibility="Collapsed"/>
                    <Button x:Name="TurnChanges" Content="Alterações desta resposta" Style="{StaticResource SecondaryButton}"
                            HorizontalAlignment="Left" Margin="6,6,0,0" Padding="8,3" Visibility="Collapsed"/>
                    </StackPanel>
                  </StackPanel>
                </Border>
              </Grid>
              <DataTemplate.Triggers>
                <DataTrigger Binding="{Binding Role}" Value="user">
                  <Setter TargetName="MessageBubble" Property="Background" Value="#282A30"/>
                  <Setter TargetName="MessageBubble" Property="HorizontalAlignment" Value="Right"/>
                  <Setter TargetName="MessageBubble" Property="MinWidth" Value="160"/>
                  <Setter TargetName="MessageBubble" Property="MaxWidth" Value="520"/>
                  <Setter TargetName="MessageBubble" Property="Padding" Value="14,10"/>
                  <Setter TargetName="AgentByline" Property="Visibility" Value="Collapsed"/>
                </DataTrigger>
                <DataTrigger Binding="{Binding Content}" Value=""><Setter TargetName="MessageText" Property="Visibility" Value="Collapsed"/></DataTrigger>
                <DataTrigger Binding="{Binding Files}" Value=""><Setter TargetName="MessageFiles" Property="Visibility" Value="Collapsed"/></DataTrigger>
                <DataTrigger Binding="{Binding HasChild}" Value="True"><Setter TargetName="OpenDelegatedRoom" Property="Visibility" Value="Visible"/></DataTrigger>
                <DataTrigger Binding="{Binding HasTurnChanges}" Value="True"><Setter TargetName="TurnChanges" Property="Visibility" Value="Visible"/></DataTrigger>
                <DataTrigger Binding="{Binding CanReview}" Value="True"><Setter TargetName="SecondOpinion" Property="Visibility" Value="Visible"/></DataTrigger>
              </DataTemplate.Triggers>
            </DataTemplate>
          </ItemsControl.ItemTemplate>
        </ItemsControl>
        <Border x:Name="ProjectReviewCard" Visibility="Collapsed" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1"
                CornerRadius="12" Margin="0,3,8,12">
          <StackPanel>
            <DockPanel Margin="12,7">
              <Button x:Name="ReviewCardButton" DockPanel.Dock="Right" Content="Ver alterações" Style="{StaticResource SecondaryButton}" Padding="9,4"/>
              <TextBlock x:Name="ReviewCardTitle" FontFamily="{DynamicResource HeadingFont}" FontSize="14" VerticalAlignment="Center"/>
            </DockPanel>
            <ItemsControl x:Name="ReviewCardFiles">
              <ItemsControl.ItemTemplate><DataTemplate>
                <Border BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="12,6">
                  <TextBlock Text="{Binding}" TextTrimming="CharacterEllipsis" FontFamily="{DynamicResource MonoFont}" FontSize="12"/>
                </Border>
              </DataTemplate></ItemsControl.ItemTemplate>
            </ItemsControl>
          </StackPanel>
        </Border>
        </StackPanel>
      </ScrollViewer>
    </Grid>
    <Border Grid.Row="1" Padding="24,8,24,16">
      <StackPanel MaxWidth="768">
        <ScrollViewer MaxHeight="220" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="RoomApprovalCards"/></ScrollViewer>
        <Button x:Name="StopDelegation" Content="Parar delegação" Style="{StaticResource SecondaryButton}"
                Visibility="Collapsed" HorizontalAlignment="Left" Margin="0,0,0,8"/>
        <UniformGrid x:Name="AgentActivity" Rows="1" Visibility="Collapsed" Margin="0,0,0,8">
          <Border x:Name="ClaudeActivity" Background="#1E1B28" BorderBrush="#332B43" BorderThickness="1" CornerRadius="8" Padding="10,6" Margin="0,0,4,0">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="ClaudeElapsed" DockPanel.Dock="Right" Foreground="#AEB8CA" FontSize="12" Margin="6,0,0,0"/>
                <TextBlock Text="Claude Code" Foreground="#E8B4F1" FontSize="12" FontWeight="SemiBold"/>
              </DockPanel>
              <TextBlock x:Name="ClaudeActivityText" Foreground="#D7DDE8" FontSize="12" TextTrimming="CharacterEllipsis"
                         AutomationProperties.LiveSetting="Polite" Margin="0,2,0,5"/>
              <ProgressBar Height="3" IsIndeterminate="True" Foreground="#E8B4F1" Background="#332B43" BorderThickness="0"
                           AutomationProperties.Name="Claude Code em andamento"/>
            </StackPanel>
          </Border>
          <Border x:Name="CodexActivity" Background="#1A2030" BorderBrush="#2D3B4D" BorderThickness="1" CornerRadius="8" Padding="10,6" Margin="4,0,0,0">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="CodexElapsed" DockPanel.Dock="Right" Foreground="#AEB8CA" FontSize="12" Margin="6,0,0,0"/>
                <TextBlock Text="Codex" Foreground="#ACC6FF" FontSize="12" FontWeight="SemiBold"/>
              </DockPanel>
              <TextBlock x:Name="CodexActivityText" Foreground="#D7DDE8" FontSize="12" TextTrimming="CharacterEllipsis"
                         AutomationProperties.LiveSetting="Polite" Margin="0,2,0,5"/>
              <ProgressBar Height="3" IsIndeterminate="True" Foreground="#ACC6FF" Background="#2D3B4D" BorderThickness="0"
                           AutomationProperties.Name="Codex em andamento"/>
            </StackPanel>
          </Border>
          <Border x:Name="GeminiActivity" Background="#182621" BorderBrush="#314B40" BorderThickness="1" CornerRadius="8" Padding="10,6" Margin="4,0,0,0">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="GeminiElapsed" DockPanel.Dock="Right" Foreground="#AEB8CA" FontSize="12" Margin="6,0,0,0"/>
                <TextBlock Text="Gemini" Foreground="#A6DDBA" FontSize="12" FontWeight="SemiBold"/>
              </DockPanel>
              <TextBlock x:Name="GeminiActivityText" Foreground="#D7DDE8" FontSize="12" TextTrimming="CharacterEllipsis"
                         AutomationProperties.LiveSetting="Polite" Margin="0,2,0,5"/>
              <ProgressBar Height="3" IsIndeterminate="True" Foreground="#A6DDBA" Background="#314B40" BorderThickness="0"
                           AutomationProperties.Name="Gemini em andamento"/>
            </StackPanel>
          </Border>
          <Border x:Name="QwenActivity" Background="#292319" BorderBrush="#4C3D26" BorderThickness="1" CornerRadius="8" Padding="10,6" Margin="4,0,0,0">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="QwenElapsed" DockPanel.Dock="Right" Foreground="#AEB8CA" FontSize="12" Margin="6,0,0,0"/>
                <TextBlock Text="Qwen Code" Foreground="#F0C48C" FontSize="12" FontWeight="SemiBold"/>
              </DockPanel>
              <TextBlock x:Name="QwenActivityText" Foreground="#D7DDE8" FontSize="12" TextTrimming="CharacterEllipsis"
                         AutomationProperties.LiveSetting="Polite" Margin="0,2,0,5"/>
              <ProgressBar Height="3" IsIndeterminate="True" Foreground="#F0C48C" Background="#4C3D26" BorderThickness="0"
                           AutomationProperties.Name="Qwen Code em andamento"/>
            </StackPanel>
          </Border>
          <Border x:Name="DeepSeekActivity" Background="#19272E" BorderBrush="#2C4551" BorderThickness="1" CornerRadius="8" Padding="10,6" Margin="4,0,0,0">
            <StackPanel>
              <DockPanel>
                <TextBlock x:Name="DeepSeekElapsed" DockPanel.Dock="Right" Foreground="#AEB8CA" FontSize="12" Margin="6,0,0,0"/>
                <TextBlock Text="DeepSeek" Foreground="#9DDCEF" FontSize="12" FontWeight="SemiBold"/>
              </DockPanel>
              <TextBlock x:Name="DeepSeekActivityText" Foreground="#D7DDE8" FontSize="12" TextTrimming="CharacterEllipsis"
                         AutomationProperties.LiveSetting="Polite" Margin="0,2,0,5"/>
              <ProgressBar Height="3" IsIndeterminate="True" Foreground="#9DDCEF" Background="#2C4551" BorderThickness="0"
                           AutomationProperties.Name="DeepSeek em andamento"/>
            </StackPanel>
          </Border>
        </UniformGrid>
        <Border x:Name="ComposerFrame" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="16" Padding="12,8">
          <StackPanel>
            <WrapPanel x:Name="DraftFiles" Margin="0,0,0,5" Visibility="Collapsed"/>
            <DockPanel>
              <Button x:Name="AttachFile" Content="+" Style="{StaticResource SecondaryButton}" Width="32" Height="36" Padding="0" Margin="0" VerticalAlignment="Center"
                          Background="Transparent" BorderThickness="0" AutomationProperties.Name="Anexar arquivo"
                          ToolTip="Até 4 arquivos de 25 MB cada. O áudio de até 5 minutos é transcrito aqui. PDFs de até 20 páginas são lidos como texto e até 4 imagens de páginas."/>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="0">
                <Button x:Name="VoiceInput" Style="{StaticResource IconButton}" VerticalAlignment="Center" Margin="0,0,4,0"
                        AutomationProperties.Name="Microfone" ToolTip="Gravar com o microfone">
                  <Viewbox Width="19" Height="19">
                    <Canvas Width="24" Height="24">
                      <Path x:Name="MicIcon" Data="M12,2 A3,3 0 0 1 15,5 L15,10 A3,3 0 0 1 9,10 L9,5 A3,3 0 0 1 12,2 Z M5,10 A7,7 0 0 0 19,10 M12,17 L12,22 M8,22 L16,22"
                            StrokeThickness="1.8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                            Stroke="{Binding Foreground, ElementName=VoiceInput}"/>
                      <Rectangle x:Name="StopRecordingIcon" Width="12" Height="12" Canvas.Left="6" Canvas.Top="6"
                                 RadiusX="2" RadiusY="2" Fill="#FFBAB6" Visibility="Collapsed"/>
                    </Canvas>
                  </Viewbox>
                </Button>
              <Button x:Name="Send" Width="36" Height="36" Padding="0"
                      VerticalAlignment="Center" AutomationProperties.Name="Enviar" ToolTip="Enviar">
                <Button.Tag><CornerRadius>20</CornerRadius></Button.Tag>
                <Viewbox Width="19" Height="19">
                  <Canvas Width="24" Height="24">
                    <Path Data="M12,19 L12,5 M5,12 L12,5 L19,12" StrokeThickness="2.2" StrokeStartLineCap="Round"
                          StrokeEndLineCap="Round" StrokeLineJoin="Round" Stroke="{Binding Foreground, ElementName=Send}"/>
                  </Canvas>
                </Viewbox>
              </Button>
              </StackPanel>
            <Grid Margin="6,0">
            <TextBox x:Name="Draft" MinHeight="42" MaxHeight="150" Background="Transparent" Foreground="#E1E2EA" CaretBrush="#E1E2EA"
                     BorderThickness="0" Padding="4,12" TextWrapping="Wrap" AcceptsReturn="True" MaxLength="12000"
                     VerticalScrollBarVisibility="Auto" AutomationProperties.Name="Mensagem para a sala"
                     ToolTip="Digite / para ver os comandos. Enter envia. Shift+Enter quebra a linha."/>
              <Popup x:Name="RoomCommandPopup" PlacementTarget="{Binding ElementName=Draft}" Placement="Top"
                     VerticalOffset="-7" AllowsTransparency="True" Focusable="False">
                <Border Background="#232730" BorderBrush="#424752" BorderThickness="1" CornerRadius="10" Padding="5">
                  <ListBox x:Name="RoomCommandList" DisplayMemberPath="Caption" Focusable="False" MaxHeight="270"
                           MaxWidth="{Binding ActualWidth, ElementName=Draft}" MinWidth="180" BorderThickness="0"
                           Background="Transparent" Foreground="#E1E2EA" AutomationProperties.Name="Comandos da sala"
                           ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                    <ListBox.ItemContainerStyle>
                      <Style TargetType="ListBoxItem">
                        <Setter Property="Focusable" Value="False"/>
                        <Setter Property="Padding" Value="10,6"/>
                        <Style.Triggers>
                          <Trigger Property="IsSelected" Value="True">
                            <Setter Property="Background" Value="#424D68"/>
                            <Setter Property="Foreground" Value="#FFFFFF"/>
                          </Trigger>
                        </Style.Triggers>
                      </Style>
                    </ListBox.ItemContainerStyle>
                  </ListBox>
                </Border>
              </Popup>
              <TextBlock x:Name="DraftHint" Text="Escreva sua mensagem… (Enter para enviar)" Foreground="#C3C6D4" Margin="4,12,0,0"
                         TextTrimming="CharacterEllipsis" IsHitTestVisible="False">
                <TextBlock.Style><Style TargetType="TextBlock">
                  <Setter Property="Visibility" Value="Collapsed"/>
                  <Style.Triggers><DataTrigger Binding="{Binding Text, ElementName=Draft}" Value="">
                    <Setter Property="Visibility" Value="Visible"/>
                  </DataTrigger></Style.Triggers>
                </Style></TextBlock.Style>
              </TextBlock>
            </Grid>
            </DockPanel>
            <TextBlock x:Name="SendOptionsNotice" HorizontalAlignment="Right" Foreground="#D4BCD9" FontSize="12"
                       TextWrapping="Wrap" Margin="0,3,0,0" Visibility="Collapsed"/>
          </StackPanel>
        </Border>
        <DockPanel Margin="3,7,3,0">
          <Button x:Name="RoomToWorkflow" DockPanel.Dock="Right" Content="Executar como fluxo" Style="{StaticResource SecondaryButton}"
                  Margin="8,0,0,0" Padding="6,3"/>
          <StackPanel x:Name="CompactProgress" DockPanel.Dock="Left" Orientation="Horizontal" Visibility="Collapsed"
                      Margin="0,0,6,0" VerticalAlignment="Center" IsHitTestVisible="False">
            <Ellipse Width="4" Height="4" Fill="#ACC6FF" Margin="0,0,3,0"/>
            <Ellipse Width="4" Height="4" Fill="#ACC6FF" Margin="0,0,3,0"/>
            <Ellipse Width="4" Height="4" Fill="#ACC6FF"/>
          </StackPanel>
          <TextBlock x:Name="StatusLine" Foreground="#9DA1B0" FontSize="12" TextWrapping="Wrap" VerticalAlignment="Center"/>
        </DockPanel>
        <TextBlock x:Name="RoomTokenUsage" Margin="3,2,3,0" Foreground="#9DA1B0" FontSize="11"
                   TextWrapping="Wrap" Visibility="Collapsed"/>
      </StackPanel>
    </Border>
          </Grid>
          <DockPanel x:Name="NativeHistoryPanel" Visibility="Collapsed" Margin="24,18,24,16">
            <StackPanel DockPanel.Dock="Top" Margin="0,0,0,12">
              <DockPanel Margin="0,0,0,10">
                <Button x:Name="NativeTerminal" DockPanel.Dock="Right" Content="Terminal nativo"
                        Style="{StaticResource SecondaryButton}" Margin="8,0,0,0"/>
                <Button x:Name="RefreshNativeHistory" DockPanel.Dock="Right" Content="↻ Atualizar histórico"
                        Style="{StaticResource SecondaryButton}" Margin="8,0,0,0"/>
                <Button x:Name="BackToRoom" DockPanel.Dock="Left" Content="‹ Voltar à sala" Style="{StaticResource SecondaryButton}"
                        Margin="0,0,10,0"/>
                <TextBlock x:Name="NativeHistoryTitle" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center"
                           TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
              </DockPanel>
              <TextBlock x:Name="NativeHistoryLocation" Foreground="#C3C6D4" TextTrimming="CharacterEllipsis"
                         ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}"/>
              <Button x:Name="InviteNativeParticipants" Content="Convidar participantes" Style="{StaticResource SecondaryButton}"
                      HorizontalAlignment="Left" Margin="0,8,0,0"/>
              <ScrollViewer MaxHeight="220" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="NativeApprovalCards"/></ScrollViewer>
              <TextBlock x:Name="NativeHistoryStatus" Foreground="#9DA1B0" FontSize="12" TextWrapping="Wrap" Margin="0,6,0,0"/>
            </StackPanel>
            <Border DockPanel.Dock="Bottom" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1"
                    CornerRadius="14" Padding="10" Margin="0,10,0,0">
              <DockPanel>
                <Button x:Name="NativeSend" DockPanel.Dock="Right" Width="36" Height="36" Padding="0" Margin="8,0,0,0"
                        VerticalAlignment="Center" AutomationProperties.Name="Enviar para a sessão original" ToolTip="Enviar para a sessão original">
                  <Button.Tag><CornerRadius>20</CornerRadius></Button.Tag>
                  <Path Data="M12,19 L12,5 M5,12 L12,5 L19,12" StrokeThickness="2.2" StrokeStartLineCap="Round"
                        StrokeEndLineCap="Round" StrokeLineJoin="Round" Stroke="{Binding Foreground, ElementName=NativeSend}"/>
                </Button>
                <Grid>
                <TextBox x:Name="NativeDraft" Background="Transparent" BorderThickness="0" Foreground="#E1E2EA"
                         CaretBrush="#E1E2EA" Padding="4,7" MinHeight="42" MaxHeight="150" AcceptsReturn="True" TextWrapping="Wrap"
                         VerticalScrollBarVisibility="Auto" MaxLength="12000" AutomationProperties.Name="Mensagem para a sessão original"
                         ToolTip="Digite / para ver os comandos. Enter envia. Shift+Enter quebra a linha."/>
                <Popup x:Name="NativeCommandPopup" PlacementTarget="{Binding ElementName=NativeDraft}" Placement="Top"
                       VerticalOffset="-7" AllowsTransparency="True" Focusable="False">
                  <Border Background="#232730" BorderBrush="#424752" BorderThickness="1" CornerRadius="10" Padding="5">
                    <ListBox x:Name="NativeCommandList" DisplayMemberPath="Caption" Focusable="False" MaxHeight="270"
                             MaxWidth="{Binding ActualWidth, ElementName=NativeDraft}" MinWidth="180" BorderThickness="0"
                             Background="Transparent" Foreground="#E1E2EA" AutomationProperties.Name="Comandos da sessão original"
                             ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
                  </Border>
                </Popup>
                </Grid>
              </DockPanel>
            </Border>
            <ListBox x:Name="NativeHistoryMessages" Background="Transparent" BorderThickness="0" Padding="0"
                     HorizontalContentAlignment="Stretch" ScrollViewer.HorizontalScrollBarVisibility="Disabled"
                     VirtualizingPanel.VirtualizationMode="Recycling" AutomationProperties.Name="Mensagens da sessão nativa">
              <ListBox.ItemTemplate>
                <DataTemplate>
                  <Border Background="#1D1F26" CornerRadius="10" Padding="12,9" Margin="0,0,4,8" MaxWidth="768">
                    <StackPanel>
                      <TextBlock Text="{Binding label}" Foreground="#ACC6FF" FontWeight="SemiBold" FontSize="12"/>
                      <TextBox Text="{Binding content, Mode=OneWay}" TextWrapping="Wrap" IsReadOnly="True" BorderThickness="0"
                               Background="Transparent" Foreground="#E1E2EA" Padding="0" Margin="0,6,0,0"/>
                    </StackPanel>
                  </Border>
                </DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
          </DockPanel>
          <DockPanel x:Name="AgentConversation" Visibility="Collapsed" Margin="24,18,24,16">
            <StackPanel DockPanel.Dock="Top" Margin="0,0,0,12">
              <DockPanel>
                <Button x:Name="BackFromAgent" DockPanel.Dock="Left" Content="‹ Voltar à sala" Style="{StaticResource SecondaryButton}" Margin="0,0,10,0"/>
                <TextBlock x:Name="AgentConversationTitle" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center"/>
              </DockPanel>
              <WrapPanel x:Name="AgentModelControls" Margin="0,10,0,0">
                <StackPanel Margin="0,0,10,4">
                  <TextBlock Text="Harness" Margin="0,0,0,3"/>
                  <ComboBox x:Name="AgentHarness" Width="140" SelectedValuePath="Tag" AutomationProperties.Name="Harness"/>
                </StackPanel>
                <StackPanel Margin="0,0,10,4">
                  <TextBlock Text="Modelo" Margin="0,0,0,3"/>
                  <ComboBox x:Name="AgentModel" MinWidth="155" MaxWidth="260" SelectedValuePath="Tag" AutomationProperties.Name="Modelo"/>
                </StackPanel>
                <StackPanel Margin="0,0,0,4">
                  <TextBlock Text="Nível de esforço" Margin="0,0,0,3"/>
                  <ComboBox x:Name="AgentEffort" Width="110" SelectedValuePath="Tag" AutomationProperties.Name="Nível de esforço"/>
                </StackPanel>
              </WrapPanel>
              <TextBlock x:Name="AgentModelHint" Foreground="#A5A9B6" TextWrapping="Wrap" Margin="0,2,0,0"/>
            </StackPanel>
            <DockPanel DockPanel.Dock="Bottom" Margin="4,7,0,0">
              <StackPanel x:Name="AgentConversationProgress" DockPanel.Dock="Left" Orientation="Horizontal" Visibility="Collapsed"
                          Margin="0,0,8,0" VerticalAlignment="Center" IsHitTestVisible="False">
                <Ellipse Width="5" Height="5" Fill="#ACC6FF" Margin="0,0,4,0"/>
                <Ellipse Width="5" Height="5" Fill="#ACC6FF" Margin="0,0,4,0"/>
                <Ellipse Width="5" Height="5" Fill="#ACC6FF"/>
              </StackPanel>
              <TextBlock x:Name="AgentConversationStatus" Foreground="#A5A9B6" TextWrapping="Wrap" FontSize="12"
                         VerticalAlignment="Center" AutomationProperties.LiveSetting="Polite"/>
            </DockPanel>
            <Border DockPanel.Dock="Bottom" CornerRadius="14" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" Padding="10" Margin="0,10,0,0">
              <DockPanel>
                <Button x:Name="AgentConversationSend" DockPanel.Dock="Right" Content="↑" Width="36" Height="36" Padding="0" Margin="8,0,0,0"
                        AutomationProperties.Name="Enviar ao agente" ToolTip="Enviar ao agente"/>
                <TextBox x:Name="AgentConversationDraft" Background="Transparent" BorderThickness="0" Foreground="#E1E2EA" CaretBrush="#E1E2EA"
                         Padding="4,7" MinHeight="42" MaxHeight="150" AcceptsReturn="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                         MaxLength="2000" AutomationProperties.Name="Mensagem para o agente" ToolTip="Enter envia. Shift+Enter quebra a linha."/>
              </DockPanel>
            </Border>
            <ListBox x:Name="AgentConversationMessages" Background="Transparent" BorderThickness="0" Padding="0" HorizontalContentAlignment="Stretch"
                     VirtualizingPanel.ScrollUnit="Pixel" VirtualizingPanel.VirtualizationMode="Recycling">
              <ListBox.Template>
                <ControlTemplate TargetType="ListBox">
                  <ScrollViewer x:Name="AgentMessagesScroll" Focusable="False" CanContentScroll="True"
                                Background="{TemplateBinding Background}" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <ItemsPresenter/>
                  </ScrollViewer>
                </ControlTemplate>
              </ListBox.Template>
              <ListBox.ItemTemplate>
                <DataTemplate>
                  <Border x:Name="AgentMessageCard" Background="#1D1F26" CornerRadius="10" Padding="12,9" Margin="0,0,4,8">
                    <StackPanel>
                      <TextBlock Text="{Binding label}" Foreground="#ACC6FF" FontWeight="SemiBold" FontSize="12"/>
                      <TextBox Text="{Binding content, Mode=OneWay}" TextWrapping="Wrap" IsReadOnly="True" BorderThickness="0"
                               Background="Transparent" Foreground="#E1E2EA" Padding="0" Margin="0,6,0,0"
                               VerticalScrollBarVisibility="Disabled" HorizontalScrollBarVisibility="Disabled"/>
                    </StackPanel>
                  </Border>
                </DataTemplate>
              </ListBox.ItemTemplate>
            </ListBox>
          </DockPanel>
          </Grid>
        </TabItem>
        <TabItem Header="Fluxos" x:Name="WorkflowsTab">
          <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
            <StackPanel Margin="24,18,24,16" MaxWidth="900">
              <TextBlock Text="Fluxos de trabalho" FontSize="20" FontWeight="SemiBold"/>
              <TextBlock x:Name="WorkflowFolder" FontSize="12" Foreground="#A5A9B6" TextWrapping="Wrap" Margin="0,4,0,14"/>
              <CheckBox x:Name="WorkflowToggle" Content="Ativar fluxos neste projeto" Style="{StaticResource RoomSwitch}"
                        Height="32" HorizontalContentAlignment="Left" Margin="0,0,0,8"/>
              <TextBlock x:Name="WorkflowDisabledHint" Text="Fluxos desligados neste projeto. Você pode consultar o histórico abaixo."
                         Foreground="#A5A9B6" TextWrapping="Wrap" Margin="0,0,0,6"/>
              <StackPanel x:Name="WorkflowConfiguration">
                <TextBlock Text="Planejar → Implementar → Revisar" FontSize="16" FontWeight="SemiBold"/>
                <TextBlock Text="A implementação pode editar arquivos após sua aprovação." Foreground="#D4BCD9" TextWrapping="Wrap" Margin="0,4,0,10"/>
                <StackPanel x:Name="WorkflowPickers"/>
                <TextBlock Text="Tarefa" Margin="0,10,0,4"/>
                <TextBox x:Name="WorkflowDraft" MinHeight="64" MaxHeight="160" Padding="8" AcceptsReturn="True" TextWrapping="Wrap"
                         MaxLength="12000" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="Tarefa do fluxo"/>
                <Expander x:Name="WorkflowContextPanel" Header="Mensagens da sala para levar ao fluxo" Visibility="Collapsed" Margin="0,8,0,0">
                  <ListBox x:Name="WorkflowContext" SelectionMode="Multiple" MaxHeight="160"
                           ScrollViewer.HorizontalScrollBarVisibility="Disabled">
                    <ListBox.ItemTemplate><DataTemplate>
                      <TextBlock Text="{Binding preview}" TextTrimming="CharacterEllipsis" ToolTip="{Binding content}"/>
                    </DataTemplate></ListBox.ItemTemplate>
                  </ListBox>
                </Expander>
                <Button x:Name="RunWorkflow" Content="Gerar plano" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left" Margin="0,10,0,0"/>
              </StackPanel>
              <TextBlock x:Name="WorkflowStatus" Foreground="#D4BCD9" TextWrapping="Wrap" Margin="0,8,0,0"/>
              <TextBlock Text="Execuções" FontSize="15" FontWeight="SemiBold" Margin="0,16,0,5"/>
              <ComboBox x:Name="WorkflowRuns" DisplayMemberPath="label" AutomationProperties.Name="Histórico de execuções"/>
              <StackPanel x:Name="WorkflowPlan" Visibility="Collapsed" Margin="0,10,0,0">
                <TextBlock Text="Revisar e aprovar plano" FontSize="16" FontWeight="SemiBold"/>
                <TextBlock Text="Edite as subtarefas e escolha quem executa cada uma. A implementação só começa após sua aprovação."
                           Foreground="#D4BCD9" TextWrapping="Wrap" Margin="0,4,0,8"/>
                <StackPanel x:Name="WorkflowPlanRows"/>
                <WrapPanel Margin="0,4,0,5">
                  <Button x:Name="AddWorkflowTask" Content="+ Subtarefa" Style="{StaticResource SecondaryButton}" Margin="0,0,6,4"/>
                  <Button x:Name="SaveWorkflowPlan" Content="Salvar plano" Style="{StaticResource SecondaryButton}" Margin="0,0,6,4"/>
                  <Button x:Name="ApproveWorkflowPlan" Content="Aprovar plano e implementar" Style="{StaticResource SecondaryButton}" Margin="0,0,0,4"/>
                </WrapPanel>
              </StackPanel>
              <TextBox x:Name="WorkflowHistory" IsReadOnly="True" TextWrapping="Wrap" AcceptsReturn="True" MinHeight="100" MaxHeight="440"
                       Padding="8" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="Histórico da execução" Margin="0,8,0,0"/>
            </StackPanel>
          </ScrollViewer>
        </TabItem>
        <TabItem Header="Recursos do projeto" x:Name="WorkspaceTab"/>
        <TabItem Header="Configurações" x:Name="SettingsTab" Visibility="Collapsed">
          <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
            <StackPanel x:Name="ExtensionSettings" Margin="24,18,24,16" MaxWidth="900">
              <DockPanel Margin="0,0,0,14">
                <Button x:Name="BackFromSettings" DockPanel.Dock="Right" Content="Voltar" Style="{StaticResource SettingsActionButton}"/>
                <TextBlock Text="Configurações" FontSize="20" FontWeight="SemiBold"/>
              </DockPanel>
              <WrapPanel Margin="0,0,0,10">
                <RadioButton x:Name="ShowCredentialSettings" GroupName="BridgeSettingsPage" Content="Credenciais"
                             Style="{StaticResource SettingsNavigationButton}" IsChecked="True"/>
                <RadioButton x:Name="ShowSkillSettings" GroupName="BridgeSettingsPage" Content="Skills"
                             Style="{StaticResource SettingsNavigationButton}"/>
                <RadioButton x:Name="ShowMcpSettings" GroupName="BridgeSettingsPage" Content="MCPs"
                             Style="{StaticResource SettingsNavigationButton}"/>
                <RadioButton x:Name="ShowCronSettings" GroupName="BridgeSettingsPage" Style="{StaticResource SettingsNavigationButton}"
                             AutomationProperties.Name="Cron Jobs">
                  <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE823;" FontFamily="Segoe MDL2 Assets" FontSize="18" Foreground="#A7C2FF" Margin="0,0,8,0"/>
                    <TextBlock Text="Cron Jobs" VerticalAlignment="Center"/>
                  </StackPanel>
                </RadioButton>
              </WrapPanel>
              <Border x:Name="CredentialSettingsSection" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                <StackPanel>
                  <DockPanel Margin="0,0,0,8">
                    <Button x:Name="PatreonSettings" DockPanel.Dock="Right" Content="Opções do Patreon" Style="{StaticResource SettingsActionButton}" Margin="8,0,0,0"/>
                    <StackPanel>
                      <TextBlock Text="Patreon" FontSize="16" FontWeight="SemiBold"/>
                      <TextBlock x:Name="PatreonCredentialStatus" Foreground="#C3CCDD" TextWrapping="Wrap" Margin="0,4,0,0"/>
                    </StackPanel>
                  </DockPanel>
                  <TextBlock Text="Token de acesso do criador" Margin="0,0,0,5"/>
                  <DockPanel Margin="0,0,0,10">
                    <Button x:Name="SavePatreonToken" DockPanel.Dock="Right" Content="Salvar e verificar" Style="{StaticResource SettingsActionButton}" Margin="8,0,0,0"/>
                    <PasswordBox x:Name="PatreonTokenInput" AutomationProperties.Name="Token de acesso do criador"
                                 Background="#13151B" Foreground="#E1E2EA" BorderBrush="#4C5361" Padding="8,5" VerticalContentAlignment="Center"/>
                  </DockPanel>
                  <DockPanel Margin="0,8,0,8">
                    <Button x:Name="ComposioCredentials" DockPanel.Dock="Right" Content="Configurar Composio" Style="{StaticResource SettingsActionButton}" Margin="8,0,0,0"/>
                    <TextBlock Text="Composio" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  </DockPanel>
                  <DockPanel Margin="0,8,0,0">
                    <Button x:Name="MailCredentials" DockPanel.Dock="Right" Content="Configurar OAuth" Style="{StaticResource SettingsActionButton}" Margin="8,0,0,0"/>
                    <TextBlock Text="Gmail e Outlook" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  </DockPanel>
                  <TextBlock x:Name="MailCredentialStatus" Foreground="#C3CCDD" TextWrapping="Wrap" Margin="0,8,0,0"/>
                </StackPanel>
              </Border>
              <Border x:Name="McpSettingsSection" Visibility="Collapsed" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                <StackPanel>
                  <DockPanel Margin="0,0,0,6">
                    <Button x:Name="RefreshNativeMcps" DockPanel.Dock="Right" Content="Atualizar lista" Style="{StaticResource SettingsActionButton}"/>
                    <TextBlock Text="MCPs nativos" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  </DockPanel>
                  <Expander x:Name="ConnectNativeMcpPanel" Header="Conectar MCP" Margin="0,6,0,8" Foreground="#ECECF1">
                    <StackPanel Margin="0,8,0,0">
                      <WrapPanel>
                        <StackPanel Margin="0,0,8,6">
                          <TextBlock Text="Destino"/>
                          <ComboBox x:Name="NativeMcpProvider" Width="170" SelectedIndex="0" SelectedValuePath="Tag">
                            <ComboBoxItem Content="Compartilhar no Bridge" Tag="bridge"/>
                            <ComboBoxItem Content="Claude Code" Tag="claude"/>
                            <ComboBoxItem Content="Qwen Code" Tag="qwen"/>
                          </ComboBox>
                        </StackPanel>
                        <StackPanel Margin="0,0,8,6">
                          <TextBlock Text="Nome do MCP"/>
                          <TextBox x:Name="NativeMcpName" Width="160" Padding="6" MaxLength="48" AutomationProperties.Name="Nome do MCP"/>
                        </StackPanel>
                        <StackPanel Margin="0,0,8,6">
                          <TextBlock Text="Endereço do servidor"/>
                          <TextBox x:Name="NativeMcpUrl" Width="280" Padding="6" MaxLength="2000" AutomationProperties.Name="Endereço do servidor"/>
                        </StackPanel>
                      </WrapPanel>
                      <Button x:Name="ConnectNativeMcp" Content="Adicionar MCP" HorizontalAlignment="Left" Style="{StaticResource SettingsActionButton}" Margin="0,2,0,6"/>
                      <TextBlock Text="Compartilhe entre sessões compatíveis ou cadastre no harness escolhido. Conexões nativas existentes têm prioridade." Foreground="#A5A9B6" TextWrapping="Wrap"/>
                    </StackPanel>
                  </Expander>
                  <TextBlock x:Name="NativeMcpStatus" Foreground="#A5A9B6" TextWrapping="Wrap" AutomationProperties.LiveSetting="Polite"/>
                  <StackPanel x:Name="NativeMcpRows" Margin="0,0,0,14"/>
                  <DockPanel Margin="0,0,0,6">
                    <Button x:Name="ImportMcp" DockPanel.Dock="Right" Content="Importar MCP" Style="{StaticResource SettingsActionButton}"/>
                    <TextBlock Text="MCPs compartilhados no Bridge" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
                  </DockPanel>
                  <TextBlock x:Name="EmptyMcpSettings" Text="Nenhum MCP compartilhado." Foreground="#A5A9B6"/>
                  <StackPanel x:Name="McpSettingsRows"/>
                </StackPanel>
              </Border>
              <StackPanel x:Name="SkillSettingsSection" Visibility="Collapsed">
                <DockPanel Margin="0,0,0,10">
                  <Button x:Name="RefreshSkills" DockPanel.Dock="Right" Content="Atualizar lista" Style="{StaticResource SettingsActionButton}"/>
                  <TextBlock Text="Skills instaladas" FontSize="16" FontWeight="SemiBold" VerticalAlignment="Center"/>
                </DockPanel>
                <TextBlock x:Name="NativeSkillStatus" Foreground="#A5A9B6" TextWrapping="Wrap" Margin="0,0,0,8"/>
                <StackPanel x:Name="NativeSkillRows"/>
                <TextBlock x:Name="BridgeSkillsHeading" Text="Skills do Bridge" FontWeight="SemiBold" Margin="0,12,0,8" Visibility="Collapsed"/>
                <StackPanel x:Name="SkillSettingsRows"/>
              </StackPanel>
              <StackPanel x:Name="CronSettingsSection" Visibility="Collapsed">
                <DockPanel Margin="0,0,0,10">
                  <Button x:Name="CronNew" Content="+ Novo job" DockPanel.Dock="Right" Style="{StaticResource SettingsActionButton}"/>
                  <TextBlock Text="Cron Jobs" FontSize="18" FontWeight="SemiBold" VerticalAlignment="Center"/>
                </DockPanel>
                <Border Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="8" Padding="8">
                  <StackPanel>
                    <Grid Margin="6,4,6,6" TextBlock.FontWeight="SemiBold">
                      <Grid.ColumnDefinitions><ColumnDefinition Width="1.1*"/><ColumnDefinition Width=".88*"/><ColumnDefinition Width="1.6*"/><ColumnDefinition Width="1.25*"/><ColumnDefinition Width="1.15*"/><ColumnDefinition Width=".77*"/></Grid.ColumnDefinitions>
                      <TextBlock Text="Job"/><TextBlock Grid.Column="1" Text="Origem"/><TextBlock Grid.Column="2" Text="Função"/>
                      <TextBlock Grid.Column="3" Text="Horários"/><TextBlock Grid.Column="4" Text="Modelo"/><TextBlock Grid.Column="5" Text="Status"/>
                    </Grid>
                    <TextBlock x:Name="CronEmpty" Text="Nenhum cron job configurado." Foreground="#A5A9B6" Margin="6,8"/>
                    <ListBox x:Name="CronRows" Background="Transparent" BorderThickness="0" HorizontalContentAlignment="Stretch">
                      <ListBox.ItemTemplate>
                        <DataTemplate>
                          <Grid Margin="4,7">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="1.1*"/><ColumnDefinition Width=".88*"/><ColumnDefinition Width="1.6*"/><ColumnDefinition Width="1.25*"/><ColumnDefinition Width="1.15*"/><ColumnDefinition Width=".77*"/></Grid.ColumnDefinitions>
                            <TextBlock Text="{Binding name}" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,0,6,0"/>
                            <TextBlock Grid.Column="1" Text="{Binding origin}" TextWrapping="Wrap" Margin="0,0,6,0"/>
                            <TextBlock Grid.Column="2" Text="{Binding prompt}" TextWrapping="Wrap" MaxHeight="54" ToolTip="{Binding prompt}" Margin="0,0,6,0"/>
                            <TextBlock Grid.Column="3" Text="{Binding recurrence}" TextWrapping="Wrap" ToolTip="{Binding scheduleSource}" Margin="0,0,6,0"/>
                            <TextBlock Grid.Column="4" Text="{Binding modelLabel}" TextWrapping="Wrap" Margin="0,0,6,0"/>
                            <TextBlock Grid.Column="5" Text="{Binding status}" TextWrapping="Wrap"/>
                          </Grid>
                        </DataTemplate>
                      </ListBox.ItemTemplate>
                    </ListBox>
                  </StackPanel>
                </Border>
                <WrapPanel Margin="0,8,0,0">
                  <Button x:Name="CronEdit" Content="Editar" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,4"/>
                  <Button x:Name="CronRun" Content="Executar agora" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,4"/>
                  <Button x:Name="CronPause" Content="Pausar tarefa" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,4"/>
                  <Button x:Name="CronHistory" Content="Abrir execuções" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,4"/>
                </WrapPanel>
                <TextBlock x:Name="CronNativeNotice" Visibility="Collapsed" Foreground="#A5A9B6" TextWrapping="Wrap" Margin="0,4,0,0"
                           Text="Horários, pausa e execuções dos jobs sincronizados são gerenciados no harness de origem."/>
                <Border x:Name="CronEditor" Visibility="Collapsed" Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="8" Padding="12" Margin="0,8,0,0">
                  <StackPanel>
                    <TextBlock Text="Nome do job" Margin="0,0,0,4"/>
                    <TextBox x:Name="CronName" MaxLength="70" Padding="6" AutomationProperties.Name="Nome do job"/>
                    <TextBlock Text="Função do job" Margin="0,8,0,4"/>
                    <TextBox x:Name="CronPrompt" AcceptsReturn="True" TextWrapping="Wrap" MinHeight="64" MaxHeight="132" MaxLength="2000"
                             Padding="6" VerticalScrollBarVisibility="Auto" AutomationProperties.Name="Função do job"/>
                    <WrapPanel Margin="0,8,0,0">
                      <StackPanel Margin="0,0,8,4"><TextBlock Text="Harness"/><ComboBox x:Name="CronHarness" Width="140" SelectedValuePath="Tag" AutomationProperties.Name="Harness"/></StackPanel>
                      <StackPanel Margin="0,0,8,4"><TextBlock Text="Modelo"/><ComboBox x:Name="CronModel" Width="220" SelectedValuePath="Tag" AutomationProperties.Name="Modelo"/></StackPanel>
                      <StackPanel Margin="0,0,0,4"><TextBlock Text="Nível de esforço"/><ComboBox x:Name="CronEffort" Width="120" SelectedValuePath="Tag" AutomationProperties.Name="Nível de esforço"/></StackPanel>
                    </WrapPanel>
                    <WrapPanel Margin="0,8,0,0">
                      <StackPanel Margin="0,0,8,4"><TextBlock Text="Horários locais, por exemplo 09:00, 18:00"/><TextBox x:Name="CronTimes" Width="245" Padding="6" AutomationProperties.Name="Horários"/></StackPanel>
                      <StackPanel><TextBlock Text="Repetir"/><ComboBox x:Name="CronDay" Width="150" SelectedValuePath="Tag" AutomationProperties.Name="Repetir"/></StackPanel>
                    </WrapPanel>
                    <WrapPanel Margin="0,10,0,0">
                      <Button x:Name="CronSave" Content="Salvar job" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,0"/>
                      <Button x:Name="CronCancel" Content="Cancelar" Style="{StaticResource SettingsActionButton}"/>
                    </WrapPanel>
                  </StackPanel>
                </Border>
                <TextBlock x:Name="CronStatus" Foreground="#D4BCD9" TextWrapping="Wrap" Margin="0,8,0,0" AutomationProperties.LiveSetting="Polite"/>
              </StackPanel>
              <StackPanel>
                <StackPanel.Style>
                  <Style TargetType="StackPanel">
                    <Style.Triggers>
                      <DataTrigger Binding="{Binding IsChecked, ElementName=ShowCredentialSettings}" Value="True">
                        <Setter Property="Visibility" Value="Collapsed"/>
                      </DataTrigger>
                      <DataTrigger Binding="{Binding IsChecked, ElementName=ShowCronSettings}" Value="True">
                        <Setter Property="Visibility" Value="Collapsed"/>
                      </DataTrigger>
                    </Style.Triggers>
                  </Style>
                </StackPanel.Style>
                <WrapPanel x:Name="ExtensionActions" Visibility="Collapsed" Margin="0,12,0,0">
                  <Button x:Name="SaveExtensions" Content="Aplicar" Style="{StaticResource SettingsActionButton}" Margin="0,0,8,4"/>
                  <Button x:Name="ResetExtensions" Content="Descartar alterações" Style="{StaticResource SettingsActionButton}" Margin="0,0,0,4"/>
                </WrapPanel>
                <TextBlock x:Name="ExtensionStatus" Foreground="#D4BCD9" TextWrapping="Wrap" Margin="0,8,0,0"/>
              </StackPanel>
            </StackPanel>
          </ScrollViewer>
        </TabItem>
      </TabControl>
    </Grid>
      <Border x:Name="ContextSidebar" Grid.Column="2" Width="300" Visibility="Collapsed"
              Background="#191B22" BorderBrush="#424752" BorderThickness="1,0,0,0">
        <DockPanel>
          <Border DockPanel.Dock="Bottom" BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="14,11">
            <TextBlock x:Name="ContextParticipants" Foreground="#C3C6D4" FontSize="12"/>
          </Border>
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="12,15,12,12">
              <DockPanel Margin="4,0,0,17">
                <Button x:Name="CloseContext" DockPanel.Dock="Right" Content="×" Style="{StaticResource IconButton}"
                        AutomationProperties.Name="Fechar fontes e contexto"/>
                <TextBlock Text="Fontes e contexto" FontFamily="{DynamicResource HeadingFont}" FontSize="14" VerticalAlignment="Center"/>
              </DockPanel>
              <TextBlock Text="PASTA DO PROJETO" Foreground="#C3C6D4" FontSize="11" FontWeight="SemiBold" Margin="4,0,0,7"/>
              <Border Background="#1D1F26" BorderBrush="#424752" BorderThickness="1" CornerRadius="6" Padding="9">
                <TextBlock Text="{Binding ToolTip, ElementName=RoomFolderPath}" FontFamily="{DynamicResource MonoFont}"
                           TextWrapping="Wrap" Foreground="#E1E2EA" FontSize="12"/>
              </Border>
              <Border x:Name="RoomSettings" BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="0,10,0,0" Margin="0,14,0,0">
                <StackPanel>
                  <TextBlock Text="CONFIGURAÇÕES DA SALA" Foreground="#C3C6D4" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,5"/>
                  <CheckBox x:Name="ProjectMode" Content="Trabalhar na pasta" Foreground="#C3C6D4" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Right"
                            Height="32" ToolTip="Abre a pasta selecionada para os agentes com as permissões escolhidas ao lado."/>
                  <CheckBox x:Name="IsolatedWorktrees" Content="Cópia Git por agente" Foreground="#C3C6D4" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Right"
                            Height="32" ToolTip="Cada agente recebe uma cópia do mesmo commit. Alterações locais ficam na pasta original."/>
                  <CheckBox x:Name="ReadReplies" Content="Ler respostas" Foreground="#C3C6D4" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Right"
                              Height="32" ToolTip="Lê em voz alta as próximas respostas com as vozes locais do Windows."/>
                  <StackPanel Orientation="Horizontal" Height="32">
                    <TextBlock Text="Rodadas de réplica" VerticalAlignment="Center" Margin="0,0,6,0"/>
                    <ComboBox x:Name="ReplyRounds" Width="62" SelectedIndex="0" SelectedValuePath="Tag" VerticalAlignment="Center"
                              AutomationProperties.Name="Rodadas de réplica">
                      <ComboBoxItem Tag="0" Content="0"/><ComboBoxItem Tag="1" Content="1"/><ComboBoxItem Tag="2" Content="2"/>
                      <ComboBoxItem Tag="3" Content="3"/><ComboBoxItem Tag="4" Content="4"/><ComboBoxItem Tag="5" Content="5"/>
                    </ComboBox>
                  </StackPanel>
                  <CheckBox x:Name="DelegationEnabled" Content="Permitir delegação" Foreground="#C3C6D4" Style="{StaticResource RoomSwitch}"
                            HorizontalContentAlignment="Right" Height="32"
                            ToolTip="Selecione um participante principal. Configure os modelos dos delegados no menu Participantes."/>
                                    <StackPanel Orientation="Horizontal" Height="32">
                    <TextBlock Text="Permissões" VerticalAlignment="Center" Margin="0,0,6,0"/>
                    <ComboBox x:Name="PermissionProfile" Width="140" VerticalAlignment="Center" SelectedIndex="0" SelectedValuePath="Tag"
                              AutomationProperties.Name="Permissões dos agentes"
                              ToolTip="Aplica a mesma opção aos participantes marcados quando o modo de projeto estiver ligado.">
                      <ComboBoxItem Tag="harness" Content="Do próprio harness"/>
                      <ComboBoxItem Tag="default" Content="Padrão da sala"/>
                      <ComboBoxItem Tag="read-only" Content="Somente leitura"/>
                      <ComboBoxItem Tag="review" Content="Pedir aprovação"/>
                      <ComboBoxItem Tag="workspace" Content="Editar na pasta"/>
                    </ComboBox>
                  </StackPanel>
                  <CheckBox x:Name="NativeTools" Content="Ferramentas nativas" Foreground="#C3C6D4" Style="{StaticResource RoomSwitch}" HorizontalContentAlignment="Right"
                            Height="32" ToolTip="Usa a configuração do Claude Code e do Codex. Os dois podem pedir autorização para trabalhar na pasta."/>
                </StackPanel>
              </Border>
              <Border x:Name="ContextAttachments" BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="0,10,0,0" Margin="0,14,0,0">
                <StackPanel>
                  <TextBlock Text="ANEXOS DA CONVERSA" Foreground="#C3C6D4" FontSize="11" FontWeight="SemiBold" Margin="4,0,0,7"/>
                  <ItemsControl x:Name="ContextFiles">
                    <ItemsControl.ItemTemplate><DataTemplate>
                      <Border Background="#1D1F26" CornerRadius="6" Padding="8,5" Margin="0,0,0,4">
                        <TextBlock Text="{Binding}" TextTrimming="CharacterEllipsis" FontFamily="{DynamicResource MonoFont}" FontSize="12"/>
                      </Border>
                    </DataTemplate></ItemsControl.ItemTemplate>
                  </ItemsControl>
                  <TextBlock x:Name="ContextEmpty" Text="Nenhum anexo enviado." Foreground="#9DA1B0" FontSize="12" Margin="4,0,0,0"/>
                </StackPanel>
              </Border>
              <Border BorderBrush="#424752" BorderThickness="0,1,0,0" Padding="0,10,0,0" Margin="0,14,0,0">
                <StackPanel>
                  <TextBlock x:Name="ContinuationSource" Foreground="#C3C6D4" TextWrapping="Wrap" Visibility="Collapsed" Margin="4,0,4,8"/>
                  <Button x:Name="ViewChanges" Content="Ver alterações" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left"/>
                  <Button x:Name="ConnectionDiagnostics" Content="Diagnóstico de conexão" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left" Margin="0,6,0,0"/>
                  <Button x:Name="OpenBridgeLog" Content="Abrir log local" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left" Margin="0,6,0,0"/>
                  <Button x:Name="CompactSession" Content="Compactar sessão" Style="{StaticResource SecondaryButton}" HorizontalAlignment="Left" Margin="0,6,0,0"
                          ToolTip="Compacta o contexto dos participantes selecionados. Disponível para Claude Code, Codex e Gemini."/>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </DockPanel>
      </Border>
  </Grid>
</Window>
'@
Convert-BridgeMarkup $markup
$window = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($markup))
$window.Dispatcher.Add_UnhandledException({
    param($dispatcher, $eventArgs)
    Write-BridgeEvent 'app.dispatcher' 'unhandled-error' -Failure $eventArgs.Exception
})
$fontBase = [uri] ((Join-Path $PSScriptRoot 'Fonts') + '\')
$window.FontFamily = [Windows.Media.FontFamily]::new($fontBase, './#Radio Canada Big')
$window.Resources['HeadingFont'] = [Windows.Media.FontFamily]::new($fontBase, './#Red Hat Text')
$window.Resources['MonoFont'] = [Windows.Media.FontFamily]::new($fontBase, './#Spline Sans Mono')
foreach ($name in 'Claude','Codex','Gemini','GeminiFamily','GeminiEffort','GeminiActive','Qwen','QwenActive','DeepSeek','DeepSeekActive','DeepSeekEffort','Empty','Timeline','Messages','Draft','DraftHint','Send','StatusLine','CompactProgress','RoomTokenUsage','Sections','RoomTab','WorkspaceTab',
    'ChooseRoomFolder','OpenSettings','ReloadApp','LanguagePicker','RoomFolderPath','ProjectMode','IsolatedWorktrees','NativeTools','PermissionProfile','ReplyRounds','DelegationEnabled','ClaudeEffort','CodexEffort','ClaudeActive','CodexActive','ComposerFrame','AgentActivity','StopDelegation','ConversationPicker','NewConversation','RoomApprovalCards','NativeApprovalCards',
    'SessionSidebar','SessionTree','SessionSearch','NewSubSession','RoomShell','ChatColumn','ParticipantsPopup','ParticipantsMenu','SendOptionsNotice','RoomSettings','NewProject','ContextSidebar','ViewChanges','CloseContext','ContextParticipants','ContextAttachments','ContextFiles','ContextEmpty',
    'ProjectReviewCard','ReviewCardButton','ReviewCardTitle','ReviewCardFiles','ConnectionDiagnostics','OpenBridgeLog','CompactSession','RoomCommandPopup','RoomCommandList','AgentFolder',
    'RoomBody','NativeHistoryPanel','NativeHistoryTitle','NativeHistoryLocation','NativeHistoryStatus','NativeHistoryMessages','BackToRoom','RefreshNativeHistory','NativeSend','NativeDraft','NativeTerminal','NativeCommandPopup','NativeCommandList',
    'AgentModelControls','AgentHarness','AgentModel','AgentEffort','AgentModelHint','InviteRoomParticipants','InviteNativeParticipants','ContinuationSource',
    'SettingsTab','ExtensionSettings','BackFromSettings','ShowSkillSettings','ShowMcpSettings','ShowCredentialSettings','CredentialSettingsSection','PatreonSettings','PatreonCredentialStatus','PatreonTokenInput','SavePatreonToken','ComposioCredentials','MailCredentials','MailCredentialStatus','McpSettingsSection','SkillSettingsSection','McpSettingsRows','SkillSettingsRows','EmptyMcpSettings','ImportMcp','ExtensionActions','SaveExtensions','ResetExtensions','ExtensionStatus','NativeSkillRows','NativeSkillStatus','RefreshSkills','NativeMcpRows','NativeMcpStatus','RefreshNativeMcps','ConnectNativeMcpPanel','ConnectNativeMcp','NativeMcpProvider','NativeMcpName','NativeMcpUrl','BridgeSkillsHeading',
    'ShowCronSettings','CronSettingsSection','CronNew','CronRows','CronEmpty','CronNativeNotice','CronEdit','CronRun','CronPause','CronHistory','CronEditor','CronName','CronPrompt','CronHarness','CronModel','CronEffort','CronTimes','CronDay','CronSave','CronCancel','CronStatus',
    'WorkflowsTab','WorkflowFolder','WorkflowToggle','WorkflowDisabledHint','WorkflowConfiguration','WorkflowPickers','WorkflowDraft','WorkflowContextPanel','WorkflowContext','RunWorkflow','WorkflowRuns','WorkflowPlan','WorkflowPlanRows','AddWorkflowTask','SaveWorkflowPlan','ApproveWorkflowPlan','WorkflowHistory','WorkflowStatus','RoomToWorkflow',
    'AgentConversation','AgentConversationTitle','AgentConversationStatus','AgentConversationProgress','AgentConversationSend','AgentConversationDraft','AgentConversationMessages','BackFromAgent',
    'ClaudeActivity','ClaudeActivityText','ClaudeElapsed','CodexActivity','CodexActivityText','CodexElapsed',
    'GeminiActivity','GeminiActivityText','GeminiElapsed','QwenActivity','QwenActivityText','QwenElapsed','DeepSeekActivity','DeepSeekActivityText','DeepSeekElapsed','AttachFile','DraftFiles','VoiceInput','MicIcon','StopRecordingIcon','ReadReplies') {
    Set-Variable -Name $name -Value $window.FindName($name)
}
$LanguagePicker.SelectedValue = $bridgeLanguage
[void] $Sections.ApplyTemplate()
foreach ($name in 'ToggleSessions','ToggleContext','RoomTitle','ParticipantsButton','MinimizeRoom','MoveRoomToPrimary') {
    Set-Variable -Name $name -Value $Sections.Template.FindName($name, $Sections)
}
function New-BridgeAgentButton([string] $Label) {
    $button = [Windows.Controls.Button]::new()
    $button.Style = $window.FindResource('SecondaryButton')
    $button.Content = Get-BridgeText $Label
    $button.Padding = '0,2'
    $button.BorderThickness = '0'
    $button.Background = [Windows.Media.Brushes]::Transparent
    return $button
}

$MailAccounts = New-BridgeAgentButton 'Contas de e-mail'
$roomView = $RoomTab.Content
$state = @{ History = @(); Round = $null; Notice = ''; Revision = $null; Workspace = $workspaceRoot
    HistoryPath = $null; Drafts = @{}; Catalog = $null; Models = @{}; Reload = $null; RestoreEfforts = $null
    CatalogLoaded = $false; ConversationId = $null; ConversationBase = $null; LegacyModels = $null
    Attachments = @(); AttachmentJob = $null; DiagnosticJob = $null; CompactJob = $null; LastDispatch = $null
    Recording = $null; Speech = $null; SpeechVoices = @{} }
. (Join-Path $PSScriptRoot 'Room Commands.ps1')
$agentDrafts = @{}
$bridgeAgents = [ordered] @{}
$effortLabels = @{ off = (Get-BridgeText 'Sem esforço'); none = (Get-BridgeText 'Sem esforço'); minimal = (Get-BridgeText 'Mínimo'); low = (Get-BridgeText 'Baixo'); medium = (Get-BridgeText 'Médio'); high = (Get-BridgeText 'Alto')
    xhigh = (Get-BridgeText 'Muito alto'); max = (Get-BridgeText 'Máximo'); ultra = 'Ultra' }
$activityViews = @{
    claude = @{ Panel = $ClaudeActivity; Text = $ClaudeActivityText; Elapsed = $ClaudeElapsed }
    codex = @{ Panel = $CodexActivity; Text = $CodexActivityText; Elapsed = $CodexElapsed }
    gemini = @{ Panel = $GeminiActivity; Text = $GeminiActivityText; Elapsed = $GeminiElapsed }
    qwen = @{ Panel = $QwenActivity; Text = $QwenActivityText; Elapsed = $QwenElapsed }
    deepseek = @{ Panel = $DeepSeekActivity; Text = $DeepSeekActivityText; Elapsed = $DeepSeekElapsed }
}

function Get-RoomHistoryPath([string] $Folder) {
    if ($TestMessage -or $Preview) {
        if ($TestWorkspace) { return (Join-Path $Folder '.concord-room-verification.json') }
        return (Join-Path $directory 'verification-room.json')
    }
    if ($Folder -ieq $demoRoot) { return (Join-Path $directory 'sala.json') }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $bytes = $sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Folder.ToLowerInvariant())) }
    finally { $sha.Dispose() }
    $key = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
    return (Join-Path $directory "sala-$key.json")
}

$state.HistoryPath = Get-RoomHistoryPath $state.Workspace

function Load-History {
    $historyPath = $state.HistoryPath
    if (![IO.File]::Exists($historyPath)) { $state.History = @(); return }
    $text = [IO.File]::ReadAllText($historyPath, [Text.Encoding]::UTF8)
    if ($text -ceq $state.Revision) { return }
    $state.History = @((ConvertFrom-Json -InputObject $text) | Where-Object { $_.role })
    $state.Revision = $text
}

function Refresh-Room {
    $colors = @{ delegation = '#ACC6FF'; user = '#E1E2EA'; 'mail-query' = '#E1E2EA'; mail = '#A6DDBA'; 'web-query' = '#E1E2EA'; 'web-result' = '#9DDCEF'; 'review-request' = '#E1E2EA'; claude = '#E8B4F1'; codex = '#ACC6FF'; gemini = '#A6DDBA'; qwen = '#F0C48C'; deepseek = '#9DDCEF' }
    $rows = foreach ($message in $state.History) {
        [pscustomobject] @{
            Label = if ($message.role -in 'user','mail-query','web-query') { Get-BridgeText 'Você' }
                elseif ($message.role -eq 'mail') { Get-BridgeText 'E-mail' } else { $message.label }
            Content = $message.content
            Files = if ($message.attachments.Count) { (Get-BridgeText 'Anexos · ') + ($message.attachments.name -join ' · ') } else { '' }
            Time = ([DateTimeOffset] $message.time).LocalDateTime.ToString('dd/MM HH:mm')
            Color = $colors[$message.role]
            Role = $message.role
            Message = $message
            HasTurnChanges = [bool] $message.turnChanges
            HasChild = [bool] $message.childRoom
            CanReview = $message.role -in 'claude','codex','gemini','qwen','deepseek' -and [bool] $message.content
        }
    }
    $Messages.ItemsSource = [object[]] @($rows | Where-Object { $_ })
    $files = @($state.History | Select-Object -Last 60 | ForEach-Object { $_.attachments } |
        Where-Object { $_.name } | ForEach-Object { $_.name } | Select-Object -Unique -Last 8)
    $ContextFiles.ItemsSource = $files
    $ContextEmpty.Visibility = if ($files.Count) { 'Collapsed' } else { 'Visible' }
    $Empty.Visibility = if ($state.History.Count) { 'Collapsed' } else { 'Visible' }
    $Timeline.UpdateLayout()
    $Timeline.ScrollToEnd()
}

function Add-Message($Role, $Label, $Content, $Attachments = @(), $TurnChanges, [string] $ChildRoom) {
    $historyPath = $state.HistoryPath
    $message = [pscustomobject] @{ role = $Role; label = $Label; content = $Content; time = [DateTimeOffset]::UtcNow.ToString('o') }
    if ($Attachments.Count) { $message | Add-Member -NotePropertyName attachments -NotePropertyValue @($Attachments) }
    if ($ChildRoom) { $message | Add-Member -NotePropertyName childRoom -NotePropertyValue $ChildRoom }
    if ($TurnChanges) { $message | Add-Member -NotePropertyName turnChanges -NotePropertyValue $TurnChanges }
    $next = @($state.History) + @($message)
    $json = ConvertTo-Json -InputObject $next -Depth 6
    $tempPath = $historyPath + '.tmp'
    [IO.File]::WriteAllText($tempPath, $json, [Text.UTF8Encoding]::new($false))
    if ([IO.File]::Exists($historyPath)) { [IO.File]::Replace($tempPath, $historyPath, [NullString]::Value) }
    else { [IO.File]::Move($tempPath, $historyPath) }
    $state.History = $next
    $state.Revision = $json
    if ($state.ConversationId -and $window.WindowState -ne 'Minimized' -and $Sections.SelectedItem -eq $RoomTab) {
        $id = $state.ConversationId
        $null = Set-SessionSeen (Get-BridgeSessionKey $id) (Get-BridgeSessionUpdated $id)
    }
    Refresh-Room
}

function Update-AgentActivity {
    $round = $state.Round
    $StopDelegation.Visibility = if ($round -and $round.Delegation -and $round.Pending.Count) { 'Visible' } else { 'Collapsed' }
    $StopDelegation.IsEnabled = !$round -or !$round.Cancelled
    $AgentActivity.Visibility = if ($round -and $round.Pending.Count) { 'Visible' } else { 'Collapsed' }
    foreach ($agent in $activityViews.Keys) {
        $view = $activityViews[$agent]
        $pending = if ($round) { $round.Pending[$agent] }
        $view.Panel.Visibility = if ($pending) { 'Visible' } else { 'Collapsed' }
        if (!$pending) { continue }
        $view.Text.Text = if ($round.Review) { Get-BridgeText 'Preparando a segunda opinião…' }
        elseif ($agent -in 'gemini','qwen','deepseek' -and $round.ProjectMode) { (Get-BridgeText 'Consultando o projeto…') }
        elseif ($round.Phase -eq 1) {
            if ($round.PermissionProfile -eq 'read-only') { (Get-BridgeText 'Consultando o projeto…') }
            elseif ($round.ProjectMode -and ($round.NativeTools -or $round.Solo -or $agent -eq 'claude')) { (Get-BridgeText 'Trabalhando no projeto…') }
            elseif ($round.ProjectMode) { (Get-BridgeText 'Analisando o projeto…') }
            else { (Get-BridgeText 'Preparando a resposta…') }
        } elseif ($round.ProjectMode -and ($round.NativeTools -or $agent -eq 'codex')) {
            (Get-BridgeText 'Respondendo ao colega e trabalhando no projeto…')
        } else { (Get-BridgeText 'Respondendo ao colega…') }
        $elapsed = $pending.Clock.Elapsed
        $view.Elapsed.Text = '{0:D2}:{1:D2}' -f [int] [Math]::Floor($elapsed.TotalMinutes), $elapsed.Seconds
    }
}

function Test-RoomSlashCommand([string] $Text) {
    return ($Text.Trim() -match '^/(?:$|[a-z][a-z0-9-]*(?:\s|$))')
}

function Update-SpecialistActivity {
    $agent = $state.AgentView
    $active = $agent -and (
        $state.WebJob.Agent -eq $agent -or
        ($agent -eq 'email' -and ($state.MailJob.FromAgent -or $state.MailJob.Mode -eq 'connect')) -or
        ($agent -eq 'discord-review' -and ($jobAgents.Discord.Action -eq 'review' -or ($patreon.Job -and !$patreon.Job.Quiet))) -or
        ($agent -eq 'mail-watch' -and $jobAgents.MailProcess)
    )
    $AgentConversationProgress.Visibility = if ($active) { 'Visible' } else { 'Collapsed' }
    if ($active) {
        $dot = [int] ([Math]::Floor([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() / 230) % 3)
        for ($i = 0; $i -lt $AgentConversationProgress.Children.Count; $i++) {
            $AgentConversationProgress.Children[$i].Opacity = if ($i -eq $dot) { 1.0 } else { 0.3 }
        }
    }
}

function Show-Status {
    $idle = !$state.Workflow -and !$state.Round -and !$state.Reload -and !$state.AttachmentJob -and !$state.CompactJob -and !$state.Recording -and !$state.NativeTurn -and !$state.SessionManagement -and !$state.MailJob -and !$state.WebJob
    $modelsReady = $idle -and !$state.RestoreEfforts -and !$state.LegacyModels
    $Messages.Tag = $modelsReady
    if ($workflowSteps) { Update-WorkflowControls $idle }
    $ExtensionSettings.IsEnabled = $idle
    if ($extensionEditor.Job) { $NativeSkillRows.IsEnabled = $RefreshSkills.IsEnabled = $false }
    $claudeOn = [bool] $ClaudeActive.IsChecked
    $codexOn = [bool] $CodexActive.IsChecked
    $geminiOn = [bool] $GeminiActive.IsChecked
    $qwenOn = [bool] $QwenActive.IsChecked
    $deepSeekOn = [bool] $DeepSeekActive.IsChecked
    $recipients = @(
        if ($claudeOn) { 'Claude Code' }
        if ($codexOn) { 'Codex' }
        if ($geminiOn) { 'Gemini' }
        if ($qwenOn) { 'Qwen Code' }
        if ($deepSeekOn) { 'DeepSeek' }
    )
    $count = $recipients.Count
    $recipient = $recipients | Select-Object -First 1
    $ClaudeActive.IsEnabled = $CodexActive.IsEnabled = $idle
    $canConfigureDelegates = $idle -and $count -eq 1 -and $DelegationEnabled.IsChecked
    $Claude.IsEnabled = $modelsReady -and ($claudeOn -or $canConfigureDelegates)
    $Codex.IsEnabled = $modelsReady -and ($codexOn -or $canConfigureDelegates)
    $GeminiActive.IsEnabled = $idle
    $Gemini.IsEnabled = $GeminiFamily.IsEnabled = $modelsReady -and ($geminiOn -or $canConfigureDelegates)
    $GeminiEffort.IsEnabled = $GeminiFamily.IsEnabled -and $GeminiEffort.Items.Count -gt 1
    $QwenActive.IsEnabled = $idle
    $Qwen.IsEnabled = $modelsReady -and ($qwenOn -or $canConfigureDelegates)
    $DeepSeekActive.IsEnabled = $idle
    $DeepSeek.IsEnabled = $modelsReady -and ($deepSeekOn -or $canConfigureDelegates)
    $DeepSeekEffort.IsEnabled = $DeepSeek.IsEnabled -and $DeepSeekEffort.Items.Count -gt 1
    $ProjectMode.IsEnabled = $idle
    $IsolatedWorktrees.IsEnabled = $idle -and [bool] $ProjectMode.IsChecked
    $PermissionProfile.IsEnabled = $idle
    $NativeTools.Visibility = if ($PermissionProfile.SelectedValue -eq 'default') { 'Visible' } else { 'Collapsed' }
    $NativeTools.IsEnabled = $idle -and [bool] $ProjectMode.IsChecked
    $ReplyRounds.IsEnabled = $idle -and $count -gt 1
    $DelegationEnabled.IsEnabled = $idle -and $count -eq 1
    $ClaudeEffort.IsEnabled = $Claude.IsEnabled -and $ClaudeEffort.Items.Count -gt 1
    $CodexEffort.IsEnabled = $Codex.IsEnabled -and $CodexEffort.Items.Count -gt 1
    $NewProject.IsEnabled = $ChooseRoomFolder.IsEnabled = $idle -and (!$dashboardState -or !$dashboardState.Job)
    $ReloadApp.IsEnabled = $modelsReady -and !$state.DiagnosticJob -and !$extensionEditor.Job -and !$jobAgents.Discord -and !$patreon.Job -and !$patreon.Choosing
    $LanguagePicker.IsEnabled = $ReloadApp.IsEnabled -and !$dashboardState.Job
    $ConnectionDiagnostics.IsEnabled = !$state.DiagnosticJob -and !$state.Reload
    $ConnectionDiagnostics.Content = if ($state.DiagnosticJob) { (Get-BridgeText 'Verificando conexão…') } else { (Get-BridgeText 'Diagnóstico de conexão') }
    $CompactSession.IsEnabled = $idle -and !$state.AgentView -and [bool] $state.ConversationId -and
        (Test-RoomCommandAvailable $roomSlashCommands['compact'] @(Get-RoomParticipants))
    $ConversationPicker.IsEnabled = $NewConversation.IsEnabled = $idle -and (!$dashboardState -or !$dashboardState.Job)
    $WorkspaceTab.IsEnabled = !$state.Reload
    $Draft.IsReadOnly = [bool] $state.Reload
    $RoomFolderPath.Text = Split-Path -Leaf $state.Workspace
    if (!$RoomFolderPath.Text) { $RoomFolderPath.Text = $state.Workspace }
    $RoomFolderPath.ToolTip = $state.Workspace
    $roomControls = !$state.AgentView -and !$state.NativeHistory -and $Sections.SelectedItem -eq $RoomTab
    $ContextAttachments.Visibility = $CompactSession.Visibility = $ContextParticipants.Visibility = if ($state.AgentView) { 'Collapsed' } else { 'Visible' }
    $NewSubSession.IsEnabled = $roomControls -and $ConversationPicker.IsEnabled
    $ParticipantsButton.Visibility = $RoomSettings.Visibility = if ($roomControls) { 'Visible' } else { 'Collapsed' }
    if (!$roomControls) { $ParticipantsPopup.IsOpen = $false }
    $InviteRoomParticipants.IsEnabled = $idle -and $roomControls -and [bool] $state.ConversationId
    $InviteNativeParticipants.IsEnabled = $idle -and [bool] $state.NativeHistoryPayload
    $ContinuationSource.Visibility = if ($roomControls -and $state.Continuation) { 'Visible' } else { 'Collapsed' }
    $ContinuationSource.Text = if ($state.Continuation) {
        Get-BridgeText 'Continuação de {0} · {1}' @($state.Continuation.provider, $state.Continuation.title)
    } else { '' }
    $ToggleContext.Visibility = if ($Sections.SelectedItem -eq $SettingsTab) { 'Collapsed' } else { 'Visible' }
    $names = $recipients -join ' + '
    $label = if ($count -eq 1) { $recipient }
        elseif ($ChatColumn.ActualWidth -ge 780 -and $count -eq 2) { $names }
        elseif ($count -gt 1) { Get-BridgeText '{0} participantes' @($count) }
        else { Get-BridgeText 'Participantes' }
    $ParticipantsButton.Content = "$label  ▾"
    $DraftHint.Text = if ($count -in 1,2) { Get-BridgeText 'Mensagem para {0}… (Enter para enviar)' @($names) }
        else { Get-BridgeText 'Escreva sua mensagem… (Enter para enviar)' }
    $ParticipantsButton.ToolTip = if ($names) { $names } else { Get-BridgeText 'Quem responde' }
    $notice = @(
        if ($ProjectMode.IsChecked) { Get-BridgeText 'Trabalhar na pasta' }
        if ([int] $ReplyRounds.SelectedValue -gt 0 -and $count -gt 1) { Get-BridgeText '{0} rodadas de réplica' @([int] $ReplyRounds.SelectedValue) }
        if ($DelegationEnabled.IsChecked -and $count -eq 1) { Get-BridgeText 'Permitir delegação' }
    )
    $SendOptionsNotice.Text = $notice -join ' · '
    $SendOptionsNotice.Visibility = if ($notice.Count) { 'Visible' } else { 'Collapsed' }
    foreach ($picker in $ClaudeEffort,$CodexEffort,$DeepSeekEffort) {
        $picker.Visibility = if ($picker.Items.Count -gt 1) { 'Visible' } else { 'Hidden' }
    }
    $RoomTitle.Text = if ($Sections.SelectedItem -eq $SettingsTab) { 'Harness Bridge' }
        elseif ($state.AgentView) { $AgentConversationTitle.Text }
        elseif ($ConversationPicker.SelectedItem) { $ConversationPicker.SelectedItem.Content }
        else { Get-BridgeText 'Sala de conversa' }
    $ContextParticipants.Text = if ($count -gt 1) { (Get-BridgeText '●  {0} participantes selecionados' @($count)) } elseif ($recipient) { (Get-BridgeText '●  {0} selecionado' @($recipient)) } else { (Get-BridgeText 'Nenhum participante selecionado') }
    $slashCommand = Test-RoomSlashCommand $Draft.Text
    $mailCommand = $Draft.Text.Trim() -match '^/email(?:\s|$)'
    $webCommand = $Draft.Text.Trim() -match '^/web(?:\s|$)'
    $mailSignIn = $state.MailJob.Mode -eq 'connect'
    $patreonBusy = $patreon.Job -and !$patreon.Job.Quiet
    $agentIdle = $idle -and !$jobAgents.Discord -and !$patreonBusy -and !$patreon.Choosing
    $PatreonSettings.IsEnabled = !$patreon.Job -and !$patreon.Choosing -and !$jobAgents.Discord
    $SavePatreonToken.IsEnabled = $PatreonTokenInput.IsEnabled = $PatreonSettings.IsEnabled -and !$state.WebJob
    $PatreonCredentialStatus.Text = if ($patreon.Notice -and $patreon.Notice -ne (Get-BridgeText 'Conecte o Patreon em Configurações → Credenciais.')) { $patreon.Notice }
        elseif ($patreon.Pending) { Get-BridgeText 'Token do Patreon salvo. Em Configurações → Credenciais, escolha Verificar token salvo.' }
        elseif ($patreon.SetupNotice) { $patreon.SetupNotice }
        elseif ($patreonPath -and [IO.File]::Exists($patreonPath)) { Get-BridgeText 'Campanha do Patreon conectada.' }
        else { Get-BridgeText 'Nenhuma campanha conectada.' }
    $MailCredentialStatus.Text = if ($state.MailJob.Settings) { [string] $state.Notice } else { [string] $state.MailCredentialNotice }
    foreach ($agent in $bridgeAgents.Values) {
        $agent.OpenButton.IsEnabled = $agent.Plus.IsEnabled = $agentIdle
        foreach ($session in $agent.Sessions.Values) { $session.Node.IsEnabled = $agentIdle }
    }
    $AgentConversationSend.IsEnabled = $agentIdle -and !$state.AgentHistoryError -and [bool] $AgentConversationDraft.Text.Trim()
    $AgentConversationDraft.IsReadOnly = !$agentIdle
    $AgentModelControls.IsEnabled = $agentIdle
    $BackFromAgent.IsEnabled = $agentIdle
    Update-SpecialistActivity
    $AgentConversationStatus.Text = if ($state.AgentHistoryError) { $state.AgentHistoryError }
        elseif ($state.AgentView) { & $bridgeAgents[$state.AgentView].Status }
    $MailAccounts.IsEnabled = $idle -or $mailSignIn
    $MailAccounts.Content = if ($mailSignIn) { Get-BridgeText 'Cancelar login' } else { Get-BridgeText 'Contas de e-mail' }
    $MailAccounts.ToolTip = if ($mailSignIn) { $MailAccounts.Content }
        else { Get-BridgeText 'Conecte uma conta por provedor. Para buscar na sala, envie /email assunto.' }
    $Send.ToolTip = if ($mailCommand) { Get-BridgeText 'Pesquisar e-mails' }
        elseif ($webCommand) { Get-BridgeText 'Pesquisa Web' }
        elseif ($slashCommand) { Get-BridgeText 'Executar comando' }
        elseif ($count -gt 1) { (Get-BridgeText 'Enviar a {0} participantes' @($count)) }
        elseif ($recipient) { (Get-BridgeText 'Enviar a {0}' @($recipient)) }
        else { (Get-BridgeText 'Enviar') }
    [Windows.Automation.AutomationProperties]::SetName($Send, $Send.ToolTip)
    $AttachFile.IsEnabled = $modelsReady -and $state.Attachments.Count -lt 4
    $VoiceInput.IsEnabled = $modelsReady -or [bool] $state.Recording
    $MicIcon.Visibility = if ($state.Recording) { 'Collapsed' } else { 'Visible' }
    $StopRecordingIcon.Visibility = if ($state.Recording) { 'Visible' } else { 'Collapsed' }
    $VoiceInput.ToolTip = if ($state.Recording) { (Get-BridgeText 'Parar gravação') } else { (Get-BridgeText 'Gravar com o microfone') }
    [Windows.Automation.AutomationProperties]::SetName($VoiceInput, $VoiceInput.ToolTip)
    $ReadReplies.IsEnabled = !$state.Recording
    $DraftFiles.IsEnabled = $modelsReady
    $Send.IsEnabled = if ($slashCommand) { $idle -and [bool] $state.ConversationId }
        else { $modelsReady -and $recipient -and ([bool] $Draft.Text.Trim() -or $state.Attachments.Count) }
    $CompactProgress.Visibility = if ($state.CompactJob) { 'Visible' } else { 'Collapsed' }
    $StatusLine.Text = if ($state.Recording) { (Get-BridgeText 'Gravando… Clique no quadrado para transcrever ou pressione Esc para descartar.') }
        elseif ($state.AttachmentJob.VoicePath) { (Get-BridgeText 'Transcrevendo neste computador…') }
        elseif ($state.AttachmentJob) { (Get-BridgeText 'Preparando os anexos neste computador…') }
        elseif ($state.CompactJob) { (Get-BridgeText 'Compactando o contexto dos participantes…') }
        elseif ($state.Workflow) { $WorkflowStatus.Text }
        elseif ($state.Notice) { $state.Notice }
        elseif ($state.RestoreEfforts -or $state.LegacyModels) { (Get-BridgeText 'Restaurando os modelos e níveis de esforço…') }
        elseif (!$idle) { (Get-BridgeText 'As respostas aparecem conforme ficam prontas.') }
        elseif (!$recipient) { (Get-BridgeText 'Marque pelo menos um participante para enviar.') }
        elseif ($ProjectMode.IsChecked -and ($geminiOn -or $qwenOn -or $deepSeekOn)) {
            $readers = @($recipients | Where-Object { $_ -in 'Gemini','Qwen Code','DeepSeek' }) -join ', '
            (Get-BridgeText 'Modo de consulta para {0}.' @($readers))
        }
        elseif ($ProjectMode.IsChecked -and $PermissionProfile.SelectedValue -eq 'harness') { (Get-BridgeText 'Cada agente usa as permissões do próprio harness. Se ele pedir autorização, o pedido aparece aqui.') }
        elseif ($ProjectMode.IsChecked -and $PermissionProfile.SelectedValue -eq 'read-only') { (Get-BridgeText 'Os participantes podem consultar o projeto. Edições e escalonamentos ficam bloqueados.') }
        elseif ($ProjectMode.IsChecked -and $PermissionProfile.SelectedValue -eq 'review') { (Get-BridgeText 'Ferramentas nativas. Os pedidos de autorização aparecem na sala.') }
        elseif ($ProjectMode.IsChecked -and $PermissionProfile.SelectedValue -eq 'workspace') { (Get-BridgeText 'Ferramentas nativas com edição na pasta. Pedidos adicionais aparecem na sala.') }
        elseif ($ProjectMode.IsChecked -and $NativeTools.IsChecked) { (Get-BridgeText 'Ferramentas nativas habilitadas. Pedidos de autorização aparecem na sala.') }
        elseif ($count -eq 1 -and $ProjectMode.IsChecked) { (Get-BridgeText '{0} pode trabalhar nos arquivos nesta rodada.' @($recipient)) }
        elseif ($count -eq 1) { (Get-BridgeText 'Só {0} responde nesta rodada.' @($recipient)) }
        elseif ([int] $ReplyRounds.SelectedValue -gt 0) { Get-BridgeText 'Até {0} chamadas, com {1} rodadas de réplica.' @(($count * (1 + [int] $ReplyRounds.SelectedValue)), [int] $ReplyRounds.SelectedValue) }
        elseif ($ProjectMode.IsChecked) { (Get-BridgeText 'Uma chamada por agente. Claude pode editar e Codex analisa os arquivos.') }
        else { (Get-BridgeText 'Uma chamada por agente. As respostas chegam em paralelo.') }
    Update-AgentActivity
    Update-RoomCommandMenu
    if ($state.ConversationId) { Update-RoomTokenUsage }
}

function Select-RoomWorkspaceFolder([bool] $New) {
    $picker = [Windows.Forms.FolderBrowserDialog]::new()
    try {
        $picker.Description = if ($New) { (Get-BridgeText 'Escolha ou crie uma pasta para o novo projeto.') }
            else { (Get-BridgeText 'Escolha a pasta do projeto que deseja abrir.') }
        $parent = Split-Path -Parent $state.Workspace
        $picker.SelectedPath = if ($New -and $parent) { $parent } else { $state.Workspace }
        if ($picker.ShowDialog() -eq 'OK') { return $picker.SelectedPath }
    } finally { $picker.Dispose() }
}

function Choose-RoomWorkspace([switch] $New, [string] $FolderPath) {
    if ($state.Workflow -or $state.Round -or $state.AttachmentJob -or $state.Reload -or $state.CompactJob -or $state.NativeTurn -or $dashboardState.Job) { return }
    try {
        $selectedFolder = if ($FolderPath) { $FolderPath } else { Select-RoomWorkspaceFolder ([bool] $New) }
        if (!$selectedFolder) { return }
        $folder = (Resolve-Path -LiteralPath $selectedFolder).Path
        if ($folder -ieq $state.Workspace) { return }
        Save-ConversationPreferences
        [IO.File]::WriteAllText($projectPreference, $folder, [Text.Encoding]::UTF8)
        $state.Workspace = $folder
        $ProjectReviewCard.Visibility = 'Collapsed'
        Load-ConversationList
        if ($New) { $Sections.SelectedItem = $RoomTab }
        Reset-WorkspaceView $folder
        if ($Sections.SelectedItem -eq $WorkflowsTab) { Open-WorkflowProject }
    } catch { $state.Notice = (Get-BridgeText 'Não foi possível abrir a pasta: {0}' @(($_.Exception.Message))) }
    Show-Status
}

function Start-RoomCall($Request, [string] $Script = $runner) {
    $payload = ConvertTo-Json -InputObject $Request -Depth 7 -Compress
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $node
    $start.Arguments = '"' + $Script + '"'
    $start.WorkingDirectory = $directory
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardInput = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($start)
    $streaming = $Request.action -in 'native-send','native-terminal' -or
        (!$Request.action -and ($Request.delegation -or ($Request.agent -in 'claude','codex' -and $Request.projectMode -and $Request.nativeTools)))
    $output = if ($streaming) { $process.StandardOutput.ReadLineAsync() } else { $process.StandardOutput.ReadToEndAsync() }
    $call = @{ Process = $process; Output = $output; Streaming = $streaming }
    $bytes = [Text.Encoding]::UTF8.GetBytes($payload + [Environment]::NewLine)
    try {
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.BaseStream.Flush()
    } finally { if (!$streaming) { $process.StandardInput.Close() } }
    return $call
}

function Refresh-Attachments {
    $DraftFiles.Children.Clear()
    $DraftFiles.Visibility = if ($state.Attachments.Count) { 'Visible' } else { 'Collapsed' }
    foreach ($attachment in $state.Attachments) {
        $chip = [Windows.Controls.Button]::new()
        $chip.Style = $window.FindResource('SecondaryButton')
        $label = [Windows.Controls.TextBlock]::new()
        $label.Text = "$($attachment.name)  ×"
        $label.TextTrimming = 'CharacterEllipsis'
        $label.MaxWidth = 145
        $label.FontFamily = $window.Resources['MonoFont']
        $chip.Content = $label
        $chip.Margin = '0,0,4,3'
        $chip.Padding = '8,4'
        $chip.Tag = $attachment.id
        $chip.ToolTip = "Remover $($attachment.name)"
        [Windows.Automation.AutomationProperties]::SetName($chip, $chip.ToolTip)
        $chip.Add_Click({
            $state.Attachments = @($state.Attachments | Where-Object id -ne $this.Tag)
            $state.Notice = ''
            Save-AttachmentDraft
        })
        [void] $DraftFiles.Children.Add($chip)
    }
}

function Save-AttachmentDraft {
    try { Save-ConversationPreferences }
    catch { $state.Notice = (Get-BridgeText 'Não foi possível salvar o rascunho. {0}' @(($_.Exception.Message))) }
    Refresh-Attachments
    Show-Status
}

function Receive-Attachments {
    $job = $state.AttachmentJob
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $state.AttachmentJob = $null
    try {
        $result = ConvertFrom-Json -InputObject $job.Output.Result
        if ($result.error) { throw $result.error }
        if ($job.VoicePath) {
            if (!$result.text) { throw (Get-BridgeText 'A gravação não tem fala que possa ser transcrita.') }
            $Draft.Text = ($Draft.Text.TrimEnd() + ' ' + $result.text).TrimStart()
            $Draft.CaretIndex = $Draft.Text.Length
            [void] $Draft.Focus()
            Save-ConversationPreferences
            $state.Notice = (Get-BridgeText 'Transcrição no rascunho. Revise e envie quando quiser.')
        } else {
            if (!$result.attachments) { throw (Get-BridgeText 'A preparação terminou sem anexos.') }
            $state.Attachments = @($state.Attachments) + @($result.attachments)
            $state.Notice = (Get-BridgeText 'Anexos prontos para enviar.')
            Save-AttachmentDraft
        }
    } catch { $state.Notice = $_.Exception.Message }
    finally {
        $job.Process.Dispose()
        if ($job.VoicePath) { [IO.File]::Delete($job.VoicePath) }
        Show-Status
    }
}

function Get-ModelId($Picker) {
    $value = $Picker.Text.Trim()
    foreach ($item in $Picker.Items) {
        if ($item.Content -eq $value) { return [string] $item.Tag }
    }
    return $value
}

function Start-AppReload([string] $Language) {
    if (!$ReloadApp.IsEnabled -or $dashboardState.Job) { return }
    Save-ConversationPreferences
    $state.Drafts[$state.Workspace] = $Draft.Text
    if ($state.AgentView) { $agentDrafts["$($state.AgentView)/$($state.AgentSession)"] = $AgentConversationDraft.Text }
    $preferences = @{
        workspace = $state.Workspace; conversationId = $state.ConversationId; projectMode = [bool] $ProjectMode.IsChecked
        nativeTools = [bool] $NativeTools.IsChecked; drafts = $state.Drafts
        claudeModel = Get-ModelId $Claude; codexModel = Get-ModelId $Codex
        claudeEffort = $ClaudeEffort.SelectedValue; codexEffort = $CodexEffort.SelectedValue
        agentView = $state.AgentView; agentSession = $state.AgentSession; agentDrafts = $agentDrafts
    }
    if ($Language -cin 'en','pt') {
        $preferences.language = $Language
        $preferences.claudeActive = [bool] $ClaudeActive.IsChecked
        $preferences.codexActive = [bool] $CodexActive.IsChecked
        $preferences.replyRounds = [int] $ReplyRounds.SelectedValue
        $preferences.delegationEnabled = [bool] $DelegationEnabled.IsChecked
        if ($state.NativeHistory) { $nativeDrafts[$state.NativeHistory.Id] = $NativeDraft.Text }
        $preferences.nativeSession = $state.NativeHistory
        $preferences.nativeDrafts = $nativeDrafts
    }
    $id = [Guid]::NewGuid().ToString('N')
    $file = Join-Path $directory "reload-$id.json"
    try {
        [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $preferences -Depth 4), [Text.UTF8Encoding]::new($false))
        $arguments = '-NoProfile -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -ReloadId ' + $id
        $process = Start-Process powershell.exe -ArgumentList $arguments -WindowStyle Hidden -PassThru
        $state.Reload = @{ Process = $process; File = $file; Clock = [Diagnostics.Stopwatch]::StartNew() }
        $state.Notice = (Get-BridgeText 'Recarregando o app…')
    } catch {
        [IO.File]::Delete($file)
        $state.Notice = (Get-BridgeText 'Não foi possível recarregar o app. {0}' @(($_.Exception.Message)))
    }
    Show-Status
}

function Complete-AppReload {
    $reload = $state.Reload
    if (!$reload) { return }
    if (!$reload.Process.HasExited -and ![IO.File]::Exists($reload.File)) {
        $reload.Process.Dispose()
        $state.Reload = $null
        $window.Close()
        return
    }
    if (!$reload.Process.HasExited -and $reload.Clock.Elapsed.TotalSeconds -lt 20) { return }
    if (!$reload.Process.HasExited) { $reload.Process.Kill() }
    $reload.Process.Dispose()
    [IO.File]::Delete($reload.File)
    $state.Reload = $null
    $LanguagePicker.SelectedValue = $bridgeLanguage
    $state.Notice = (Get-BridgeText 'A nova janela não abriu. Seu rascunho continua aqui.')
    Show-Status
}

function Update-EffortPicker($Agent, $ModelPicker, $EffortPicker) {
    $modelId = Get-ModelId $ModelPicker
    $model = $state.Models[$Agent] | Where-Object { $_.id -eq $modelId -or $_.resolvedId -eq $modelId } | Select-Object -First 1
    $levels = @($model.efforts | Where-Object { $_ } | Select-Object -Unique)
    if ($EffortPicker.Items.Count -and $EffortPicker.Tag -eq ($levels -join ',')) { return }
    $previous = $EffortPicker.SelectedValue
    $EffortPicker.Tag = $levels -join ','
    $EffortPicker.Items.Clear()
    $defaultItem = [Windows.Controls.ComboBoxItem]::new()
    $defaultItem.Content = (Get-BridgeText 'Padrão')
    $null = $EffortPicker.Items.Add($defaultItem)
    foreach ($level in $levels) {
        $item = [Windows.Controls.ComboBoxItem]::new()
        $item.Content = if ($effortLabels.ContainsKey($level)) { $effortLabels[$level] } else { $level }
        $item.Tag = $level
        $null = $EffortPicker.Items.Add($item)
    }
    if ($previous -and $levels -contains $previous) { $EffortPicker.SelectedValue = $previous }
    else { $EffortPicker.SelectedIndex = 0 }
    $EffortPicker.ToolTip = if ($levels.Count) { (Get-BridgeText 'Padrão usa o esforço escolhido pela ferramenta para este modelo.') }
        else { (Get-BridgeText 'O catálogo não informou níveis para este modelo. A ferramenta decide o esforço.') }
    Show-Status
}

$modelText = [ComponentModel.DependencyPropertyDescriptor]::FromProperty([Windows.Controls.ComboBox]::TextProperty, [Windows.Controls.ComboBox])
$modelText.AddValueChanged($Claude, [EventHandler] {
    Update-EffortPicker 'claude' $Claude $ClaudeEffort
})
$modelText.AddValueChanged($Codex, [EventHandler] {
    Update-EffortPicker 'codex' $Codex $CodexEffort
})
$modelText.AddValueChanged($DeepSeek, [EventHandler] {
    Update-EffortPicker 'deepseek' $DeepSeek $DeepSeekEffort
})
$state.Models.deepseek = @(
    @{ id = 'deepseek-v4-pro'; efforts = @('off','low','high','max') }
    @{ id = 'deepseek-flash'; efforts = @('off','low','high','max') }
)
Update-EffortPicker 'claude' $Claude $ClaudeEffort
Update-EffortPicker 'codex' $Codex $CodexEffort
Update-EffortPicker 'deepseek' $DeepSeek $DeepSeekEffort

function Receive-ModelCatalog {
    $call = $state.Catalog
    if (!$call -or !$call.Process.HasExited -or !$call.Output.IsCompleted -or $state.Round) { return }
    $state.Catalog = $null
    try { $catalog = (ConvertFrom-Json -InputObject $call.Output.Result).catalog }
    catch { $catalog = $null }
    finally { $call.Process.Dispose() }
    $state.Models.claude = $catalog.claude.models
    $state.Models.codex = $catalog.codex.models
    $state.Models.gemini = @(Get-SpecialistGeminiModels $catalog.gemini.models)
    foreach ($pair in @(@{ Picker = $Claude; Result = $catalog.claude }, @{ Picker = $Codex; Result = $catalog.codex },
                       @{ Picker = $Gemini; Result = $catalog.gemini })) {
        $picker = $pair.Picker
        $models = $pair.Result.models
        if (!$models) {
            $picker.ToolTip = (Get-BridgeText 'Catálogo indisponível. Você pode digitar o identificador do modelo ou reabrir o app para tentar de novo.')
            continue
        }
        $previousId = Get-ModelId $picker
        $picker.Items.Clear()
        $seen = @{}
        foreach ($model in $models) {
            if ($seen.ContainsKey($model.id)) { continue }
            $item = [Windows.Controls.ComboBoxItem]::new()
            $item.Content = [string] $model.name
            $item.Tag = [string] $model.id
            $item.ToolTip = if ($model.id -match '^(claude-)?fable(?:-|$)') {
                (Get-BridgeText '{0} · Pode consumir créditos extras da assinatura, dependendo do plano.' @(($model.id)))
            } else { [string] $model.id }
            $null = $picker.Items.Add($item)
            $seen[$model.id] = $item
        }
        if ($seen.ContainsKey($previousId)) { $picker.SelectedItem = $seen[$previousId] }
        else { $picker.Text = $previousId }
    }
    Update-EffortPicker 'claude' $Claude $ClaudeEffort
    Update-EffortPicker 'codex' $Codex $CodexEffort
    $state.CatalogLoaded = $true
    Restore-ConversationModels
    Sync-GeminiRoomPickers
    if ($state.AgentView) { Sync-AgentModelControls $state.AgentView }
    if ($workflowSteps -and $workflowView.Workspace) {
        Update-WorkflowCatalog $workflowView.PendingChoices
        $workflowView.PendingChoices = $null
        if ($workflowView.PlanWaitingForCatalog) {
            $workflowView.PlanWaitingForCatalog = $false
            $workflowView.PlanId = ''
            Show-WorkflowHistory
        }
    }
    Show-Status
}

function Start-ConversationPhase {
    $round = $state.Round
    $transcript = if ($round.Review) { @{ role = 'user'; content = $round.Review.Context } }
        else { $state.History | Where-Object { $_.role -notin 'mail','mail-query','web-query','web-result','review-request','delegation' } | Select-Object -Last 60 role,label,content,attachments }
    $historyForLookup = if (!$round.Review -and $state.History.Count -gt 12) {
        @($state.History | Where-Object { $_.role -in 'user','claude','codex','gemini','qwen','deepseek' } |
            Select-Object role,label,content)
    }
    $delegation = if ($round.Delegation) {
        $choices = @{}
        foreach ($provider in 'claude','codex','gemini','qwen','deepseek') {
            $choice = $round[$provider]
            $choices[$provider] = @{ model = $choice.Model; effort = $choice.Effort; label = $choice.Label }
        }
        @{ models = $choices; parent = $state.ConversationId }
    }
    foreach ($agent in $round.Agents) {
        $snapshot = $null
        try {
            $clock = [Diagnostics.Stopwatch]::StartNew()
            # A rodada solo do Codex no projeto usa a mesma sessão da passagem com edição.
            $sessionPhase = if ($round.Solo -and $round.ProjectMode -and $agent -eq 'codex') { 2 } else { [Math]::Min(2, $round.Phase) }
            $key = Get-RoomSessionKey $agent $sessionPhase $round[$agent].Model $round[$agent].Effort $round
            $saved = $round.Sessions[$key]
            $recent = if ($saved.id -and $saved.through -le $state.History.Count) {
                @(for ($index = $saved.through; $index -lt $state.History.Count; $index++) {
                    $message = $state.History[$index]
                    if ($index -ne $saved.replyIndex -and $message.role -notin 'mail','mail-query','web-query','web-result','review-request','delegation') {
                        $message | Select-Object role,label,content,attachments
                    }
                })
            }
            $checkout = $round.Worktrees[$agent]
            if ($checkout) {
                try { $snapshot = Start-WorktreeTurnSnapshot $checkout.Folder }
                catch { Write-BridgeEvent 'room.diff' 'snapshot-failed' $agent $_ }
            }
            $call = Start-RoomCall @{ agent = $agent; model = $round[$agent].Model
                directory = $directory; transcript = @($transcript); workspace = if ($round.Worktrees -and $round.Worktrees[$agent]) { $round.Worktrees[$agent].Folder } else { $round.Workspace }
                projectMode = $round.ProjectMode; nativeTools = $round.NativeTools; permissionProfile = $round.PermissionProfile
                extensions = @($round.Extensions)
                delegation = $delegation
                round = $round.Id; phase = $round.Phase; solo = $round.Solo; effort = $round[$agent].Effort
                secondOpinion = [bool] $round.Review; restrictedReview = [bool] $round.Review.Restricted
                remember = [bool] $round.SessionPath; session = $saved.id; recent = @($recent)
                historyForLookup = @($historyForLookup) }
            $call.TurnSnapshot = $snapshot
            $call.Clock = $clock
            $call.SessionKey = $key
            $call.Through = $state.History.Count
            $call.Trace = [pscustomobject] @{
                Label = $round[$agent].Label; Phase = $round.Phase; Outcome = (Get-BridgeText 'Em andamento'); Attempts = $null
                NativeTools = $round.NativeTools -and $agent -in 'claude','codex'
                PermissionProfile = if ($round.ProjectMode -and $agent -in 'gemini','qwen','deepseek') { (Get-BridgeText 'Consulta') } else { $round.PermissionLabel }
                Inventory = $null
            }
            $round.Dispatch.Add($call.Trace)
            $round.Pending[$agent] = $call
        } catch {
            Remove-WorktreeTurnSnapshot $snapshot
            Write-BridgeEvent 'room.send' 'start-failed' $agent $_
            $round.Errors.Add("$($round[$agent].Label): $($_.Exception.Message)")
        }
    }
    Show-Status
    $Timeline.ScrollToEnd()
}

function Finish-Round {
    $round = $state.Round
    Complete-BridgeDelegations $round
    $state.Round = $null
    $state.LastDispatch = @{ Entries = $round.Dispatch.ToArray() }
    $round.Lock.Dispose()
    $state.Notice = if ($round.Cancelled) { Get-BridgeText 'Delegação cancelada.' }
        elseif ($round.Errors.Count) { $round.Errors -join ' · ' }
        elseif (!$round.Solo) { (Get-BridgeText 'Os {0} participantes responderam.' @(($round.Agents.Count))) }
        else { (Get-BridgeText '{0} respondeu.' @((($round[$round.Agents[0]].Label -split ' · ')[0]))) }
    if ($round.ProjectMode) {
        Update-ConcordReviewCard
        if (Test-ProjectToolsVisible) { Start-WorkspaceAction snapshot $null Snapshot -Quiet }
    }
    Show-Status
}

function Receive-Participants {
    $round = $state.Round
    if (!$round) { return }
    foreach ($agent in @($round.Pending.Keys)) {
        $item = $round.Pending[$agent]
        try {
            if ($item.Streaming) {
                Read-NativeRoomCall $item $round[$agent].Label
                if ($item.Output -or !$item.Process.HasExited) { continue }
                $result = $item.Result
            } else {
                if (!$item.Process.HasExited -or !$item.Output.IsCompleted) { continue }
                $result = ConvertFrom-Json -InputObject $item.Output.Result
            }
            $round.Pending.Remove($agent)
            $item.Trace.Attempts = $result.attempts
            $item.Trace.Inventory = $result.inventory
            if ($result.error) { throw $result.error }
            if (!$result.reply) { throw (Get-BridgeText 'O agente encerrou sem responder.') }
            $replyLabel = if ($round.Review) { Get-BridgeText 'Segunda opinião · {0}' @($round[$agent].Label) } else { $round[$agent].Label }
            $turnChanges = if ($item.TurnSnapshot) {
                try { Complete-WorktreeTurnSnapshot $item.TurnSnapshot }
                catch { Write-BridgeEvent 'room.diff' 'snapshot-failed' $agent $_ }
            }
            Add-Message $agent $replyLabel $result.reply -TurnChanges $turnChanges
            Read-RoomReply $agent $result.reply
            $item.Trace.Outcome = (Get-BridgeText 'Resposta exibida')
            if ($round.SessionPath -and $result.session) {
                $round.Sessions[$item.SessionKey] = @{ id = $result.session; through = $item.Through; replyIndex = $state.History.Count - 1 }
                if ($result.tokenUsage) { $round.Sessions[$item.SessionKey].tokenUsage = $result.tokenUsage }
                Write-ConversationFile $round.SessionPath (ConvertTo-Json $round.Sessions -Depth 6 -Compress)
            }
        } catch {
            Write-BridgeEvent 'room.reply' 'failed' $agent $_
            $round.Pending.Remove($agent)
            if ($item.Trace.Outcome -eq (Get-BridgeText 'Em andamento')) { $item.Trace.Outcome = (Get-BridgeText 'Falhou') }
            $round.Errors.Add("$($round[$agent].Label): $($_.Exception.Message)")
        } finally {
            if (!$round.Pending.ContainsKey($agent)) {
                Remove-WorktreeTurnSnapshot $item.TurnSnapshot
                if ($item.Streaming) { $item.Process.StandardInput.Close() }
                $item.Process.Dispose()
            }
        }
    }
    if ($round.Pending.Count) {
        Update-AgentActivity
        return
    }
    if ($round.Phase -le $round.ReplyRounds -and !$round.Errors.Count) {
        $round.Phase++
        Start-ConversationPhase
        if ($round.Pending.Count) { return }
    }
    Finish-Round
}

function Test-ProjectToolsVisible {
    return $Sections.SelectedItem -eq $WorkspaceTab
}

$Sections.Add_SelectionChanged({
    if ($_.Source -ne $Sections) { return }
    Show-Status
    if ($Sections.SelectedItem -eq $WorkflowsTab -and $workflowSteps) { Open-WorkflowProject }
    if ((Test-ProjectToolsVisible) -and !$dashboardState.Data) {
        Start-WorkspaceAction snapshot $null Snapshot
    }
})

$ReplyRounds.Add_SelectionChanged({ Show-Status })
$Draft.Add_TextChanged({ Show-Status })
$Draft.Add_GotKeyboardFocus({
    $ComposerFrame.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString('#AEC6FF')
    Update-RoomCommandMenu
})
$Draft.Add_LostKeyboardFocus({
    $ComposerFrame.BorderBrush = [Windows.Media.BrushConverter]::new().ConvertFromString('#424752')
    $RoomCommandPopup.IsOpen = $false
})
$RoomCommandList.Add_PreviewMouseLeftButtonDown({
    $item = [Windows.Controls.ItemsControl]::ContainerFromElement($RoomCommandList, $_.OriginalSource)
    if ($item) {
        $_.Handled = $true
        Select-RoomCommand $item.Content.Command
    }
})
$Draft.Add_PreviewKeyDown({
    if ($_.Key -eq 'Return' -and $_.IsRepeat) { $_.Handled = $true; return }
    if ($RoomCommandPopup.IsOpen -and (Handle-RoomCommandKey $_.Key ([Windows.Input.Keyboard]::Modifiers))) {
        $_.Handled = $true
        return
    }
    if (Test-ChatSendKey $_.Key ([Windows.Input.Keyboard]::Modifiers)) {
        $_.Handled = $true
        if ($Send.IsEnabled) { $Send.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)) }
    }
})
$ChooseRoomFolder.Add_Click({ Choose-RoomWorkspace })
$NewProject.Add_Click({ Choose-RoomWorkspace -New })
$MinimizeRoom.Add_Click({ $window.WindowState = 'Minimized' })
$MoveRoomToPrimary.Add_Click({ & explorer.exe (Join-Path $PSScriptRoot 'Harness Bridge.exe') })
$ReloadApp.Add_Click({ Start-AppReload })
$LanguagePicker.Add_SelectionChanged({
    $choice = [string] $LanguagePicker.SelectedValue
    if ($choice -cnotin 'en','pt' -or $choice -ceq $bridgeLanguage) { return }
    try { Start-AppReload -Language $choice }
    catch {
        $state.Notice = Get-BridgeText 'Não foi possível trocar o idioma. {0}' @($_.Exception.Message)
        Show-Status
    }
    if (!$state.Reload) { $LanguagePicker.SelectedValue = $bridgeLanguage }
})
function Set-ConcordContextVisible([bool] $Show) {
    $ContextSidebar.Visibility = if ($Show) { 'Visible' } else { 'Collapsed' }
    $ToggleContext.ToolTip = if ($Show) { (Get-BridgeText 'Ocultar fontes e contexto') } else { (Get-BridgeText 'Mostrar fontes e contexto') }
}
$ParticipantsPopup.PlacementTarget = $ParticipantsButton
$ParticipantsButton.Add_Click({
    $ParticipantsPopup.IsOpen = !$ParticipantsPopup.IsOpen
    if ($ParticipantsPopup.IsOpen) { [void] $ClaudeActive.Focus() }
})
$ParticipantsMenu.Add_PreviewKeyDown({
    param($sender, $eventArgs)
    if ($eventArgs.Key -eq 'Escape' -and !($eventArgs.OriginalSource -is [Windows.Controls.ComboBox] -and $eventArgs.OriginalSource.IsDropDownOpen)) {
        $ParticipantsPopup.IsOpen = $false
        [void] $ParticipantsButton.Focus()
        $eventArgs.Handled = $true
    }
})
$ToggleContext.Add_Click({
    $show = $ContextSidebar.Visibility -ne 'Visible'
    $state.ContextPreference = $show
    if ($show -and $RoomShell.ActualWidth -gt 0 -and $RoomShell.ActualWidth -lt 1050) { Set-ConcordSessionsVisible $false }
    Set-ConcordContextVisible $show
})
$CloseContext.Add_Click({ $state.ContextPreference = $false; Set-ConcordContextVisible $false })
$ViewChanges.Add_Click({ Show-RoomWorktreeChanges })
$ConnectionDiagnostics.Add_Click({ Start-ConnectionDiagnostics })
$OpenBridgeLog.Add_Click({
    if ([IO.File]::Exists($bridgeLogPath)) { Start-Process notepad.exe -ArgumentList ('"' + $bridgeLogPath + '"') }
})
$CompactSession.Add_Click({ [void] (Start-SessionCompaction) })
$ReviewCardButton.Add_Click({ Show-ConcordChanges $state.Workspace })
function Add-RoomFiles([string[]] $Paths) {
    if (!$AttachFile.IsEnabled) { throw (Get-BridgeText 'A sala não está disponível para anexar arquivos.') }
    if ($Paths.Count + $state.Attachments.Count -gt 4) { throw (Get-BridgeText 'Você pode anexar até 4 arquivos por mensagem.') }
    $state.Notice = ''
    $state.AttachmentJob = Start-RoomCall @{ action = 'attach'; directory = $directory; files = @($Paths) }
    Show-Status
}
$AttachFile.Add_Click({
    if (!$AttachFile.IsEnabled) { return }
    $picker = [Microsoft.Win32.OpenFileDialog]::new()
    $picker.Title = (Get-BridgeText 'Anexar arquivos à conversa')
    $picker.Multiselect = $true
    $picker.InitialDirectory = $state.Workspace
    $picker.Filter = 'Arquivos aceitos|*.txt;*.md;*.csv;*.tsv;*.json;*.log;*.xml;*.yaml;*.yml;*.pdf;*.png;*.jpg;*.jpeg;*.webp;*.gif;*.bmp;*.tif;*.tiff;*.mp3;*.wav;*.m4a;*.ogg;*.flac;*.aac;*.opus'
    if (!$picker.ShowDialog($window)) { return }
    try { Add-RoomFiles $picker.FileNames }
    catch { $state.Notice = $_.Exception.Message }
    Show-Status
})
foreach ($toggle in $ClaudeActive, $CodexActive, $GeminiActive, $QwenActive, $DeepSeekActive, $ProjectMode, $NativeTools, $DelegationEnabled) {
    $toggle.Add_Checked({ $state.Notice = ''; Show-Status })
    $toggle.Add_Unchecked({ $state.Notice = ''; Show-Status })
}
$IsolatedWorktrees.Add_Click({
    Save-ConversationPreferences
    $state.Notice = ''
    Show-Status
})
$PermissionProfile.Add_SelectionChanged({ $state.Notice = ''; Show-Status })
function Open-RoomOperationLock {
    $path = if ($state.ConversationBase) { $state.ConversationBase + '.json.lock' } else { $state.HistoryPath + '.lock' }
    return [IO.File]::Open($path, 'OpenOrCreate', 'ReadWrite', 'None')
}
function Add-SessionHeaderPlus($Node, [string] $Label, [string] $Tag, [scriptblock] $Click) {
    $header = [Windows.Controls.StackPanel]::new()
    $header.Orientation = 'Horizontal'
    $title = $Node.Header
    $Node.Header = $null
    $title.VerticalAlignment = 'Center'
    [void] $header.Children.Add($title)
    $button = New-BridgeAgentButton '+'
    $button.Tag = $Tag
    $button.Width = 22
    $button.Height = 22
    $button.Padding = '0'
    $button.Margin = '6,0,0,0'
    $button.HorizontalContentAlignment = 'Center'
    $button.ToolTip = Get-BridgeText 'Nova sessão em {0}' @($Label)
    [Windows.Automation.AutomationProperties]::SetName($button, $button.ToolTip)
    [Windows.Automation.AutomationProperties]::SetName($Node, $Label)
    $button.Add_Click($Click)
    [void] $header.Children.Add($button)
    $Node.Header = $header
    return $button
}

function Add-BridgeAgentSessionNode([string] $Agent, [string] $Session, [string] $Title) {
    $entry = $bridgeAgents[$Agent]
    $node = New-SessionNode $Title @{ BridgeAgent = $Agent; Session = $Session }
    [void] $entry.Node.Items.Add($node)
    $entry.Sessions[$Session] = @{ Title = $Title; Node = $node }
}

function New-BridgeAgentSession([string] $Agent) {
    $entry = $bridgeAgents[$Agent]
    if (!$entry -or !$entry.Plus.IsEnabled) { return }
    try {
        $session = [Guid]::NewGuid().ToString('N')
        $title = Get-BridgeText 'Sessão {0}' @($entry.Sessions.Count + 1)
        Write-ConversationFile (Join-Path $directory "agent-$Agent-$session.session") $title
        Add-BridgeAgentSessionNode $Agent $session $title
        Open-BridgeAgent $Agent $session
    } catch {
        $AgentConversationStatus.Text = Get-BridgeText 'Não foi possível criar a sessão do agente.'
    }
}

function Register-BridgeAgent(
    [ValidatePattern('^[a-z][a-z0-9-]{0,39}$')] [string] $Id,
    [string] $Title, [char] $Icon, [string] $OpenLabel, [scriptblock] $Submit,
    [scriptblock] $Status = { '' }, [Windows.Controls.Button] $SettingsButton,
    [string[]] $Harnesses, [string] $ModelHint, [string] $ModelAction, [string] $NoticeKey
) {
    if ($bridgeAgents.Contains($Id)) { throw "Duplicate agent: $Id" }
    $label = Get-BridgeText $Title
    $node = New-SessionNode $label
    $node.IsExpanded = $false
    $node.Header.FontWeight = 'SemiBold'
    $glyph = [Windows.Documents.Run]::new([string] $Icon + '  ')
    $glyph.FontFamily = [Windows.Media.FontFamily]::new('Segoe MDL2 Assets')
    $node.Header.Inlines.InsertBefore($node.Header.Inlines.FirstInline, $glyph)

    $openButton = New-BridgeAgentButton $OpenLabel
    $openButton.Tag = $Id
    $openButton.Add_Click({ Open-BridgeAgent ([string] $this.Tag) })
    $openNode = $null
    foreach ($button in @($openButton, $SettingsButton) | Where-Object { $_ }) {
        $action = [Windows.Controls.TreeViewItem]::new()
        $action.Margin = '8,0,0,0'
        $action.Header = $button
        [void] $node.Items.Add($action)
        if ($button -eq $openButton) {
            $openNode = $action
            $openNode.Tag = @{ BridgeAgent = $Id; Session = '' }
        }
    }

    $bridgeAgents[$Id] = @{
        Title = $label; HistoryPath = Join-Path $directory "agent-$Id.json"
        Node = $node; Sessions = @{}
        Plus = Add-SessionHeaderPlus $node $label $Id { $_.Handled = $true; New-BridgeAgentSession $this.Tag }
        ModelPath = Join-Path $directory "agent-$Id-models.json"
        Harnesses = $Harnesses; ModelHint = $ModelHint; ModelAction = $ModelAction; NoticeKey = $NoticeKey
        OpenButton = $openButton; OpenNode = $openNode; Submit = $Submit; Status = $Status
    }
    [void] $AgentFolder.Items.Add($node)
    foreach ($file in Get-ChildItem -LiteralPath $directory -Filter "agent-$Id-*.session" -File | Sort-Object CreationTimeUtc) {
        if ($file.Name -match "^agent-$Id-([a-f0-9]{32})\.session$") {
            $session = $Matches[1]
            try {
                $title = [IO.File]::ReadAllText($file.FullName, [Text.Encoding]::UTF8)
                Add-BridgeAgentSessionNode $Id $session $title
            } catch { continue }
        }
    }
}

function Add-AgentPickerItem($Picker, [string] $Id, [string] $Label) {
    $item = [Windows.Controls.ComboBoxItem]::new()
    $item.Content = $Label
    $item.Tag = $Id
    [void] $Picker.Items.Add($item)
}

$specialistHarnessNames = @{
    claude = 'Claude Code'; codex = 'Codex'; gemini = 'Gemini (Antigravity)'
    qwen = 'Qwen Code'; deepseek = 'DeepSeek'
}
$specialistFallbackModels = @{
    claude = @($Claude.Items | ForEach-Object { @{ id = $_.Tag; name = $_.Content } })
    codex = @($Codex.Items | ForEach-Object { @{ id = $_.Tag; name = $_.Content } })
    qwen = @($Qwen.Items | Where-Object Tag -ne 'qwen-configured' | ForEach-Object { @{ id = $_.Tag; name = $_.Content } })
}
$state.Models.deepseek = @($state.Models.deepseek | ForEach-Object {
    $_.name = ($DeepSeek.Items | Where-Object Tag -eq $_.id | Select-Object -First 1).Content
    $_
})

function Get-SpecialistGeminiModels($Catalog) {
    $groups = [ordered] @{}
    foreach ($model in $Catalog) {
        if ($model.id -match '^(.+)-(none|low|medium|high|xhigh|max)$') {
            $id = $Matches[1]
            $effort = $Matches[2]
            if (!$groups.Contains($id)) {
                $groups[$id] = @{ id = $id; name = $model.name -replace ' \([^)]+\)$'; efforts = @(); variants = @{} }
            }
            $groups[$id].efforts += $effort
            $groups[$id].variants[$effort] = $model.id
        } else {
            $groups[$model.id] = $model
        }
    }
    return $groups.Values
}
function Sync-GeminiRoomPickers {
    $id = Get-ModelId $Gemini
    if (!$id -or $state.SyncingGeminiPickers) { return }
    $catalog = @($Gemini.Items | ForEach-Object { @{ id = [string] $_.Tag; name = [string] $_.Content } })
    if ($id -notin $catalog.id) { $catalog += @{ id = $id; name = $id } }
    $state.GeminiFamilies = @(Get-SpecialistGeminiModels $catalog)
    $family = $state.GeminiFamilies | Where-Object { $_.id -eq $id -or ($_.variants -and $id -in $_.variants.Values) } | Select-Object -First 1
    $state.SyncingGeminiPickers = $true
    try {
        $GeminiFamily.Items.Clear()
        foreach ($model in $state.GeminiFamilies) { Add-AgentPickerItem $GeminiFamily $model.id $model.name }
        $GeminiFamily.SelectedValue = $family.id
        $GeminiEffort.Items.Clear()
        foreach ($level in $family.efforts) {
            $label = if ($effortLabels.ContainsKey($level)) { $effortLabels[$level] } else { $level }
            Add-AgentPickerItem $GeminiEffort $level $label
            if ($family.variants[$level] -eq $id) { $GeminiEffort.SelectedIndex = $GeminiEffort.Items.Count - 1 }
        }
        $GeminiEffort.Visibility = if ($GeminiEffort.Items.Count) { 'Visible' } else { 'Hidden' }
        $GeminiEffort.IsEnabled = $GeminiFamily.IsEnabled -and $GeminiEffort.Items.Count -gt 1
    } finally { $state.SyncingGeminiPickers = $false }
}
function Sync-AgentModelControls([string] $Agent, [string] $Harness) {
    $entry = $bridgeAgents[$Agent]
    $AgentModelControls.Visibility = if ($entry.Harnesses) { 'Visible' } else { 'Collapsed' }
    $AgentModelHint.Text = if ($entry.ModelHint) { Get-BridgeText $entry.ModelHint } else { '' }
    if (!$entry.Harnesses) { return }
    $saved = Read-ConversationPreferences $entry.ModelPath
    $refreshHarness = !$Harness
    if ($refreshHarness) { $Harness = $saved.harness }
    if ($Harness -notin $entry.Harnesses) { $Harness = $entry.Harnesses[0] }
    $previous = $saved.choices.$Harness
    $state.SyncingAgentModels = $true
    try {
        if ($refreshHarness) {
            $AgentHarness.Items.Clear()
            foreach ($id in $entry.Harnesses) { Add-AgentPickerItem $AgentHarness $id $specialistHarnessNames[$id] }
            $AgentHarness.SelectedValue = $Harness
        }
        $models = $state.Models[$Harness]
        if (!$models) { $models = $specialistFallbackModels[$Harness] }
        $AgentModel.Items.Clear()
        if ($Harness -ne 'deepseek') { Add-AgentPickerItem $AgentModel '' (Get-BridgeText 'Padrão') }
        foreach ($model in $models) {
            if ($model.id -and $model.id -ne 'default') { Add-AgentPickerItem $AgentModel $model.id $model.name }
        }
        if ($previous.model -and $previous.model -notin $models.id) {
            Add-AgentPickerItem $AgentModel $previous.model $previous.model
        }
        $AgentModel.SelectedValue = if ($previous.model -eq 'default') { '' } else { [string] $previous.model }
        if ($Harness -eq 'deepseek' -and $AgentModel.SelectedIndex -lt 0) { $AgentModel.SelectedIndex = 0 }
        Update-AgentEfforts $previous.effort
    } finally { $state.SyncingAgentModels = $false }
}

function Update-AgentEfforts([string] $Preferred) {
    $selectedModel = if ($AgentModel.SelectedItem.Tag) { $AgentModel.SelectedItem.Tag } else { 'default' }
    $model = $state.Models[$AgentHarness.SelectedItem.Tag] | Where-Object { $_.id -eq $selectedModel } | Select-Object -First 1
    $levels = @($model.efforts | Where-Object { $_ } | Select-Object -Unique)
    $AgentEffort.Items.Clear()
    Add-AgentPickerItem $AgentEffort '' (Get-BridgeText 'Padrão')
    foreach ($level in $levels) {
        $label = if ($effortLabels.ContainsKey($level)) { $effortLabels[$level] } else { $level }
        Add-AgentPickerItem $AgentEffort $level $label
    }
    $AgentEffort.SelectedValue = if ($Preferred -in $levels) { $Preferred } else { '' }
}

function Save-AgentModelControls {
    $entry = $bridgeAgents[$state.AgentView]
    $path = $entry.ModelPath
    $saved = Read-ConversationPreferences $path
    $choices = @{}
    foreach ($property in $saved.choices.PSObject.Properties) { $choices[$property.Name] = $property.Value }
    $harness = [string] $AgentHarness.SelectedItem.Tag
    $effort = [string] $AgentEffort.SelectedItem.Tag
    $model = [string] $AgentModel.SelectedItem.Tag
    if (!$state.Models[$harness] -and !$effort -and $model -eq $choices[$harness].model) {
        $effort = [string] $choices[$harness].effort
    }
    $choices[$harness] = @{ model = $model; effort = $effort }
    Write-ConversationFile $path (ConvertTo-Json -InputObject @{ harness = $harness; choices = $choices } -Depth 4 -Compress)
}

function Get-BridgeAgentHistory([string] $Agent, [string] $Session) {
    if (!$Agent -or !$bridgeAgents.Contains($Agent)) { throw "Unknown agent: $Agent" }
    if (!$PSBoundParameters.ContainsKey('Session') -and $state.AgentView -eq $Agent) { $Session = $state.AgentSession }
    if ($Session -match '^[a-f0-9]{32}$') { return Join-Path $directory "agent-$Agent-$Session.json" }
    return $bridgeAgents[$Agent].HistoryPath
}

function Refresh-BridgeAgentHistory([string] $Agent) {
    if ($state.AgentView -ne $Agent) { return }
    $path = Get-BridgeAgentHistory $Agent
    $state.AgentHistoryError = $null
    try {
        $messages = if ([IO.File]::Exists($path)) { ConvertFrom-Json ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)) -ErrorAction Stop }
    } catch {
        $messages = @()
        $state.AgentHistoryError = Get-BridgeText 'Não foi possível ler o histórico desta sessão.'
    }
    $AgentConversationMessages.ItemsSource = [object[]] @($messages | Where-Object { $_ })
    if ($AgentConversationMessages.Items.Count) {
        [void] $AgentConversationMessages.ApplyTemplate()
        $scroll = $AgentConversationMessages.Template.FindName('AgentMessagesScroll', $AgentConversationMessages)
        if ($scroll) { $scroll.ScrollToBottom() }
    }
}

function Add-BridgeAgentMessage([string] $Agent, [string] $Role, [string] $Label, [string] $Content, [string] $Session) {
    $path = if ($PSBoundParameters.ContainsKey('Session')) { Get-BridgeAgentHistory $Agent $Session } else { Get-BridgeAgentHistory $Agent }
    $history = if ([IO.File]::Exists($path)) { ConvertFrom-Json ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)) }
    $messages = @($history | Where-Object { $_ }) + @{ role = $Role; label = $Label; content = $Content; time = [DateTimeOffset]::UtcNow.ToString('o') }
    Write-ConversationFile $path (ConvertTo-Json -InputObject $messages -Depth 4)
    if ($path -eq (Get-BridgeAgentHistory $Agent)) { Refresh-BridgeAgentHistory $Agent }
}

function Close-BridgeAgent {
    if (!$state.AgentView) { return }
    $agentDrafts["$($state.AgentView)/$($state.AgentSession)"] = $AgentConversationDraft.Text
    $state.AgentView = $null
    $state.AgentSession = $null
    $state.AgentHistoryError = $null
    $AgentConversation.Visibility = 'Collapsed'
    $RoomBody.Visibility = 'Visible'
    Show-Status
}

function Open-BridgeAgent([string] $Agent, [string] $Session) {
    if (!$Agent -or !$bridgeAgents.Contains($Agent)) { throw "Unknown agent: $Agent" }
    $entry = $bridgeAgents[$Agent]
    if ($Session -and !$entry.Sessions.ContainsKey($Session)) { $Session = '' }
    if ($state.AgentView -ne $Agent -or [string] $state.AgentSession -ne $Session) {
        Close-NativeSession
        Close-BridgeAgent
        $state.AgentView = $Agent
        $state.AgentSession = $Session
        $AgentConversationTitle.Text = if ($Session) { "$($entry.Title) · $($entry.Sessions[$Session].Title)" } else { $entry.Title }
        $key = "$Agent/$Session"
        $AgentConversationDraft.Text = if (!$Session -and !$agentDrafts.ContainsKey($key)) { [string] $agentDrafts[$Agent] } else { [string] $agentDrafts[$key] }
        $Sections.SelectedItem = $RoomTab
        $RoomBody.Visibility = 'Collapsed'
        $AgentConversation.Visibility = 'Visible'
        Sync-AgentModelControls $Agent
        Refresh-BridgeAgentHistory $Agent
        Show-Status
    }
    $AgentFolder.IsExpanded = $entry.Node.IsExpanded = $true
    Sync-SessionTree
    if ($Session) { $entry.Sessions[$Session].Node.BringIntoView() }
    [void] $AgentConversationDraft.Focus()
}

function Start-BridgeWebSearch([string] $Question) {
    Start-BridgeSpecialistCall 'web' $Question
}

function Get-BridgeSpecialistModel([string] $Title, $HarnessPicker = $AgentHarness, $ModelPicker = $AgentModel, $EffortPicker = $AgentEffort) {
    $harness = [string] $HarnessPicker.SelectedItem.Tag
    $label = "$Title · $($specialistHarnessNames[$harness])"
    if ($ModelPicker.SelectedItem.Tag) { $label += " · $($ModelPicker.SelectedItem.Content)" }
    $modelId = [string] $ModelPicker.SelectedItem.Tag
    $effort = [string] $EffortPicker.SelectedItem.Tag
    if ($harness -eq 'gemini') {
        $model = $state.Models.gemini | Where-Object { $_.id -eq $modelId } | Select-Object -First 1
        if ($model.variants) {
            if (!$effort) { $effort = if ($model.variants.medium) { 'medium' } else { $model.efforts[0] } }
            $modelId = $model.variants[$effort]
        }
    }
    return @{ harness = $harness; model = $modelId; effort = $effort; label = $label }
}

function Start-BridgeSpecialistCall([string] $Agent, [string] $Question, [string] $DisplayText, [string] $DiscordQuestion, [string] $Session, [switch] $ModerationIntent, [hashtable] $ModelChoice) {
    $entry = $bridgeAgents[$Agent]
    $notice = $entry.NoticeKey
    $limit = if (!$ModerationIntent -and $entry.ModelAction -eq 'report-summary') { 12000 } else { 2000 }
    if (!$Question -or $Question.Length -gt $limit) {
        $state[$notice] = Get-BridgeText 'Digite uma mensagem de até 2.000 caracteres.'
        Show-Status
        return
    }
    $lock = $call = $null
    try {
        $path = Get-BridgeAgentHistory $Agent
        $lock = if ($Agent -in 'email','mail-watch') { Open-BridgeMailLock }
        else { [IO.File]::Open($path + '.lock', 'OpenOrCreate', 'ReadWrite', 'None') }
        if (!$ModelChoice) { $ModelChoice = Get-BridgeSpecialistModel $entry.Title }
        $harness = $ModelChoice.harness
        $request = @{ action = $entry.ModelAction; directory = $directory; question = $Question
            harness = $harness; model = $ModelChoice.model; effort = $ModelChoice.effort }
        if ($ModerationIntent) { $request.action = 'moderation-intent' }
        if ($DiscordQuestion) {
            $request.action = 'discord-answer'
            $request.request = $DiscordQuestion
        }
        $call = Start-RoomCall $request
        $sessionId = if ($PSBoundParameters.ContainsKey('Session')) { $Session } elseif ($state.AgentView -eq $Agent) { $state.AgentSession }
        if (!$DiscordQuestion) {
            Add-BridgeAgentMessage $Agent "$Agent-query" (Get-BridgeText 'Você') $(if ($DisplayText) { $DisplayText } else { $Question }) -Session $sessionId
        }
        $state.WebJob = @{ Call = $call; Lock = $lock; Agent = $Agent; Session = $sessionId; Notice = $notice; Label = $ModelChoice.label }
        if ($ModerationIntent) {
            $state.WebJob.IntentQuestion = $Question
            $state.WebJob.ModelChoice = $ModelChoice
        }
        $lock = $call = $null
        $state[$notice] = Get-BridgeText 'Processando com {0}…' @($specialistHarnessNames[$harness])
    } catch {
        Write-BridgeEvent 'specialist.send' 'start-failed' $harness $_
        $state[$notice] = $_.Exception.Message
    }
    finally {
        if ($call) {
            if (!$call.Process.HasExited) { $call.Process.Kill() }
            $call.Process.Dispose()
        }
        if ($lock) { $lock.Dispose() }
        Show-Status
    }
}

function Receive-BridgeWebSearch {
    $job = $state.WebJob
    if (!$job -or !$job.Call.Process.HasExited -or !$job.Call.Output.IsCompleted) { return }
    $intent = $null
    try {
        $result = ConvertFrom-Json -InputObject $job.Call.Output.Result
        if ($result.error) { throw (Get-BridgeText $result.error) }
        if (!$result.reply) { throw (Get-BridgeText 'O agente terminou sem resposta.') }
        if ($job.IntentQuestion) { $intent = ([string] $result.reply).Trim() }
        else { Add-BridgeAgentMessage $job.Agent "$($job.Agent)-result" $job.Label $result.reply -Session $job.Session }
        $state[$job.Notice] = ''
    } catch {
        Write-BridgeEvent 'specialist.reply' 'failed' $job.Agent $_
        $state[$job.Notice] = $_.Exception.Message
    }
    finally {
        $state.WebJob = $null
        $job.Call.Process.Dispose()
        $job.Lock.Dispose()
        Show-Status
    }
    if ($intent) {
        try { Invoke-BridgeModerationIntent $intent $job.IntentQuestion $job.Session $job.ModelChoice }
        catch {
            Write-BridgeEvent 'moderation.intent' 'failed' -Failure $_
            $state[$job.Notice] = Get-BridgeText 'Não foi possível iniciar a consulta.'
            Show-Status
        }
    }
}

function Submit-RoomMessage {
    if (!$Send.IsEnabled) { return }
    if ($Draft.Text.Trim() -match '(?s)^/web(?:\s+|$)(.*)$') {
        $question = $Matches[1].Trim()
        Open-BridgeAgent 'web'
        if ($question) {
            Start-BridgeWebSearch $question
            if ($state.WebJob) { $Draft.Clear() }
        }
        return
    }
    if ($Draft.Text.Trim() -match '(?s)^/email(?:\s+|$)(.*)$') {
        Start-BridgeMailSearch $Matches[1]
        return
    }
    if (Test-RoomSlashCommand $Draft.Text) {
        Invoke-RoomSlashCommand $Draft.Text.Trim()
        return
    }
    Start-RoomRound @(Get-RoomParticipants)
}

function Start-RoomRound([string[]] $Agents, [hashtable] $Review) {
    Update-EffortPicker 'claude' $Claude $ClaudeEffort
    Update-EffortPicker 'codex' $Codex $CodexEffort
    try {
        $lock = Open-RoomOperationLock
    } catch {
        $state.Notice = (Get-BridgeText 'Outra janela está usando esta sala. Aguarde a resposta.')
        Show-Status
        return
    }
    $sessionPath = if ($state.ConversationId -and !$Review) { (Get-ConversationStem $state.ConversationId) + '.sessions.json' }
    $roomMode = Get-RoomSessionMode -Restricted:([bool] $Review.Restricted)
    $permission = $roomMode.PermissionProfile
    $state.Round = @{
        Lock = $lock
        Id = [Guid]::NewGuid().ToString('N').Substring(0,12)
        Workspace = $state.Workspace
        ProjectMode = $roomMode.ProjectMode
        NativeTools = $roomMode.NativeTools
        Worktrees = @{}
        Isolated = $roomMode.Isolated -and !$Review
        PermissionProfile = $permission
        PermissionLabel = if ($Review.Restricted) { Get-BridgeText 'Revisão restrita' }
            elseif ($ProjectMode.IsChecked) { $PermissionProfile.SelectedItem.Content } else { Get-BridgeText 'Modo conversa' }
        Agents = $Agents
        Solo = $Agents.Count -eq 1
        ReplyRounds = if (!$Review -and $Agents.Count -gt 1) { [int] $ReplyRounds.SelectedValue } else { 0 }
        Delegation = !$Review -and $Agents.Count -eq 1 -and [bool] $DelegationEnabled.IsChecked
        DelegateSessions = @{}
        Review = $Review
        Phase = 1
        Pending = @{}
        Sessions = @{}
        SessionPath = $sessionPath
        Errors = [Collections.Generic.List[string]]::new()
        Dispatch = [Collections.Generic.List[object]]::new()
        claude = @{ Label = "Claude Code · $($Claude.Text)"; Model = (Get-ModelId $Claude); Effort = $ClaudeEffort.SelectedValue }
        codex = @{ Label = "Codex · $($Codex.Text)"; Model = (Get-ModelId $Codex); Effort = $CodexEffort.SelectedValue }
        gemini = @{ Label = "Gemini · $($Gemini.Text)"; Model = (Get-ModelId $Gemini) }
        qwen = @{ Label = "Qwen Code · $($Qwen.Text)"; Model = (Get-ModelId $Qwen) }
        deepseek = @{ Label = "DeepSeek · $($DeepSeek.Text)"; Model = (Get-ModelId $DeepSeek); Effort = $DeepSeekEffort.SelectedValue }
    }
    $state.Notice = ''
    foreach ($agent in $Agents) {
        $participant = $state.Round[$agent]
        if ($effortLabels.ContainsKey([string] $participant.Effort)) {
            $participant.Label += (Get-BridgeText ' · Esforço {0}' @(($effortLabels[$participant.Effort].ToLowerInvariant())))
        }
    }
    try {
        Load-History
        if ($state.Round.Isolated) {
            foreach ($agent in $Agents) {
                $state.Round.Worktrees[$agent] = Get-AgentWorktree $state.Workspace $state.ConversationId $agent -Create
            }
        }
        $roomExtensions = Get-RoomSessionExtensions
        $state.Round.Extensions = $roomExtensions.Extensions
        $state.Round.ExtensionKey = $roomExtensions.ExtensionKey
        if ($state.Round.SessionPath) {
            $sessions = Read-ConversationPreferences $state.Round.SessionPath
            if ($sessions) {
                foreach ($entry in $sessions.PSObject.Properties) { $state.Round.Sessions[$entry.Name] = $entry.Value }
            }
        }
        if ($Review) {
            Add-Message 'review-request' (Get-BridgeText 'Você') (Get-BridgeText 'Segunda opinião de {0} sobre a resposta de {1}.' @($state.Round[$Agents[0]].Label, $Review.Source))
        } else {
            Add-Message 'user' (Get-BridgeText 'Você') $Draft.Text.Trim() $state.Attachments

            $state.Attachments = @()
            Refresh-Attachments
            $Draft.Clear()
            Save-ConversationPreferences
        }
        Start-ConversationPhase
    } catch {
        $state.Round.Errors.Add($_.Exception.Message)
    }
    if (!$state.Round.Pending.Count) { Finish-Round }
    Show-Status
}

function Show-SecondOpinion($Message) {
    if (!$Messages.Tag -or !$Message.content) { return }
    $roomPath = $state.HistoryPath
    $question = $null
    foreach ($entry in $state.History) {
        if ([object]::ReferenceEquals($entry, $Message)) { break }
        if ($entry.role -eq 'user') { $question = $entry.content }
    }
    $context = @(
        if ($question) { (Get-BridgeText 'Pergunta original'); $question; '' }
        (Get-BridgeText 'Resposta selecionada · {0}' @($Message.label))
        $Message.content
    ) -join "`r`n"

    [xml] $reviewMarkup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Pedir segunda opinião" Width="640" Height="500" MinWidth="460" MinHeight="360"
        WindowStartupLocation="CenterOwner" Background="#111319" Foreground="#E1E2EA">
  <DockPanel Margin="20">
    <StackPanel DockPanel.Dock="Top">
      <TextBlock Text="Revisor"/>
      <ComboBox x:Name="Reviewer" SelectedValuePath="Tag" Margin="0,5,0,10"/>
      <ComboBox x:Name="ReviewPermissions" SelectedValuePath="Tag" SelectedIndex="0">
        <ComboBoxItem Tag="room" Content="Usar permissões da sala"/>
        <ComboBoxItem Tag="restricted" Content="Revisão restrita"/>
      </ComboBox>
      <TextBlock x:Name="ReviewScope" TextWrapping="Wrap" Foreground="#C3C6D4" Margin="0,8,0,4"/>
      <TextBlock x:Name="ReviewFolder" TextWrapping="Wrap" Foreground="#C3C6D4" Margin="0,0,0,12"/>
      <TextBlock Text="Contexto a enviar · somente texto" FontWeight="SemiBold" Margin="0,0,0,5"/>
    </StackPanel>
    <StackPanel DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="CancelReview" Content="Cancelar" IsCancel="True" Margin="0,0,8,0"/>
      <Button x:Name="SendReview" Content="Enviar" IsDefault="True"/>
    </StackPanel>
    <TextBox x:Name="ReviewContext" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
             Background="#1D1F26" Foreground="#E1E2EA" BorderBrush="#424752" Padding="10"/>
  </DockPanel>
</Window>
'@
    Convert-BridgeMarkup $reviewMarkup
    $form = [Windows.Markup.XamlReader]::Load([Xml.XmlNodeReader]::new($reviewMarkup))
    $form.Owner = $window
    $form.FontFamily = $window.FontFamily
    $reviewer = $form.FindName('Reviewer')
    $reviewPermissions = $form.FindName('ReviewPermissions')
    $scope = $form.FindName('ReviewScope')
    $sendReview = $form.FindName('SendReview')
    foreach ($name in 'SendReview','CancelReview') { $form.FindName($name).Style = $window.Resources['SecondaryButton'] }
    $comboStyle = $window.Resources[[Windows.Controls.ComboBox]]
    $reviewer.Style = $reviewPermissions.Style = $comboStyle
    $models = [ordered] @{ claude = @('Claude Code', $Claude.Text); codex = @('Codex', $Codex.Text)
        gemini = @('Gemini', $Gemini.Text); qwen = @('Qwen Code', $Qwen.Text); deepseek = @('DeepSeek', $DeepSeek.Text) }
    foreach ($agent in $models.Keys) {
        $option = [Windows.Controls.ComboBoxItem]::new()
        $option.Tag = $agent
        $option.Content = $models[$agent] -join ' · '
        $null = $reviewer.Items.Add($option)
    }
    $reviewer.SelectedIndex = if ($Message.role -eq 'claude') { 1 } else { 0 }
    $form.FindName('ReviewContext').Text = $context
    $form.FindName('ReviewFolder').Text = if ($ProjectMode.IsChecked) {
        Get-BridgeText 'Pasta do projeto · {0}' @($state.Workspace)
    } else { '' }
    $roomScope = if ($ProjectMode.IsChecked) {
        if ($PermissionProfile.SelectedValue -eq 'default' -and $NativeTools.IsChecked) {
            Get-BridgeText 'Perfil da sala · {0} · Ferramentas nativas habilitadas' @($PermissionProfile.SelectedItem.Content)
        } else { Get-BridgeText 'Perfil da sala · {0}' @($PermissionProfile.SelectedItem.Content) }
    } else { Get-BridgeText 'Modo conversa' }
    $restrictedScope = Get-BridgeText 'Somente leitura. MCPs e conectores desligados nesta chamada.'
    $unsupportedScope = Get-BridgeText 'A revisão restrita está disponível para Claude Code e Codex.'
    $refreshReview = {
        $restricted = $reviewPermissions.SelectedItem.Tag -eq 'restricted'
        $selectedAgent = $reviewer.SelectedItem.Tag
        $supported = $selectedAgent -in 'claude','codex'
        $sendReview.IsEnabled = [bool] $selectedAgent -and (!$restricted -or $supported)
        $scope.Text = if (!$restricted) { $roomScope } elseif ($supported) { $restrictedScope } else { $unsupportedScope }
    }.GetNewClosure()
    $reviewer.Add_SelectionChanged($refreshReview)
    $reviewPermissions.Add_SelectionChanged($refreshReview)
    & $refreshReview
    $sendReview.Add_Click({ $form.DialogResult = $true }.GetNewClosure())

    if ($form.ShowDialog() -eq $true -and $sendReview.IsEnabled -and $Messages.Tag -and $state.HistoryPath -eq $roomPath) {
        Start-RoomRound @([string] $reviewer.SelectedItem.Tag) @{
            Context = $context; Source = $Message.label; Restricted = $reviewPermissions.SelectedItem.Tag -eq 'restricted'
        }
    }
}

$Messages.AddHandler([Windows.Controls.Button]::ClickEvent, [Windows.RoutedEventHandler] {
    param($sender, $eventArgs)
    $button = $eventArgs.OriginalSource
    if ($button.Name -eq 'OpenDelegatedRoom') { Open-BridgeDelegatedRoom $button.DataContext.Message.childRoom }
    if ($button.Name -eq 'SecondOpinion') { Show-SecondOpinion $button.DataContext.Message }
    if ($button.Name -eq 'TurnChanges') {
        $changes = $button.DataContext.Message.turnChanges
        if ($changes) { Show-ConcordChanges $changes.Folder -TurnChanges $changes }
    }
})
$Send.Add_Click({ Submit-RoomMessage })
$StopDelegation.Add_Click({ Stop-BridgeDelegation })

Load-History
Refresh-Room
Show-Status
. (Join-Path $PSScriptRoot 'Concord Workspace.ps1')
. (Join-Path $PSScriptRoot 'Session Sidebar.ps1')
. (Join-Path $PSScriptRoot 'Native Terminal.ps1')
. (Join-Path $PSScriptRoot 'Native History.ps1')
. (Join-Path $PSScriptRoot 'Concord Conversations.ps1')
. (Join-Path $PSScriptRoot 'Session Invitation.ps1')
. (Join-Path $PSScriptRoot 'Concord Changes.ps1')
. (Join-Path $PSScriptRoot 'Bridge Worktrees.ps1')
. (Join-Path $PSScriptRoot 'Concord Diagnostics.ps1')
. (Join-Path $PSScriptRoot 'Concord Approvals.ps1')
. (Join-Path $PSScriptRoot 'Bridge Delegation.ps1')
. (Join-Path $PSScriptRoot 'Room Extensions.ps1')
. (Join-Path $PSScriptRoot 'Concord Compact.ps1')
. (Join-Path $PSScriptRoot 'Concord Voice.ps1')
Register-BridgeAgent -Id 'email' -Title 'E-mail' -Icon 0xE715 -OpenLabel 'Buscar e-mails' -SettingsButton $MailAccounts `
    -Harnesses @('claude','codex','qwen','deepseek') -ModelAction 'email-compose' -NoticeKey 'Notice' `
    -ModelHint 'Use /redigir para criar um rascunho com o modelo escolhido. Consultas à caixa usam o Composio.' -Status { $state.Notice } -Submit {
    param($question)
    if ($question -match '(?s)^/(?:redigir|compose)(?:\s+|$)(.*)$') {
        Start-BridgeSpecialistCall 'email' $Matches[1].Trim()
        if ($state.WebJob) { $AgentConversationDraft.Clear() }
        return
    }
    Start-BridgeMailSearch $question -FromAgent
}
Register-BridgeAgent -Id 'web' -Title 'Pesquisa Web' -Icon 0xE721 -OpenLabel 'Nova pesquisa' `
    -Harnesses @('claude','codex','gemini','deepseek') -ModelAction 'web-research' -NoticeKey 'WebNotice' -Status { $state.WebNotice } -Submit {
    param($question)
    Start-BridgeWebSearch $question
    if ($state.WebJob) { $AgentConversationDraft.Clear() }
}
. (Join-Path $PSScriptRoot 'Bridge Agent Jobs.ps1')
. (Join-Path $PSScriptRoot 'Bridge Schedules.ps1')
Register-BridgeSchedules
. (Join-Path $PSScriptRoot 'Bridge Patreon.ps1')
$AgentHarness.Add_SelectionChanged({
    if ($state.SyncingAgentModels -or !$state.AgentView -or !$AgentHarness.SelectedItem.Tag) { return }
    Sync-AgentModelControls $state.AgentView $AgentHarness.SelectedItem.Tag
    Save-AgentModelControls
})
$AgentModel.Add_SelectionChanged({
    if ($state.SyncingAgentModels -or !$state.AgentView) { return }
    $state.SyncingAgentModels = $true
    try { Update-AgentEfforts '' } finally { $state.SyncingAgentModels = $false }
    Save-AgentModelControls
})
$AgentEffort.Add_SelectionChanged({
    if (!$state.SyncingAgentModels -and $state.AgentView) { Save-AgentModelControls }
})
$BackFromAgent.Add_Click({ Close-BridgeAgent; Sync-SessionTree })
$AgentConversationDraft.Add_TextChanged({ Show-Status })
$AgentConversationSend.Add_Click({
    if (!$state.AgentView -or !$AgentConversationSend.IsEnabled) { return }
    & $bridgeAgents[$state.AgentView].Submit ($AgentConversationDraft.Text.Trim()) $state.AgentView
})
$AgentConversationDraft.Add_PreviewKeyDown({
    param($sender, $eventArgs)
    if (Test-ChatSendKey $eventArgs.Key ([Windows.Input.Keyboard]::Modifiers)) {
        $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        $eventArgs.Handled = $true
    }
})
$modelText.AddValueChanged($Gemini, [EventHandler] { Sync-GeminiRoomPickers })
$GeminiFamily.Add_SelectionChanged({
    if ($state.SyncingGeminiPickers -or !$GeminiFamily.SelectedItem) { return }
    $family = $state.GeminiFamilies | Where-Object id -eq $GeminiFamily.SelectedItem.Tag | Select-Object -First 1
    $id = $family.id
    if ($family.variants) {
        $effort = [string] $GeminiEffort.SelectedItem.Tag
        if (!$family.variants[$effort]) { $effort = if ($family.variants.medium) { 'medium' } else { $family.efforts[0] } }
        $id = $family.variants[$effort]
    }
    Select-ConversationModel $Gemini $id
})
$GeminiEffort.Add_SelectionChanged({
    if ($state.SyncingGeminiPickers -or !$GeminiEffort.SelectedItem) { return }
    $family = $state.GeminiFamilies | Where-Object id -eq $GeminiFamily.SelectedItem.Tag | Select-Object -First 1
    Select-ConversationModel $Gemini $family.variants[$GeminiEffort.SelectedItem.Tag]
})
Sync-GeminiRoomPickers
. (Join-Path $PSScriptRoot 'Bridge Mail.ps1')
. (Join-Path $PSScriptRoot 'Bridge Workflows.ps1')
$Sections.SelectedItem = $RoomTab
Initialize-SessionSidebar
if (!$TestMessage -and !$Preview -and !$TestCatalog) { Load-ConversationList $reloadData.conversationId }
if ($reloadData) {
    foreach ($entry in $reloadData.drafts.PSObject.Properties) { $state.Drafts[$entry.Name] = [string] $entry.Value }
    $Draft.Text = [string] $state.Drafts[$state.Workspace]
    $ProjectMode.IsChecked = $state.Workspace -eq $reloadData.workspace -and [bool] $reloadData.projectMode
    $NativeTools.IsChecked = [bool] $ProjectMode.IsChecked -and [bool] $reloadData.nativeTools
    foreach ($pair in @(@{ Picker = $Claude; Model = $reloadData.claudeModel },
                        @{ Picker = $Codex; Model = $reloadData.codexModel })) {
        $item = $pair.Picker.Items | Where-Object Tag -eq $pair.Model | Select-Object -First 1
        if ($item) { $pair.Picker.SelectedItem = $item }
        else { $pair.Picker.Text = [string] $pair.Model }
    }
    if ($reloadData.claudeEffort -or $reloadData.codexEffort) {
        $state.RestoreEfforts = @{ claude = $reloadData.claudeEffort; codex = $reloadData.codexEffort }
    }
    if ($reloadData.language -cin 'en','pt') {
        $ClaudeActive.IsChecked = [bool] $reloadData.claudeActive
        $CodexActive.IsChecked = [bool] $reloadData.codexActive
        $ReplyRounds.SelectedIndex = if ($null -ne $reloadData.replyRounds) { [Math]::Max(0, [Math]::Min(5, [int] $reloadData.replyRounds)) } else { [int] [bool] $reloadData.followUp }
        $DelegationEnabled.IsChecked = [bool] $reloadData.delegationEnabled
        foreach ($entry in $reloadData.nativeDrafts.PSObject.Properties) { $nativeDrafts[$entry.Name] = [string] $entry.Value }
        $session = $reloadData.nativeSession
        if ($session.Id -and $session.NativeAgent -in 'codex','claude') { Open-NativeSession $session }
    }
    foreach ($entry in $reloadData.agentDrafts.PSObject.Properties) { $agentDrafts[$entry.Name] = [string] $entry.Value }
    if ($reloadData.agentView -and $bridgeAgents.Contains($reloadData.agentView)) { Open-BridgeAgent $reloadData.agentView $reloadData.agentSession }
    Show-Status
}
if ($TestCatalog) {
    $state.Catalog = Start-RoomCall @{ action = 'models'; directory = $directory }
    while ($state.Catalog) { Start-Sleep -Milliseconds 150; Receive-ModelCatalog }
    $Claude.Items | Select-Object Content, Tag
    $Codex.Items | Select-Object Content, Tag
}
if ($TestMessage -or $TestClaudeModel -or $TestCodexModel -or $TestClaudeEffort -or $TestCodexEffort) {
    $Claude.SelectedIndex = 1
    $Codex.SelectedIndex = 1
    if ($TestClaudeModel) { $Claude.SelectedItem = $Claude.Items | Where-Object Tag -eq $TestClaudeModel | Select-Object -First 1 }
    if ($TestCodexModel) { $Codex.SelectedItem = $Codex.Items | Where-Object Tag -eq $TestCodexModel | Select-Object -First 1 }
    if ($TestClaudeEffort) {
        $ClaudeEffort.SelectedValue = $TestClaudeEffort
        if ($ClaudeEffort.SelectedIndex -lt 1) { throw 'O Claude não oferece o esforço solicitado neste modelo.' }
    }
    if ($TestCodexEffort) {
        $CodexEffort.SelectedValue = $TestCodexEffort
        if ($CodexEffort.SelectedIndex -lt 1) { throw 'O Codex não oferece o esforço solicitado neste modelo.' }
    }
}
if ($TestMessage) {
    $ProjectMode.IsChecked = [bool] $TestProjectMode
    $Draft.Text = $TestMessage
    $Send.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
    if ($Sections.SelectedContent -ne $roomView) { throw 'A sala não está visível.' }
    if ($state.Round.Pending.Count -ne 2) { throw 'Os dois participantes não começaram em paralelo.' }
    while ($state.Round) { Start-Sleep -Milliseconds 150; Receive-Participants }
    if ($state.Notice -ne (Get-BridgeText 'Os {0} participantes responderam.' @(2))) { throw $state.Notice }
    $state.History | Select-Object -Last 5 | Format-List role,label,content
}
if ($Preview) {
    $canvas = $window.Content
    $canvas.Background = $window.Background
    $canvas.Measure([Windows.Size]::new(1050, 740))
    $canvas.Arrange([Windows.Rect]::new(0, 0, 1050, 740))
    $canvas.UpdateLayout()
    $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new(1050, 740, 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
    $bitmap.Render($canvas)
    $encoder = [Windows.Media.Imaging.PngBitmapEncoder]::new()
    $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
    $stream = [IO.File]::Create($Preview)
    try { $encoder.Save($stream) } finally { $stream.Dispose() }
}
if ($TestMessage -or $Preview -or $TestCatalog) { return }

. (Join-Path $PSScriptRoot 'Bridge Control.ps1')
$ticker = [Windows.Threading.DispatcherTimer]::new()
$ticker.Interval = [TimeSpan]::FromMilliseconds(150)
$ticker.Add_Tick({
    Receive-BridgeControl
    Receive-NativeHistory
    Receive-NativeSessionManagement
    Receive-NativeSkills
    Receive-NativeMcpSettings
    Receive-SharedMcpLogin
    Receive-NativeTurn
    Sync-OpenNativeHistory
    if ($state.Recording -and $state.Recording.Elapsed.TotalSeconds -ge 120) { Complete-RoomRecording }
    Receive-Participants; Receive-WorkflowStep; Receive-Attachments; Receive-ModelCatalog; Receive-BridgeMail; Receive-BridgeWebSearch
    Complete-WorkspaceAction; Complete-AppReload; Complete-ConnectionDiagnostics; Complete-SessionCompaction
    Receive-DiscordReview
    Receive-Patreon
    Receive-MailWatch
    Update-SpecialistActivity
})
$autoRefresh = [Windows.Threading.DispatcherTimer]::new()
$autoRefresh.Interval = [TimeSpan]::FromSeconds(10)
$autoRefresh.Add_Tick({
    Sync-SessionSidebar
    Sync-MailWatchHistory
    Sync-BridgeSchedule
    if ($CronSettingsSection.IsVisible -and $CronEditor.Visibility -ne 'Visible') { Update-BridgeCronRows }
    Sync-PatreonSnapshot
    if ((Test-ProjectToolsVisible) -and $dashboardState.Data) {
        Start-WorkspaceAction snapshot $null Snapshot -Quiet
    }
})
$window.Add_Closing({
    if ($state.Reload) { $_.Cancel = $true; return }
    if ($state.Workflow -or $state.Round -or $state.AttachmentJob -or $state.CompactJob -or $state.NativeTurn -or $state.SessionManagement -or $state.MailJob -or $state.WebJob -or $extensionEditor.Writing -or $nativeMcps.Writing -or $jobAgents.Discord -or $patreon.Job -or $patreon.Choosing) {
        $_.Cancel = $true
        $state.Notice = (Get-BridgeText 'Aguarde a operação em andamento para fechar a sala.')
        Show-Status
    } else {
        try { Save-ConversationPreferences }
        catch {
            $_.Cancel = $true
            $state.Notice = (Get-BridgeText 'Não foi possível salvar as preferências. {0}' @(($_.Exception.Message)))
            Show-Status
        }
    }
})
$window.Add_Closed({
    $ticker.Stop()
    Close-BridgeControl
    if ($extensionEditor.Job) { $extensionEditor.Job.Process.Dispose() }
    if ($nativeMcps.Job) { $nativeMcps.Job.Process.Dispose() }
    if ($sharedMcpLogin.Job) {
        try {
            if (!$sharedMcpLogin.Job.Process.HasExited) { $sharedMcpLogin.Job.Process.Kill() }
        } finally { $sharedMcpLogin.Job.Process.Dispose() }
    }
    $autoRefresh.Stop()
    foreach ($job in $nativeHistoryJobs.Values) {
        if (!$job.Process.HasExited) { $job.Process.Kill() }
        $job.Process.Dispose()
    }
    if ($state.Recording) { Close-RoomMicrophone }
    Stop-RoomSpeech
    if ($state.Catalog) {
        $state.Catalog.Process.Dispose()
    }
    if ($state.DiagnosticJob) { $state.DiagnosticJob.Process.Dispose() }
    if ($state.Round) {
        foreach ($call in $state.Round.Pending.Values) {
            if ($call.Streaming) { $call.Process.StandardInput.Close() }
        }
    }
    if ($dashboardState.Job) {
        $process = $dashboardState.Job.Process
        if (!$process.HasExited) { $process.Kill() }
        $process.Dispose()
    }
})
$window.Add_Loaded({
    Sync-SessionSidebar
    try { $state.Catalog = Start-RoomCall @{ action = 'models'; directory = $directory } }
    catch {
        Write-BridgeEvent 'models.catalog' 'start-failed' -Failure $_
        $state.Catalog = $null
        Restore-ConversationModels
        Show-Status
    }
})
if ($reloadData) {
    $window.Add_ContentRendered({
        if ($reloadData.language -cin 'en','pt') {
            try { Write-ConversationFile $bridgeLanguagePath $bridgeLanguage }
            catch {
                $state.Notice = Get-BridgeText 'Não foi possível salvar o idioma. {0}' @($_.Exception.Message)
                Show-Status
            }
        }
        [IO.File]::Delete($reloadFile)
    })
}
$primaryWorkArea = [Windows.SystemParameters]::WorkArea
$window.Width = [Math]::Max($window.MinWidth, [Math]::Min($window.Width, $primaryWorkArea.Width))
$window.Height = [Math]::Max($window.MinHeight, [Math]::Min($window.Height, $primaryWorkArea.Height))
$window.Left = $primaryWorkArea.Left + [Math]::Max(0, ($primaryWorkArea.Width - $window.Width) / 2)
$window.Top = $primaryWorkArea.Top + [Math]::Max(0, ($primaryWorkArea.Height - $window.Height) / 2)
$ticker.Start()
$autoRefresh.Start()
$window.Topmost = $true
$window.Add_Activated({ $window.Topmost = $false })
$null = $window.ShowDialog()
