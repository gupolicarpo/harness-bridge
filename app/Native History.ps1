$nativeHistoryJobs = @{}
$nativeFolderNodes = @{}
$nativeFolderResults = @{}
$nativeFolderSignatures = @{}
$nativeLabels = @{ claude = 'Claude Code'; codex = 'Codex' }
$nativeDrafts = @{}

$nativeSlashCommands = [ordered] @{
    compact = @{ Label = 'Compactar sessão' }
    rename = @{ Label = 'Renomear sessão original' }
    copy = @{ Label = 'Copiar resposta' }
    diff = @{ Label = 'Ver alterações' }
    resume = @{ Label = 'Buscar sessões' }
    refresh = @{ Label = '↻ Atualizar histórico' }
    status = @{ Label = 'Detalhes da sessão original'; Agent = 'codex' }
    terminal = @{ Label = 'Abrir terminal nativo' }
    desktop = @{ Label = 'Abrir esta conversa no Codex Desktop'; Agent = 'codex'; Desktop = $true }
    pet = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    usage = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    'ide-context' = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    memories = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    persistent = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    cloud = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
    'cloud-environment' = @{ Label = 'Codex Desktop'; Agent = 'codex'; Desktop = $true }
}

function Update-NativeCommandMenu([switch] $Open) {
    $text = $NativeDraft.Text
    if ($state.NativeCommandDismissed -ne $text) { $state.NativeCommandDismissed = $null }
    if (!$state.NativeHistory -or $state.NativeTurn -or
        (!$Open -and (!$NativeDraft.IsKeyboardFocusWithin -or $state.NativeCommandDismissed -eq $text)) -or
        $text -notmatch '^\s*/([a-z0-9-]*)$') {
        $NativeCommandPopup.IsOpen = $false
        return
    }

    $prefix = $Matches[1]
    $agent = $state.NativeHistory.NativeAgent
    $NativeCommandList.ItemsSource = @(foreach ($entry in $nativeSlashCommands.GetEnumerator()) {
        if ($entry.Key.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and
            (!$entry.Value.Agent -or $entry.Value.Agent -eq $agent)) {
            [pscustomobject] @{ Command = $entry.Key; Caption = "/$($entry.Key)  ·  $(Get-BridgeText $entry.Value.Label)" }
        }
    })
    $NativeCommandList.SelectedIndex = if ($NativeCommandList.Items.Count) { 0 } else { -1 }
    $NativeCommandPopup.IsOpen = $NativeCommandList.Items.Count -gt 0
}

function Select-NativeCommand([string] $Name) {
    $text = "/$Name"
    $state.NativeCommandDismissed = $text
    $NativeCommandPopup.IsOpen = $false
    $NativeDraft.Text = $text
    $NativeDraft.CaretIndex = $text.Length
    [void] $NativeDraft.Focus()
}

function Handle-NativeCommandKey($Key, $Modifiers) {
    if ($Modifiers -ne [Windows.Input.ModifierKeys]::None) { return $false }
    switch ($Key) {
        'Escape' {
            $state.NativeCommandDismissed = $NativeDraft.Text
            $NativeCommandPopup.IsOpen = $false
        }
        { $_ -in 'Up','Down' } {
            $count = $NativeCommandList.Items.Count
            $step = if ($Key -eq 'Up') { -1 } else { 1 }
            $NativeCommandList.SelectedIndex = ($NativeCommandList.SelectedIndex + $step + $count) % $count
            $NativeCommandList.ScrollIntoView($NativeCommandList.SelectedItem)
        }
        { $_ -in 'Return','Tab' } {
            $name = $NativeCommandList.SelectedItem.Command
            if (!$name -or ($Key -eq 'Return' -and $NativeDraft.Text.Trim() -eq "/$name")) { return $false }
            Select-NativeCommand $name
        }
        default { return $false }
    }
    return $true
}

