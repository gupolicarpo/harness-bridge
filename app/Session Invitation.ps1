function Get-SessionInvitationSource {
    if ($state.NativeHistory) {
        if (!$state.NativeHistoryPayload) { return }
        $session = $state.NativeHistory
        return @{
            Id = $session.Id; Title = $session.Title; Folder = $session.Folder
            Native = $true; Provider = $nativeLabels[$session.NativeAgent]
            Harness = $session.NativeAgent; Messages = @($NativeHistoryMessages.ItemsSource)
        }
    }
    if ($state.ConversationId) {
        Load-History
        return @{
            Id = $state.ConversationId; Title = [string] $ConversationPicker.SelectedItem.Content
            Folder = $state.Workspace; Native = $false; Provider = 'Bridge'
            Messages = @($state.History | Where-Object { $_.role -in 'user','claude','codex','gemini','qwen','deepseek' })
        }
    }
}

function Get-SessionInvitationReview([object[]] $Messages) {
    $parts = [Collections.Generic.List[string]]::new()
    $remaining = 7500
    $firstRequest = -1
    $original = ''
    # Keep the initiating request when recent turns would push it out of the draft.
    $total = 0
    for ($i = 0; $i -lt $Messages.Count; $i++) {
        $message = $Messages[$i]
        $total += ([string] $message.content).Length + ([string] $message.label).Length + 16
        if ($firstRequest -lt 0 -and $message.role -eq 'user' -and ([string] $message.content).Trim()) {
            $firstRequest = $i
        }
    }
    if ($total -gt $remaining -and $firstRequest -ge 0 -and $firstRequest -lt $Messages.Count - 1) {
        $text = ([string] $Messages[$firstRequest].content).Trim()
        if ($text.Length -gt 1800) { $text = $text.Substring(0, 1799) + '…' }
        $original = "$(Get-BridgeText 'Você')$([Environment]::NewLine)$text"
        $remaining -= $original.Length + 4
    }
    for ($i = $Messages.Count - 1; $i -ge 0 -and $remaining -gt 100; $i--) {
        if ($original -and $i -eq $firstRequest) { continue }
        $message = $Messages[$i]
        $content = ([string] $message.content).Trim()
        if (!$content) { continue }
        $label = if ($message.role -eq 'user') { Get-BridgeText 'Você' } else { [string] $message.label }
        $excerpt = "$label$([Environment]::NewLine)$content"
        # Include the latest complete exchanges first, shortening an oversized final entry.
        if ($excerpt.Length -gt $remaining) {
            if ($parts.Count) { break }
            $excerpt = $excerpt.Substring(0, $remaining - 1) + '…'
        }
        $parts.Insert(0, $excerpt)
        $remaining -= $excerpt.Length + 4
    }
    if ($original) { $parts.Insert(0, $original) }
    $history = $parts -join "`r`n`r`n"
    $lines = @($history -split '\r?\n' | ForEach-Object { $_.Trim() })
    $files = @(foreach ($message in $Messages) { $message.attachments | ForEach-Object name })
    $files += @([regex]::Matches($history, '(?<![\w/@])(?:[\w.-]+[/\\])*[\w-][\w.-]*\.(?:md|txt|pdf|js|mjs|cjs|ts|tsx|jsx|json|yaml|yml|css|scss|html|ps1|py|go|rs|cs|java|cpp|sql|toml|xml|png|jpg|webp|sh)\b') |
        ForEach-Object Value)
    @{
        History = $history
        Decisions = ($lines | Where-Object { $_ -match '\b(decis(?:ão|ões|ion|ions)|decidimos|we decided|agreed|combinamos)\b' } |
            Select-Object -Unique -Last 8) -join "`r`n"
        Files = ($files | Where-Object { $_ } | Select-Object -Unique -Last 25) -join "`r`n"
        Pending = ($lines | Where-Object { $_ -match '\b(pend[êe]ncias?|pendente|próximos? passos?|a fazer|pending|TODO|next steps?|remaining)\b' } |
            Select-Object -Unique -Last 8) -join "`r`n"
    }
}

function New-SessionInvitationDraft([string] $Request, $Review) {
    $sections = @(
        (Get-BridgeText 'Pedido para esta continuação') + "`r`n" + $Request.Trim()
        Get-BridgeText 'Use o contexto aprovado abaixo como referência. Siga o pedido acima.'
        foreach ($field in @(@('History','Histórico'), @('Decisions','Decisões'), @('Files','Arquivos'), @('Pending','Pendências'))) {
            if ($Review[$field[0]].Trim()) { (Get-BridgeText $field[1]) + "`r`n" + $Review[$field[0]].Trim() }
        }
    )
    $sections -join "`r`n`r`n"
}

