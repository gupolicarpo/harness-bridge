$roomSlashCommands = [ordered] @{
    model = @{ Label = 'Escolher participantes, modelos e esforço' }
    effort = @{ Label = 'Escolher participantes, modelos e esforço'; Action = 'model' }
    compact = @{ Label = 'Compactar sessão'; Harnesses = @('claude','codex','gemini'); Any = $true; Args = 'session' }
    new = @{ Label = 'Nova sessão'; Args = 'text' }
    clear = @{ Label = 'Nova sessão'; Action = 'new' }
    rename = @{ Label = 'Renomear sala'; Args = 'text' }
    resume = @{ Label = 'Buscar sessões' }
    copy = @{ Label = 'Copiar resposta'; Args = 'index' }
    diff = @{ Label = 'Ver alterações' }
    mcp = @{ Label = 'Abrir configurações de MCPs' }
    skills = @{ Label = 'Abrir configurações de skills'; Action = 'mcp' }
    permissions = @{ Label = 'Permissões da sala' }
    context = @{ Label = 'Abrir fontes e contexto da sala'; Harnesses = @('claude','gemini') }
    status = @{ Label = 'Ver configuração atual da sala'; Harnesses = @('claude','codex') }
    doctor = @{ Label = 'Diagnóstico de conexão do Bridge'; Harnesses = @('claude') }
    mention = @{ Label = 'Selecionar arquivos para a mensagem'; Harnesses = @('codex') }
    projects = @{ Label = 'Abrir pasta de projeto no Bridge'; Harnesses = @('gemini') }
    email = @{ Label = 'Pesquisar e-mails'; Complete = $true }
    web = @{ Label = 'Pesquisa Web'; Complete = $true }
}

function Get-RoomParticipants {
    if ($ClaudeActive.IsChecked) { 'claude' }
    if ($CodexActive.IsChecked) { 'codex' }
    if ($GeminiActive.IsChecked) { 'gemini' }
    if ($QwenActive.IsChecked) { 'qwen' }
    if ($DeepSeekActive.IsChecked) { 'deepseek' }
}

function Test-RoomCommandAvailable($Command, [string[]] $Participants) {
    if (!$Command.Harnesses) { return $true }
    if (!$Participants.Count) { return $false }
    if ($Command.Any) { return [bool] @($Participants | Where-Object { $_ -in $Command.Harnesses }).Count }
    foreach ($participant in $Participants) {
        if ($participant -notin $Command.Harnesses) { return $false }
    }
    return $true
}

function Update-RoomCommandMenu([switch] $Open) {
    $text = $Draft.Text
    if ($state.RoomCommandDismissed -ne $text) { $state.RoomCommandDismissed = $null }
    if (!$Send.IsEnabled -or $state.AgentView -or $state.NativeHistory -or $Sections.SelectedItem -ne $RoomTab -or
        (!$Open -and (!$Draft.IsKeyboardFocusWithin -or $state.RoomCommandDismissed -eq $text)) -or
        $text -notmatch '^\s*/([a-z0-9-]*)$') {
        $RoomCommandPopup.IsOpen = $false
        return
    }

    $prefix = $Matches[1]
    $participants = @(Get-RoomParticipants)
    $key = $prefix + ':' + ($participants -join ',')
    if ($state.RoomCommandKey -ne $key) {
        $RoomCommandList.ItemsSource = @(foreach ($entry in $roomSlashCommands.GetEnumerator()) {
            if ($entry.Key.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and
                (Test-RoomCommandAvailable $entry.Value $participants)) {
                [pscustomobject] @{ Command = $entry.Key; Caption = "/$($entry.Key)  ·  $(Get-BridgeText $entry.Value.Label)" }
            }
        })
        $state.RoomCommandKey = $key
        $RoomCommandList.SelectedIndex = if ($RoomCommandList.Items.Count) { 0 } else { -1 }
    }
    $RoomCommandPopup.IsOpen = $RoomCommandList.Items.Count -gt 0
}

function Select-RoomCommand([string] $Name) {
    $entry = $roomSlashCommands[$Name]
    if (!$entry -or !(Test-RoomCommandAvailable $entry @(Get-RoomParticipants))) { return }
    $text = "/$Name"
    if ($entry.Complete) { $text += ' ' }
    $state.RoomCommandDismissed = $text
    $RoomCommandPopup.IsOpen = $false
    $Draft.Text = $text
    $Draft.CaretIndex = $text.Length
    [void] $Draft.Focus()
}