function Invoke-NativeSlashCommand([string] $Message, $Session) {
    if ($Message -match '^/(?:help)?$') {
        $state.NativeCommandDismissed = $null
        $NativeDraft.Text = '/'
        $NativeDraft.CaretIndex = 1
        [void] $NativeDraft.Focus()
        Update-NativeCommandMenu -Open
        return
    }
    if ($Message -notmatch '^/([a-z][a-z0-9:_-]*)(?:[ \t]+([^\r\n]+))?$') {
        $NativeHistoryStatus.Text = Get-BridgeText 'Comando inválido. Digite / para ver os comandos da sessão.'
        return
    }
    $name = $Matches[1].ToLowerInvariant()
    $argument = ([string] $Matches[2]).Trim()
    $entry = $nativeSlashCommands[$name]
    if (!$entry -or $name -eq 'terminal') {
        $NativeCommandPopup.IsOpen = $false
        if ($name -eq 'terminal') { $NativeDraft.Clear() }
        Show-NativeTerminal $Session $(if ($name -ne 'terminal') { $Message })
        return
    }
    if ($entry.Desktop -and $Session.NativeAgent -eq 'codex') {
        $NativeCommandPopup.IsOpen = $false
        if ($name -eq 'desktop') { $NativeDraft.Clear() }
        Open-NativeCodexDesktop $Session $(if ($name -ne 'desktop') { $Message } else { $argument })
        return
    }
    if (($entry.Agent -and $Session.NativeAgent -ne $entry.Agent) -or
        ($argument -and $name -ne 'rename' -and
         !($name -eq 'copy' -and $argument -match '^[1-9][0-9]{0,3}$') -and
         !($name -eq 'compact' -and $Session.NativeAgent -eq 'claude' -and $argument.Length -le 2000))) {
        $NativeHistoryStatus.Text = Get-BridgeText 'Comando indisponível ou com argumentos inválidos. Digite / para ver os comandos da sessão.'
        return
    }
    if ($name -eq 'compact') {
        return @{ action = 'native-compact'; instructions = $argument }
    }
    if ($name -eq 'rename') {
        if (!$argument) {
            $values = Read-ConcordFields (Get-BridgeText 'Renomear sessão original') @(@{ Key = 'name'; Label = (Get-BridgeText 'Nome da sessão') })
            $argument = [string] $values.name
        }
        $argument = ($argument -replace '\s+', ' ').Trim()
        if (!$argument) { return }
        return @{ action = 'native-rename'; name = $argument.Substring(0, [Math]::Min(130, $argument.Length)) }
    }

    $NativeDraft.Clear()
    switch ($name) {
        'copy' {
            $index = if ($argument) { [int] $argument } else { 1 }
            $replies = @($NativeHistoryMessages.ItemsSource | Where-Object { $_.role -eq 'agent' -and $_.content })
            if ($index -le $replies.Count) {
                try {
                    [Windows.Clipboard]::SetText([string] $replies[$replies.Count - $index].content)
                    $NativeHistoryStatus.Text = Get-BridgeText 'Resposta copiada.'
                } catch { $NativeHistoryStatus.Text = Get-BridgeText 'Não foi possível copiar a resposta.' }
            } else { $NativeHistoryStatus.Text = Get-BridgeText 'Não há resposta para copiar nessa posição.' }
        }
        'diff' {
            if ($Session.Folder -and (Test-Path -LiteralPath $Session.Folder -PathType Container)) {
                Show-ConcordChanges $Session.Folder
            } else { $NativeHistoryStatus.Text = Get-BridgeText 'A pasta original da sessão não está disponível.' }
        }
        'resume' {
            $SessionSidebar.Visibility = 'Visible'
            $nativeFolderNodes[$Session.NativeAgent].IsExpanded = $true
            [void] $SessionSearch.Focus()
        }
        'refresh' { Start-NativeHistoryRead $Session.NativeAgent $Session }
        'status' {
            Show-ConcordText (Get-BridgeText 'Detalhes da sessão original') (
                @($nativeLabels[$Session.NativeAgent], $Session.Title, $Session.Folder, $Session.Id) -join [Environment]::NewLine)
        }
    }
}