function Open-SessionContinuation($Source, [hashtable] $Preferences, [bool] $WorkInFolder) {
    $folder = $Source.Folder
    if (!$folder -or ![IO.Directory]::Exists($folder)) { return $false }
    $folder = (Resolve-Path -LiteralPath $folder -ErrorAction Stop).Path
    if ($state.Workspace -ine $folder) { Choose-RoomWorkspace -FolderPath $folder }
    if ($state.Workspace -ine $folder) { return $false }
    $Preferences.continuation = @{
        id = $Source.Id; title = $Source.Title; provider = $Source.Provider; harness = $Source.Harness
    }
    $previous = $state.ConversationId
    New-RoomSession -Sub:(!$Source.Native) -Name (Get-BridgeText 'Continuação de {0}' @($Source.Title)) -InitialPreferences $Preferences
    if ($state.ConversationId -eq $previous) { return $false }
    $Sections.SelectedItem = $RoomTab
    $ProjectMode.IsChecked = $WorkInFolder
    Show-Status
    [void] $Draft.Focus()
    return $true
}

function Show-SessionInvitation {
    $source = Get-SessionInvitationSource
    if (!$source -or !$source.Folder -or ![IO.Directory]::Exists($source.Folder)) {
        $null = [Windows.MessageBox]::Show($window, (Get-BridgeText 'A pasta original desta sessão precisa estar disponível.'), (Get-BridgeText 'Convidar participantes'))
        return
    }

    [xml] $markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Convidar participantes" Width="660" Height="685" MinWidth="450" MinHeight="480"
        WindowStartupLocation="CenterOwner" ShowInTaskbar="False" Background="#181B22" Foreground="#E1E2EA">
  <DockPanel Margin="18">
    <StackPanel DockPanel.Dock="Top">
      <TextBlock x:Name="SourceTitle" FontSize="18" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
      <TextBlock x:Name="SourceFolder" Foreground="#ACB6C7" TextTrimming="CharacterEllipsis" Margin="0,3,0,12"/>
      <StackPanel x:Name="Guests"/>
      <TextBlock Text="Revise as quatro abas. Edite ou remova qualquer trecho, decisão, arquivo ou pendência antes de compartilhar." TextWrapping="Wrap" Margin="0,10,0,7"/>
    </StackPanel>
    <StackPanel DockPanel.Dock="Bottom" Margin="0,10,0,0">
      <TextBlock Text="Pedido para esta continuação" Margin="0,0,0,4"/>
      <TextBox x:Name="Request" AcceptsReturn="True" TextWrapping="Wrap" Height="52" VerticalScrollBarVisibility="Auto"
               AutomationProperties.Name="Pedido para esta continuação" MaxLength="12000"/>
      <CheckBox x:Name="WorkInFolder" Content="Trabalhar na pasta" Foreground="#E1E2EA" Margin="0,9,0,5"/>
      <TextBlock x:Name="ErrorText" Foreground="#F6AA97" TextWrapping="Wrap"/>
      <DockPanel Margin="0,8,0,0">
        <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
          <Button x:Name="Cancel" Content="Cancelar" IsCancel="True" Padding="12,6" Margin="0,0,8,0"/>
          <Button x:Name="Create" Content="Criar continuação" Padding="12,6"/>
        </StackPanel>
        <TextBlock Text="O pedido fica no rascunho até você enviar." VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,8,0"/>
      </DockPanel>
    </StackPanel>
    <TabControl x:Name="ReviewTabs" Background="#242831" BorderBrush="#424752"/>
  </DockPanel>
</Window>
'@
    Convert-BridgeMarkup $markup
    $dialog = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($markup))
    $dialog.Owner = $window
    $dialog.FontFamily = $window.FontFamily
    $dialog.FindName('SourceTitle').Text = $source.Title
    $folderLabel = $dialog.FindName('SourceFolder')
    $folderLabel.Text = $folderLabel.ToolTip = $source.Folder
    $work = $dialog.FindName('WorkInFolder')
    $work.IsChecked = !$source.Native -and [bool] $ProjectMode.IsChecked
    $request = $dialog.FindName('Request')
    $request.Text = Get-BridgeText 'Retome o trabalho com base no contexto revisado. Confira as pendências e proponha o próximo passo.'
    $styles = $window.Resources
    $dialog.FindName('Cancel').Style = $dialog.FindName('Create').Style = $styles['SecondaryButton']
    $guests = [ordered] @{ claude = @('Claude Code', $Claude); codex = @('Codex', $Codex)
        gemini = @('Gemini', $Gemini); qwen = @('Qwen Code', $Qwen); deepseek = @('DeepSeek', $DeepSeek) }
    $choices = @{}
    $active = if (!$source.Native) { @(Get-RoomParticipants) }
    foreach ($harness in $guests.Keys) {
        $name, $picker = $guests[$harness]
        $row = [Windows.Controls.DockPanel]::new()
        $row.Margin = [Windows.Thickness]::new(0,0,0,4)
        $check = [Windows.Controls.CheckBox]::new()
        $check.Content = $name
        $check.Width = 138
        $check.VerticalAlignment = 'Center'
        $check.Foreground = $dialog.Foreground
        $check.IsChecked = $harness -in $active
        $model = [Windows.Controls.ComboBox]::new()
        $model.Style = $styles['ModelPicker']
        $model.IsEditable = $false
        $model.SelectedValuePath = 'Tag'
        [Windows.Automation.AutomationProperties]::SetName($model, (Get-BridgeText 'Modelo de {0}' @($name)))
        foreach ($entry in $picker.Items) { Add-AgentPickerItem $model $entry.Tag $entry.Content }
        $id = Get-ModelId $picker
        if ($id -and $id -notin @($model.Items | ForEach-Object Tag)) { Add-AgentPickerItem $model $id $id }
        $model.SelectedValue = $id
        if (!$model.SelectedItem -and $model.Items.Count) { $model.SelectedIndex = 0 }
        [void] $row.Children.Add($check)
        [void] $row.Children.Add($model)
        [void] $dialog.FindName('Guests').Children.Add($row)
        $choices[$harness] = @{ Active = $check; Model = $model }
    }

    $review = Get-SessionInvitationReview $source.Messages
    $fields = @{}
    foreach ($field in @(@('History','Histórico'), @('Decisions','Decisões'), @('Files','Arquivos'), @('Pending','Pendências'))) {
        $tab = [Windows.Controls.TabItem]::new()
        $tab.Header = Get-BridgeText $field[1]
        $editor = [Windows.Controls.TextBox]::new()
        $editor.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#161920')
        $editor.Foreground = $dialog.Foreground
        $editor.Padding = [Windows.Thickness]::new(8)
        $editor.TextWrapping = 'Wrap'
        $editor.AcceptsReturn = $true
        $editor.VerticalScrollBarVisibility = 'Auto'
        $editor.Text = $review[$field[0]]
        [Windows.Automation.AutomationProperties]::SetName($editor, $tab.Header)
        $fields[$field[0]] = $editor
        $tab.Content = $editor
        [void] $dialog.FindName('ReviewTabs').Items.Add($tab)
    }

    $approved = @{}
    $dialog.FindName('Create').Add_Click({
        $errorText = $dialog.FindName('ErrorText')
        $selected = @($choices.Keys | Where-Object { $choices[$_].Active.IsChecked })
        if (!$selected.Count -or @($selected | Where-Object { !$choices[$_].Model.SelectedItem }).Count) {
            $errorText.Text = Get-BridgeText 'Selecione pelo menos um participante e seu modelo.'
            return
        }
        if (!$request.Text.Trim()) {
            $errorText.Text = Get-BridgeText 'Escreva o pedido para os participantes.'
            return
        }
        $edited = @{}
        foreach ($key in $fields.Keys) { $edited[$key] = $fields[$key].Text }
        $approvedMessage = New-SessionInvitationDraft $request.Text $edited
        if ($approvedMessage.Length -gt $Draft.MaxLength) {
            $errorText.Text = Get-BridgeText 'O contexto e o pedido excedem {0} caracteres. Reduza o texto para continuar.' @($Draft.MaxLength)
            return
        }
        $approved.draft = $approvedMessage
        $approved.permissionProfile = if ($source.Native) { 'harness' } else { $PermissionProfile.SelectedValue }
        foreach ($key in $choices.Keys) {
            $approved["${key}Active"] = $key -in $selected
            $approved["${key}Model"] = [string] $choices[$key].Model.SelectedValue
        }
        foreach ($pair in @(@('claude', $Claude, $ClaudeEffort), @('codex', $Codex, $CodexEffort), @('deepseek', $DeepSeek, $DeepSeekEffort))) {
            if ($approved["$($pair[0])Model"] -eq (Get-ModelId $pair[1])) {
                $approved["$($pair[0])Effort"] = $pair[2].SelectedValue
            } else { $approved["$($pair[0])Effort"] = '' }
        }
        $dialog.DialogResult = $true
    })
    if ($dialog.ShowDialog() -ne $true) { return }
    try {
        $currentId = if ($source.Native) { $state.NativeHistory.Id } elseif (!$state.NativeHistory) { $state.ConversationId }
        if ($currentId -eq $source.Id -and (Open-SessionContinuation $source $approved ([bool] $work.IsChecked))) { return }
    } catch { $state.Notice = $_.Exception.Message; Show-Status }
    $null = [Windows.MessageBox]::Show($window, (Get-BridgeText 'Não foi possível iniciar a continuação na pasta original.'), (Get-BridgeText 'Convidar participantes'))
}

$InviteRoomParticipants.Add_Click({
    $ParticipantsPopup.IsOpen = $false
    Show-SessionInvitation
})
$InviteNativeParticipants.Add_Click({ Show-SessionInvitation })