function Handle-RoomCommandKey($Key, $Modifiers) {
    if ($Modifiers -ne [Windows.Input.ModifierKeys]::None) { return $false }
    switch ($Key) {
        'Escape' {
            $state.RoomCommandDismissed = $Draft.Text
            $RoomCommandPopup.IsOpen = $false
        }
        { $_ -in 'Up','Down' } {
            $count = $RoomCommandList.Items.Count
            if (!$count) { return $false }
            $step = if ($Key -eq 'Up') { -1 } else { 1 }
            $RoomCommandList.SelectedIndex = ($RoomCommandList.SelectedIndex + $step + $count) % $count
            $RoomCommandList.ScrollIntoView($RoomCommandList.SelectedItem)
        }
        { $_ -in 'Return','Tab' } {
            if (!$RoomCommandList.SelectedItem) { return $false }
            $name = $RoomCommandList.SelectedItem.Command
            if ($Key -eq 'Return' -and $Draft.Text.Trim() -eq "/$name") { return $false }
            Select-RoomCommand $name
        }
        default { return $false }
    }
    return $true
}

function Test-ChatSendKey($Key, $Modifiers) {
    return ($Key -eq 'Return' -and $Modifiers -in 'None','Control')
}

function Invoke-RoomSlashCommand([string] $Text) {
    if ($Text -match '^/(?:help)?$') {
        $Draft.Text = '/'
        $Draft.CaretIndex = 1
        [void] $Draft.Focus()
        Update-RoomCommandMenu -Open
        return
    }

    if ($Text -notmatch '^/([a-z][a-z0-9-]*)(?:\s+([\s\S]+))?$') { return }
    $name = $Matches[1].ToLowerInvariant()
    $argument = [string] $Matches[2]
    $entry = $roomSlashCommands[$name]
    if (!$entry -or ($argument -and $entry.Args -ne 'text' -and
        !($entry.Args -eq 'session' -and $argument -eq 'session') -and
        !($entry.Args -eq 'index' -and $argument -match '^[1-9][0-9]{0,3}$'))) {
        $state.Notice = Get-BridgeText 'Comando indisponível ou com argumentos inválidos. Envie /help para ver os comandos da sala.'
        Show-Status
        return
    }
    if (!(Test-RoomCommandAvailable $entry @(Get-RoomParticipants))) {
        $state.Notice = Get-BridgeText 'O comando /{0} está indisponível com os participantes selecionados.' @($name)
        Show-Status
        return
    }

    $action = if ($entry.Action) { $entry.Action } else { $name }
    if ($action -eq 'compact') {
        $Draft.Clear()
        [void] (Start-SessionCompaction)
        return
    }
    $Draft.Clear()
    $state.Notice = ''
    switch ($action) {
        'model' {
            $ParticipantsPopup.IsOpen = $true
            [void] $ClaudeActive.Focus()
        }
        'new' { New-RoomSession -Name $argument }
        'rename' {
            if (!$argument) {
                $values = Read-ConcordFields (Get-BridgeText 'Renomear sala') @(@{ Key = 'name'; Label = (Get-BridgeText 'Nome da sessão') })
                $argument = [string] $values.name
            }
            $argument = ($argument -replace '\s+', ' ').Trim()
            if (!$argument) { return }
            $argument = $argument.Substring(0, [Math]::Min(70, $argument.Length))
            try {
                Save-ConversationPreferences -Name $argument
                $ConversationPicker.SelectedItem.Content = $argument
                Sync-SessionTree
            } catch { $state.Notice = $_.Exception.Message }
        }
        'resume' {
            $SessionSidebar.Visibility = 'Visible'
            [void] $SessionSearch.Focus()
        }
        'copy' {
            $index = if ($argument) { [int] $argument } else { 1 }
            $replies = @($state.History | Where-Object { $_.role -in 'claude','codex','gemini','qwen','deepseek' -and $_.content })
            if ($index -le $replies.Count) {
                try {
                    [Windows.Clipboard]::SetText([string] $replies[$replies.Count - $index].content)
                    $state.Notice = Get-BridgeText 'Resposta copiada.'
                } catch { $state.Notice = Get-BridgeText 'Não foi possível copiar a resposta.' }
            } else { $state.Notice = Get-BridgeText 'Não há resposta para copiar nessa posição.' }
        }
        'diff' { Show-ConcordChanges $state.Workspace }
        'mcp' { Show-BridgeSettings ($(if ($name -eq 'mcp') { 'mcp' } else { 'skills' })) }
        'permissions' {
            Set-ConcordContextVisible $true
            [void] $PermissionProfile.Focus()
            $PermissionProfile.IsDropDownOpen = $true
        }
        'context' { Set-ConcordContextVisible $true }
        'status' {
            Set-ConcordContextVisible $true
            [void] $ParticipantsButton.Focus()
            $ParticipantsPopup.IsOpen = $true
        }
        'doctor' { Start-ConnectionDiagnostics }
        'mention' { $AttachFile.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent)) }
        'projects' { Choose-RoomWorkspace }
    }
    Show-Status
}