function Show-NativeFolder([string] $FolderKey) {
    $folder = $nativeFolderNodes[$FolderKey]
    if (!$folder) { return }
    $archived = $FolderKey.StartsWith('archive:')
    $agent = ($FolderKey -split ':')[-1]
    $result = $nativeFolderResults[$FolderKey]
    $matchingSessions = @($result.sessions | Where-Object { $_ -and (Test-SessionSearch $_.title $_.cwd) })
    $searching = [bool] $SessionSearch.Text.Trim()
    $status = if ($result.error) { Get-BridgeText $result.error }
        elseif (!$result) { (Get-BridgeText 'Carregando sessões…') }
        elseif (!$matchingSessions.Count) { if ($searching) { (Get-BridgeText 'Nenhum resultado') } else { (Get-BridgeText 'Nenhuma sessão recente') } }
    $rows = foreach ($session in $matchingSessions) {
        $key = "${Agent}:$($session.id)"
        [pscustomobject] @{ Session = $session; Key = $key; Pinned = $sidebar.pinned.ContainsKey($key)
            Unread = Test-SessionUnread $key $session.updated }
    }
    $signature = ConvertTo-Json -InputObject @($status, $searching, @($rows)) -Depth 5 -Compress
    if ($signature -ceq $nativeFolderSignatures[$FolderKey]) { return }
    $guard = $state.SyncingTree
    $state.SyncingTree = $true
    try {
        $folder.ItemsSource = [object[]] @(
            if ($status) { New-SessionNode $status }
            $ordered = @($rows | Where-Object Pinned) + @($rows | Where-Object { $_ -and !$_.Pinned })
            foreach ($row in $ordered) {
                $session = $row.Session
                $tag = @{ NativeAgent = $agent; Id = $session.id; Title = $session.title; Folder = $session.cwd; Archived = $archived }
                New-SessionNode $session.title $tag $session.cwd $row.Key $row.Unread $archived
            }
            if (!$searching) { New-SessionNode (Get-BridgeText '↻ Atualizar sessões') @{ NativeAgent = $agent; Refresh = $true; Archived = $archived } }
            if (!$archived) { $nativeFolderNodes["archive:$agent"] }
        )
        $nativeFolderSignatures[$FolderKey] = $signature
        if (!$archived -and $state.NativeHistory -and $state.NativeHistory.NativeAgent -eq $agent) {
            $current = $folder.Items | Where-Object { $_.Tag.Id -eq $state.NativeHistory.Id } | Select-Object -First 1
            if ($current) { $current.IsSelected = $true }
        }
    } finally { $state.SyncingTree = $guard }
}

function Start-NativeHistoryRead([string] $Agent, $Session = $null, [switch] $Quiet, [switch] $Archived) {
    if ($state.SessionManagement) { return }
    $key = if ($Session) { 'history' } elseif ($Archived) { "archive:$Agent" } else { $Agent }
    $previous = $nativeHistoryJobs[$key]
    if ($previous) {
        if (!$Session -or $Quiet) { return }
        if (!$previous.Process.HasExited) { $previous.Process.Kill() }
        $previous.Process.Dispose()
        $nativeHistoryJobs.Remove($key)
    }
    if ($Session) { $state.NextNativeHistoryRead = [DateTime]::UtcNow.AddSeconds(6) }
    try {
        $request = @{ action = 'native-list'; agent = $Agent; directory = $directory; archived = [bool] $Archived }
        if ($Session) { $request.action = 'native-read'; $request.id = $Session.Id }
        $nativeHistoryJobs[$key] = Start-RoomCall $request
        $nativeHistoryJobs[$key].Session = $Session
        $nativeHistoryJobs[$key].Quiet = [bool] $Quiet
        if ($Session) {
            $info = $nativeFolderResults[$Agent].sessions | Where-Object id -eq $Session.Id | Select-Object -First 1
            $nativeHistoryJobs[$key].Updated = [long] $info.updated
        }
        if ($Session -and !$Quiet) { $NativeHistoryStatus.Text = (Get-BridgeText 'Lendo o histórico local…') }
    } catch {
        if ($Session) {
            if (!$Quiet -or !$state.NativeHistoryPayload) { $NativeHistoryStatus.Text = $_.Exception.Message }
        }
        else { $nativeFolderResults[$key] = @{ error = $_.Exception.Message } }
    }
    if (!$Session -and !$nativeHistoryJobs.ContainsKey($key)) { Show-NativeFolder $key }
}

function Sync-OpenNativeHistory {
    $session = $state.NativeHistory
    if (!$session -or $state.NativeTurn -or $state.Reload -or $Sections.SelectedItem -ne $RoomTab -or
        $window.WindowState -eq 'Minimized' -or $nativeHistoryJobs.ContainsKey('history') -or
        [DateTime]::UtcNow -lt $state.NextNativeHistoryRead) { return }
    Start-NativeHistoryRead $session.NativeAgent $session -Quiet
}

function Add-NativeSessionFolders {
    foreach ($agent in 'codex','claude') {
        $folder = New-SessionNode $nativeLabels[$agent] $agent
        $header = [Windows.Controls.StackPanel]::new()
        $header.Orientation = 'Horizontal'
        $icon = [Windows.Controls.TextBlock]::new()
        $icon.FontFamily = [Windows.Media.FontFamily]::new('Segoe MDL2 Assets')
        $icon.Text = [string] [char] 0xE8B7
        $icon.Margin = '0,0,7,0'
        $label = $folder.Header
        $folder.Header = $null
        [void] $header.Children.Add($icon)
        [void] $header.Children.Add($label)
        $folder.Header = $header
        [void] (Add-SessionHeaderPlus $folder $nativeLabels[$agent] $agent {
            $_.Handled = $true
            if ($state.NativeTurn -or $state.SessionManagement) { return }
            $provider = [string] $this.Tag
            $nativeFolderNodes[$provider].IsExpanded = $true
            Show-NativeTerminal @{ NativeAgent = $provider; Folder = $state.Workspace; Title = (Get-BridgeText 'Nova sessão') } ''
        })
        $nativeFolderNodes[$agent] = $folder
        $archiveKey = "archive:$agent"
        $archive = New-SessionNode (Get-BridgeText 'Arquivadas') $archiveKey
        $nativeFolderNodes[$archiveKey] = $archive
        Show-NativeFolder $archiveKey
        $archive.Add_Expanded({
            if ($_.Source -eq $this) { Start-NativeHistoryRead ($this.Tag.Split(':')[-1]) -Archived }
        })
        [void] $SessionTree.Items.Add($folder)
        Show-NativeFolder $agent
        $folder.Add_Expanded({ if ($_.Source -eq $this) { Start-NativeHistoryRead ([string] $this.Tag) } })
    }
}

function Open-NativeSession($Tag) {
    if ($state.NativeTurn -or $state.SessionManagement) { return }
    if ($Tag.Refresh) { Start-NativeHistoryRead $Tag.NativeAgent -Archived:([bool] $Tag.Archived); return }
    if ($Tag.Archived) { return }
    Close-BridgeAgent
    Close-NativeSession
    Stop-RoomSpeech
    $state.NativeHistory = $Tag
    $state.NativeCommandNotice = $null
    $state.NativeCommandDismissed = $null
    $state.NativeHistoryPayload = $null
    $NativeHistoryTitle.Text = $Tag.Title
    $NativeHistoryLocation.Text = if ($Tag.Folder) {
        "$($nativeLabels[$Tag.NativeAgent]) · $($Tag.Folder)"
    } else { $nativeLabels[$Tag.NativeAgent] }
    $NativeHistoryMessages.ItemsSource = $null
    $NativeDraft.Text = [string] $nativeDrafts[$Tag.Id]
    $Sections.SelectedItem = $RoomTab
    $RoomBody.Visibility = 'Collapsed'
    $NativeHistoryPanel.Visibility = 'Visible'
    Start-NativeHistoryRead $Tag.NativeAgent $Tag
    Update-NativeComposer
    Show-Status
}

function Start-NativeSessionManagement($Action) {
    $session = $Action.Session
    $lock = [IO.File]::Open((Join-Path $directory "native-$($session.Id).lock"), 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $state.SessionManagement = Start-RoomCall @{
            action = "native-$($Action.Operation)"; agent = $session.NativeAgent; id = $session.Id; directory = $directory
        }
        $state.SessionManagement.Lock = $lock
        $state.SessionManagement.Action = $Action
    } catch { $lock.Dispose(); throw }
    $state.Notice = Get-BridgeText 'Atualizando sessão…'
    Update-NativeComposer
    Show-Status
}

function Receive-NativeSessionManagement {
    $job = $state.SessionManagement
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $action = $job.Action
    $session = $action.Session
    $agent = $session.NativeAgent
    $state.SessionManagement = $null
    $state.Notice = ''
    $detail = ''
    try {
        $result = ConvertFrom-Json -InputObject $job.Output.Result
        if ($result.error) { throw $result.error }
        if ($result.session -ne $session.Id -or $result.operation -ne $action.Operation) {
            throw (Get-BridgeText 'O harness não confirmou o comando na sessão original.')
        }
        if ($state.NativeHistory.Id -eq $session.Id -and $state.NativeHistory.NativeAgent -eq $agent) {
            Close-NativeSession
        }
        if ($action.Operation -eq 'delete') {
            $sidebar.pinned.Remove($action.Key)
            $sidebar.seen.Remove($action.Key)
            $nativeDrafts.Remove($session.Id)
            Save-SessionSidebar
        }
        foreach ($key in $agent, "archive:$agent") {
            $read = $nativeHistoryJobs[$key]
            if ($read) {
                if (!$read.Process.HasExited) { $read.Process.Kill() }
                $read.Process.Dispose()
                $nativeHistoryJobs.Remove($key)
            }
            if ($nativeFolderResults[$key].sessions) {
                $nativeFolderResults[$key].sessions = @($nativeFolderResults[$key].sessions | Where-Object id -ne $session.Id)
            }
            Show-NativeFolder $key
        }
    } catch { $detail = $_.Exception.Message }
    finally { $job.Process.Dispose(); $job.Lock.Dispose() }
    Start-NativeHistoryRead $agent
    if ($nativeFolderNodes["archive:$agent"].IsExpanded) { Start-NativeHistoryRead $agent -Archived }
    Update-NativeComposer
    Show-Status
    if ($detail) { Show-SessionManagementError $detail }
}

function Close-NativeSession {
    if (!$state.NativeHistory -or $state.NativeTurn) { return }
    $nativeDrafts[$state.NativeHistory.Id] = $NativeDraft.Text
    $NativeCommandPopup.IsOpen = $false
    $state.NativeHistory = $null
    $state.NativeHistoryPayload = $null
    $NativeHistoryMessages.ItemsSource = $null
    $NativeHistoryPanel.Visibility = 'Collapsed'
    $RoomBody.Visibility = 'Visible'
}

function Receive-NativeHistory {
    foreach ($key in @($nativeHistoryJobs.Keys)) {
        $job = $nativeHistoryJobs[$key]
        if (!$job.Process.HasExited -or !$job.Output.IsCompleted) { continue }
        $nativeHistoryJobs.Remove($key)
        try { $result = ConvertFrom-Json -InputObject $job.Output.Result }
        catch { $result = @{ error = (Get-BridgeText 'O harness não retornou um histórico legível.') } }
        finally { $job.Process.Dispose() }
        if ($key -ne 'history') {
            if (!$result.error -or !$nativeFolderResults[$key].sessions) { $nativeFolderResults[$key] = $result }
            Show-NativeFolder $key
            continue
        }
        if ($state.NativeHistory -ne $job.Session -or $state.NativeTurn) { continue }
        $state.NextNativeHistoryRead = [DateTime]::UtcNow.AddSeconds(6)
        if ($result.error) {
            if (!$job.Quiet -or !$state.NativeHistoryPayload) { $NativeHistoryStatus.Text = Get-BridgeText $result.error }
            continue
        }
        $payload = $job.Output.Result
        if ($Sections.SelectedItem -eq $RoomTab -and $window.WindowState -ne 'Minimized') {
            $agent = $job.Session.NativeAgent
            if (Set-SessionSeen "${agent}:$($job.Session.Id)" $job.Updated) { Show-NativeFolder $agent }
        }
        if ($job.Quiet -and $payload -ceq $state.NativeHistoryPayload) { continue }
        $state.NativeHistoryPayload = $payload
        $entries = @($result.messages | Where-Object { $_ })
        foreach ($entry in $entries) {
            if ($entry.role -eq 'user') { $entry.label = Get-BridgeText 'Você' }
        }
        $NativeHistoryMessages.ItemsSource = [object[]] $entries
        Show-Status
        $NativeHistoryStatus.Text = (Get-BridgeText 'Sessão original · Atualização automática · Enter para enviar')
        if (!$entries.Count) { $NativeHistoryStatus.Text = (Get-BridgeText 'Aguardando mensagens de texto · Atualização automática') }
        if ($state.NativeCommandNotice) { $NativeHistoryStatus.Text = $state.NativeCommandNotice }
        if ($entries.Count) { $NativeHistoryMessages.ScrollIntoView($entries[-1]) }
    }
}

function Update-NativeComposer {
    $busy = $state.NativeTurn -or $state.SessionManagement
    $NativeSend.IsEnabled = [bool] ($state.NativeHistory -and !$busy -and $NativeDraft.Text.Trim())
    $NativeDraft.IsReadOnly = $busy
    $RefreshNativeHistory.IsEnabled = $BackToRoom.IsEnabled = $NativeTerminal.IsEnabled = !$busy
}

function Start-NativeTurn {
    if (!$NativeSend.IsEnabled) { return }
    $session = $state.NativeHistory
    $message = $NativeDraft.Text.Trim()
    $state.NativeCommandNotice = $null
    $request = if ($message -match '^/(?:$|[a-z][a-z0-9:_-]*(?:\s|$))') { Invoke-NativeSlashCommand $message $session }
        else { @{ action = 'native-send'; message = $message } }
    if (!$request) { return }
    $NativeCommandPopup.IsOpen = $false
    $request.agent = $session.NativeAgent
    $request.id = $session.Id
    $request.directory = $directory
    if ($request.action -eq 'native-send' -and @($NativeHistoryMessages.ItemsSource).Count -gt 12) {
        $request.historyForLookup = @($NativeHistoryMessages.ItemsSource | Where-Object { $_.role -in 'user','agent' } |
            Select-Object @{ Name = 'role'; Expression = { if ($_.role -eq 'user') { 'user' } else { 'assistant' } } }, label, content)
    }
    $lock = $null
    try {
        $lockPath = Join-Path $directory "native-$($session.Id).lock"
        $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
        $state.NativeTurn = Start-RoomCall $request
        $state.NativeTurn.Lock = $lock
        $state.NativeTurn.Action = $request.action
        $state.NativeTurn.Started = [DateTime]::UtcNow
        $NativeHistoryStatus.Text = switch ($request.action) {
            'native-compact' { (Get-BridgeText 'Compactando contexto da sessão original') + '…' }
            'native-rename' { Get-BridgeText 'Renomeando sessão original…' }
            default { Get-BridgeText '{0} está trabalhando…' @($nativeLabels[$session.NativeAgent]) }
        }
    } catch {
        if ($lock) { $lock.Dispose() }
        $NativeHistoryStatus.Text = (Get-BridgeText 'Não foi possível iniciar o envio. {0}' @(($_.Exception.Message)))
    }
    Update-NativeComposer
    Show-Status
}

function Receive-NativeTurn {
    $job = $state.NativeTurn
    if (!$job -or $job.Terminal) { return }
    $session = $state.NativeHistory
    $finished = $false
    try {
        if ($job.Action -in 'native-compact','native-rename') {
            if (!$job.Process.HasExited -or !$job.Output.IsCompleted) {
                if ($job.Action -eq 'native-compact') {
                    $dots = 1 + ([int] [Math]::Floor(([DateTime]::UtcNow - $job.Started).TotalMilliseconds / 300) % 3)
                    $NativeHistoryStatus.Text = (Get-BridgeText 'Compactando contexto da sessão original') + ('.' * $dots)
                }
                return
            }
            $finished = $true
            $result = ConvertFrom-Json -InputObject $job.Output.Result
            if ($result.error) { throw $result.error }
            if ($result.session -ne $session.Id -or !($result.compacted -or $result.name)) {
                throw (Get-BridgeText 'O harness não confirmou o comando na sessão original.')
            }
            if ($job.Action -eq 'native-rename') {
                $session.Title = $result.name
                $NativeHistoryTitle.Text = $result.name
                Start-NativeHistoryRead $session.NativeAgent
            }
            $NativeDraft.Clear()
            $state.NativeCommandNotice = if ($result.compacted) { Get-BridgeText 'Contexto da sessão original compactado.' }
                else { Get-BridgeText 'Sessão original renomeada.' }
            $NativeHistoryStatus.Text = $state.NativeCommandNotice
            Start-NativeHistoryRead $session.NativeAgent $session -Quiet
            return
        }
        Read-NativeRoomCall $job $nativeLabels[$session.NativeAgent]
        if ($job.Output -or !$job.Process.HasExited) { return }
        $finished = $true
        if ($job.Result.error) { throw $job.Result.error }
        if (!$job.Result.reply -or $job.Result.session -ne $session.Id) { throw (Get-BridgeText 'O harness não confirmou a resposta na sessão original.') }
        $reply = [pscustomobject] @{ role = 'agent'; label = $nativeLabels[$session.NativeAgent]; content = $job.Result.reply }
        $question = [pscustomobject] @{ label = (Get-BridgeText 'Você'); content = $NativeDraft.Text.Trim() }
        $NativeHistoryMessages.ItemsSource = [object[]] @(@($NativeHistoryMessages.ItemsSource | Where-Object { $_ }) + $question + $reply)
        $NativeHistoryMessages.ScrollIntoView($reply)
        $NativeDraft.Clear()
        Read-RoomReply $session.NativeAgent $job.Result.reply
        Start-NativeHistoryRead $session.NativeAgent $session
    } catch {
        $finished = $true
        $state.NativeCommandNotice = Get-BridgeText '{0} Atualize o histórico antes de tentar novamente.' @(($_.Exception.Message))
        $NativeHistoryStatus.Text = $state.NativeCommandNotice
        if (!$job.Process.HasExited) { $job.Process.Kill() }
    } finally {
        if ($finished) {
            $job.Process.Dispose()
            $job.Lock.Dispose()
            $state.NativeTurn = $null
            Update-NativeComposer
            Show-Status
        }
    }
}

$NativeTerminal.Add_Click({ if ($state.NativeHistory -and !$state.NativeTurn) { Show-NativeTerminal $state.NativeHistory '' } })
$NativeSend.Add_Click({ Start-NativeTurn })
$NativeDraft.Add_TextChanged({ Update-NativeComposer; Update-NativeCommandMenu })
$NativeDraft.Add_GotKeyboardFocus({ Update-NativeCommandMenu })
$NativeDraft.Add_LostKeyboardFocus({ $NativeCommandPopup.IsOpen = $false })
$NativeCommandList.Add_PreviewMouseLeftButtonDown({
    $item = [Windows.Controls.ItemsControl]::ContainerFromElement($NativeCommandList, $_.OriginalSource)
    if ($item) {
        $_.Handled = $true
        Select-NativeCommand $item.Content.Command
    }
})
$NativeDraft.Add_PreviewKeyDown({
    if ($_.Key -eq 'Return' -and $_.IsRepeat) { $_.Handled = $true; return }
    if ($NativeCommandPopup.IsOpen -and (Handle-NativeCommandKey $_.Key ([Windows.Input.Keyboard]::Modifiers))) {
        $_.Handled = $true
        return
    }
    if (Test-ChatSendKey $_.Key ([Windows.Input.Keyboard]::Modifiers)) {
        $_.Handled = $true
        Start-NativeTurn
    }
})
$RefreshNativeHistory.Add_Click({
    if ($state.NativeHistory) { Start-NativeHistoryRead $state.NativeHistory.NativeAgent $state.NativeHistory }
})
$BackToRoom.Add_Click({ Close-NativeSession; Sync-SessionTree })
