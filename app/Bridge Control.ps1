$bridgeIdentity = [Security.Principal.WindowsIdentity]::GetCurrent().User
$bridgePipeName = "HarnessBridge.Control.$($bridgeIdentity.Value)"
$bridgePipeSecurity = [IO.Pipes.PipeSecurity]::new()
$bridgePipeSecurity.SetAccessRuleProtection($true, $false)
$bridgePipeSecurity.AddAccessRule([IO.Pipes.PipeAccessRule]::new(
    $bridgeIdentity, [IO.Pipes.PipeAccessRights]::FullControl, [Security.AccessControl.AccessControlType]::Allow))
$bridgeControl = @{ Pipe = $null; Task = $null; Stage = ''; Deadline = [datetime]::MinValue; ListenAfter = [datetime]::MinValue }
$bridgeParticipants = [ordered]@{
    claude = @{ Toggle = $ClaudeActive; Model = $Claude; Effort = $ClaudeEffort }
    codex = @{ Toggle = $CodexActive; Model = $Codex; Effort = $CodexEffort }
    gemini = @{ Toggle = $GeminiActive; Model = $Gemini }
    qwen = @{ Toggle = $QwenActive; Model = $Qwen }
    deepseek = @{ Toggle = $DeepSeekActive; Model = $DeepSeek; Effort = $DeepSeekEffort }
}

function Close-BridgeControl {
    if ($bridgeControl.Pipe) { $bridgeControl.Pipe.Dispose() }
    $bridgeControl.Pipe = $bridgeControl.Task = $bridgeControl.Reader = $null
    $bridgeControl.Stage = ''
}

function Get-BridgeControlState {
    $participants = foreach ($name in $bridgeParticipants.Keys) {
        $agent = $bridgeParticipants[$name]
        @{
            id = $name; active = [bool] $agent.Toggle.IsChecked; model = Get-ModelId $agent.Model
            models = @($agent.Model.Items | ForEach-Object { @{ id = [string] $_.Tag; label = [string] $_.Content } })
            effort = $agent.Effort.SelectedValue; efforts = @($agent.Effort.Items | ForEach-Object Tag)
        }
    }
    @{
        workspace = $state.Workspace; room = $state.ConversationId; title = $RoomTitle.Text
        nativeSession = $state.NativeHistory.Id; nativeAgent = $state.NativeHistory.NativeAgent
        busy = [bool] (!$ConversationPicker.IsEnabled -or $state.Recording)
        pending = @($state.Round.Pending.Keys | Where-Object { $_ })
        status = if ($state.AgentView) { $AgentConversationStatus.Text } else { $StatusLine.Text }
        nativeStatus = $NativeHistoryStatus.Text; agentView = $state.AgentView; agentSession = [string] $state.AgentSession
        projectMode = [bool] $ProjectMode.IsChecked; permission = $PermissionProfile.SelectedValue
        followUp = [int] $ReplyRounds.SelectedValue -gt 0; replyRounds = [int] $ReplyRounds.SelectedValue; delegationEnabled = [bool] $DelegationEnabled.IsChecked; participants = @($participants)
        attachments = @($state.Attachments | ForEach-Object name)
        diagnosticsReady = [bool] $state.LastConnectionDiagnostics
        agentsMenuOpen = [bool] ($AgentFolder.IsVisible -and $AgentFolder.IsExpanded)
    }
}

function Assert-BridgeControlIdle {
    if (!$ConversationPicker.IsEnabled -or $state.Recording) {
        throw 'Aguarde a operação em andamento na janela do Bridge.'
    }
}

function Assert-BridgeControlRoom($ArgsObject) {
    if ($state.NativeHistory -or $state.AgentView -or $state.Workspace -ine $ArgsObject.workspace -or $state.ConversationId -cne $ArgsObject.room) {
        throw 'A sala ativa mudou. Consulte bridge_status antes de continuar.'
    }
}

function Invoke-BridgeControl($Request) {
    $argsObject = $Request.arguments
    if ($Request.action -notin 'status','list','read','diagnostics-result','project-status','logs') { Assert-BridgeControlIdle }
    switch ($Request.action) {
        'status' { return Get-BridgeControlState }
        'logs' { return @{ path = $bridgeLogPath; entries = @(Get-BridgeLogTail) } }
        'patreon-storage-check' { return Get-PatreonStorageStatus }
        'list' {
            return @{
                rooms = @($ConversationPicker.Items | Where-Object { !$sidebar.archived.ContainsKey((Get-BridgeSessionKey $_.Tag)) } | ForEach-Object { @{
                    id = [string] $_.Tag; title = [string] $_.Content; parent = $state.ConversationParents[$_.Tag]
                    pinned = $sidebar.pinned.ContainsKey((Get-BridgeSessionKey $_.Tag))
                } })
                codex = @($nativeFolderResults.codex.sessions | Where-Object { $_ })
                claude = @($nativeFolderResults.claude.sessions | Where-Object { $_ })
                loading = @($nativeHistoryJobs.Keys | Where-Object { $_ })
            }
        }
        'read' {
            $limit = if ($argsObject.limit) { [Math]::Min(40, [Math]::Max(1, [int] $argsObject.limit)) } else { 12 }
            $items = if ($state.AgentView) { @($AgentConversationMessages.ItemsSource) }
                elseif ($state.NativeHistory) { @($NativeHistoryMessages.ItemsSource) } else { $state.History }
            return @{
                room = $state.ConversationId; nativeSession = $state.NativeHistory.Id; workspace = $state.Workspace; agentView = $state.AgentView
                status = if ($state.AgentView) { $AgentConversationStatus.Text }
                    elseif ($state.NativeHistory) { $NativeHistoryStatus.Text } else { $StatusLine.Text }
                messages = @($items | Where-Object { $_ } | Select-Object -Last $limit | ForEach-Object {
                    $body = [string] $_.content
                    @{ role = $_.role; label = $_.label; content = $body.Substring(0, [Math]::Min(4000, $body.Length)); truncated = $body.Length -gt 4000 }
                })
            }
        }
        'workspace' {
            $folderPath = [string] $argsObject.path
            if ($folderPath -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)' -or ![IO.Directory]::Exists($folderPath)) {
                throw 'Informe o caminho absoluto de uma pasta existente.'
            }
            $folder = (Resolve-Path -LiteralPath $folderPath).Path
            Choose-RoomWorkspace -FolderPath $folder
            if ($state.Workspace -ine $folder) { throw $state.Notice }
        }
        'new-room' {
            if ([string]::IsNullOrWhiteSpace($argsObject.name)) { throw 'Informe o nome da sala.' }
            New-RoomSession -Name $argsObject.name.Trim() -Sub:([bool] $argsObject.sub)
            $Sections.SelectedItem = $RoomTab
        }
        'open-room' {
            if ($state.Workspace -ine $argsObject.workspace) { throw 'A pasta ativa mudou. Consulte bridge_status.' }
            $item = $ConversationPicker.Items | Where-Object Tag -CEQ $argsObject.room | Select-Object -First 1
            if (!$item -or $sidebar.archived.ContainsKey((Get-BridgeSessionKey $item.Tag))) { throw 'A sala ativa não existe nesta pasta.' }
            Close-NativeSession
            $ConversationPicker.SelectedItem = $item
            $Sections.SelectedItem = $RoomTab
        }
        'pin-room' {
            if ($state.Workspace -ine $argsObject.workspace) { throw 'A pasta ativa mudou. Consulte bridge_status.' }
            $item = $ConversationPicker.Items | Where-Object Tag -CEQ $argsObject.room | Select-Object -First 1
            if (!$item) { throw 'A sala não existe nesta pasta.' }
            $key = Get-BridgeSessionKey $item.Tag
            if ($argsObject.pinned) { $sidebar.pinned[$key] = $true }
            else { $sidebar.pinned.Remove($key) }
            Save-SessionSidebar
            Sync-SessionSidebar
            return @{ room = $item.Tag; pinned = $sidebar.pinned.ContainsKey($key) }
        }
        'refresh-native' {
            if ($argsObject.agent -notin 'claude','codex') { throw 'Harness inválido.' }
            Start-NativeHistoryRead $argsObject.agent
        }
        'open-native' {
            if ($argsObject.agent -notin 'claude','codex') { throw 'Harness inválido.' }
            $entry = $nativeFolderResults[$argsObject.agent].sessions | Where-Object id -CEQ $argsObject.session | Select-Object -First 1
            if (!$entry) { throw 'Atualize o catálogo desse harness e escolha uma sessão da lista.' }
            Open-NativeSession @{ NativeAgent = $argsObject.agent; Id = $entry.id; Title = $entry.title; Folder = $entry.cwd; Updated = $entry.updated }
        }
        'send-native' {
            if (!$state.NativeHistory -or $state.NativeHistory.Id -cne $argsObject.session -or $state.NativeHistory.NativeAgent -cne $argsObject.agent) {
                throw 'A sessão nativa ativa mudou. Consulte bridge_status antes de enviar.'
            }
            if ($NativeDraft.Text.Trim() -and $NativeDraft.Text -cne $argsObject.message) { throw 'A sessão tem um rascunho diferente na janela.' }
            if ($argsObject.message.Trim() -match '^/(?:$|[a-z][a-z0-9:_-]*(?:\s|$))' -and
                $argsObject.message.Trim() -notmatch '^/(?:compact(?:\s[^\r\n]+)?|rename[ \t]+[^\r\n]+)$') {
                throw (Get-BridgeText 'Execute este comando pela caixa de mensagem do Bridge.')
            }
            $NativeDraft.Text = $argsObject.message
            Start-NativeTurn
            if (!$state.NativeTurn) { throw $NativeHistoryStatus.Text }
        }
        'configure' {
            Assert-BridgeControlRoom $argsObject
            $changes = @($argsObject.participants | Where-Object { $_ })
            foreach ($change in $changes) {
                if (!$bridgeParticipants.Contains($change.id)) { throw 'Participante inválido.' }
                $agent = $bridgeParticipants[$change.id]
                if ($change.model -and ($change.model -notmatch '^[a-z0-9][a-z0-9._-]{0,100}(?:\[1m\])?$')) { throw 'Modelo inválido.' }
                if ($change.effort) {
                    if (!$agent.Effort) { throw 'Este participante não oferece seletor de esforço.' }
                    $modelName = if ($change.model) { $change.model } else { Get-ModelId $agent.Model }
                    $levels = @($state.Models[$change.id] | Where-Object { $_.id -eq $modelName -or $_.resolvedId -eq $modelName } | ForEach-Object efforts)
                    if ($change.effort -cne 'default' -and $change.effort -cnotin $levels) { throw 'Esforço não oferecido pelo modelo.' }
                }
            }
            foreach ($change in $changes) {
                $agent = $bridgeParticipants[$change.id]
                if ($change.model) { Select-ConversationModel $agent.Model $change.model }
                if ($null -ne $change.active) { $agent.Toggle.IsChecked = [bool] $change.active }
                if ($change.effort) {
                    Update-EffortPicker $change.id $agent.Model $agent.Effort
                    if ($change.effort -ceq 'default') { $agent.Effort.SelectedIndex = 0 }
                    else { $agent.Effort.SelectedValue = $change.effort }
                }
            }
            if ($null -ne $argsObject.projectMode) { $ProjectMode.IsChecked = [bool] $argsObject.projectMode }
            if ($null -ne $argsObject.replyRounds) { $ReplyRounds.SelectedIndex = [Math]::Max(0, [Math]::Min(5, [int] $argsObject.replyRounds)) }
            elseif ($null -ne $argsObject.followUp) { $ReplyRounds.SelectedIndex = [int] [bool] $argsObject.followUp }
            if ($null -ne $argsObject.delegationEnabled) { $DelegationEnabled.IsChecked = [bool] $argsObject.delegationEnabled }
            Save-ConversationPreferences
            Show-Status
        }
        'attach' {
            Assert-BridgeControlRoom $argsObject
            $paths = @($argsObject.paths)
            foreach ($path in $paths) {
                if ($path -notmatch '^(?:[a-zA-Z]:[\\/]|\\\\)' -or ![IO.File]::Exists($path)) { throw 'Informe arquivos existentes por caminho absoluto.' }
            }
            Add-RoomFiles $paths
        }
        'send' {
            Assert-BridgeControlRoom $argsObject
            if ($Draft.Text.Trim() -and $Draft.Text -cne $argsObject.message) { throw 'A sala tem um rascunho diferente na janela.' }
            if ($state.Attachments.Count -and !$argsObject.includeAttachments) { throw 'Esta sala tem anexos. Confirme includeAttachments para enviá-los.' }
            if ($argsObject.message.Trim() -match '^/compact(?:\s+session)?$') { throw 'Use bridge_compact para compactar.' }
            if ((Test-RoomSlashCommand $argsObject.message) -and $argsObject.message.Trim() -notmatch '^/(?:web|email)(?:\s|$)') {
                throw (Get-BridgeText 'Execute este comando pela caixa de mensagem do Bridge.')
            }
            $Draft.Text = $argsObject.message
            if (!$Send.IsEnabled) { throw $StatusLine.Text }
            Submit-RoomMessage
            if ($argsObject.message.Trim() -match '^/web(?:\s|$)') {
                if (!$state.WebJob -and $argsObject.message.Trim() -ne '/web') { throw $state.WebNotice }
            } elseif (!$state.Round -and !$state.MailJob) { throw $state.Notice }
        }
        'send-moderation' {
            if ($state.AgentView -cne 'discord-review' -or $state.Workspace -ine $argsObject.workspace -or
                $null -eq $argsObject.session -or [string] $state.AgentSession -cne [string] $argsObject.session) {
                throw 'A sessão de moderação ativa mudou. Consulte bridge_status antes de continuar.'
            }
            $message = ([string] $argsObject.message).Trim()
            if (!$message -or $message.Length -gt 2000) { throw 'Digite uma mensagem de até 2.000 caracteres.' }
            if ($AgentConversationDraft.Text.Trim() -and $AgentConversationDraft.Text.Trim() -cne $message) {
                throw 'A sessão de moderação tem um rascunho diferente na janela.'
            }
            $AgentConversationDraft.Text = $message
            if (!$AgentConversationSend.IsEnabled) { throw 'O envio está indisponível na sessão de moderação.' }
            $AgentConversationSend.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
        }
        'email-connect' {
            Show-BridgeMailMenu ([string] $argsObject.provider)
            if ($state.MailJob.Mode -ne 'connect') { throw $state.Notice }
        }
        'compact' {
            Assert-BridgeControlRoom $argsObject
            if (!(Start-SessionCompaction)) { throw $state.Notice }
        }
        'diagnostics' {
            if ($state.DiagnosticJob) { throw 'O diagnóstico já está em andamento.' }
            $state.LastConnectionDiagnostics = $null
            Start-ConnectionDiagnostics -Quiet
            if (!$state.DiagnosticJob) { throw 'Não foi possível iniciar o diagnóstico.' }
        }
        'diagnostics-result' {
            return @{ running = [bool] $state.DiagnosticJob; report = $state.LastConnectionDiagnostics }
        }
        'project-refresh' {
            if ($state.Workspace -ine $argsObject.workspace) { throw 'A pasta ativa mudou. Consulte bridge_status.' }
            Start-WorkspaceAction snapshot $null Snapshot
        }
        'project-status' {
            return @{
                workspace = $dashboardState.Root; running = [bool] $dashboardState.Job; notice = $dashboardState.Notice
                agents = @($dashboardState.Data.agents | Where-Object { $_ } | Select-Object id,kind,promptable)
                tasks = @($dashboardState.Data.tasks | Where-Object { $_ } | Select-Object -First 100 task_id,title,status)
            }
        }
        'view' {
            switch ($argsObject.view) {
                'credentials' { Show-BridgeSettings 'credentials' }
                'room' { Close-BridgeAgent; Close-NativeSession; $Sections.SelectedItem = $RoomTab }
                'web-research' { Open-BridgeAgent 'web' }
                'email' { Open-BridgeAgent 'email' }
                'project' { $Sections.SelectedItem = $WorkspaceTab }
                'context' { Set-ConcordContextVisible $true }
                'agents' {
                    if ($SessionSidebar.Visibility -ne 'Visible') {
                        if ($RoomShell.ActualWidth -lt 1050) { Set-ConcordContextVisible $false }
                        Set-ConcordSessionsVisible $true
                        Sync-SessionSidebar
                    }
                    $AgentFolder.IsExpanded = $true
                    $AgentFolder.BringIntoView()
                }
            }
        }
        'window' {
            switch ($argsObject.mode) {
                'show' { $window.WindowState = 'Normal'; [void] $window.Activate() }
                'minimize' { $window.WindowState = 'Minimized' }
                'reload' {
                    Start-AppReload
                    if (!$state.Reload) { throw 'Não foi possível iniciar a atualização da janela.' }
                }
            }
        }
        default { throw 'Ação desconhecida.' }
    }
    return Get-BridgeControlState
}

function Receive-BridgeControl {
    try {
        if (!$bridgeControl.Pipe) {
            if ([datetime]::UtcNow -lt $bridgeControl.ListenAfter) { return }
            $bridgeControl.Pipe = [IO.Pipes.NamedPipeServerStream]::new($bridgePipeName, [IO.Pipes.PipeDirection]::InOut,
                1, [IO.Pipes.PipeTransmissionMode]::Byte, [IO.Pipes.PipeOptions]::Asynchronous, 65536, 65536, $bridgePipeSecurity)
            $bridgeControl.Task = $bridgeControl.Pipe.WaitForConnectionAsync()
            $bridgeControl.Stage = 'connect'
            return
        }
        if (!$bridgeControl.Task.IsCompleted) {
            if ($bridgeControl.Stage -ne 'connect' -and [datetime]::UtcNow -gt $bridgeControl.Deadline) { Close-BridgeControl }
            return
        }
        $value = $bridgeControl.Task.GetAwaiter().GetResult()
        switch ($bridgeControl.Stage) {
            'connect' {
                $bridgeControl.Reader = [IO.StreamReader]::new($bridgeControl.Pipe, [Text.Encoding]::UTF8, $false, 4096, $true)
                $bridgeControl.Task = $bridgeControl.Reader.ReadLineAsync()
                $bridgeControl.Deadline = [datetime]::UtcNow.AddSeconds(5)
                $bridgeControl.Stage = 'read'
            }
            'read' {
                if (!$value) { Close-BridgeControl; return }
                try {
                    if ($value.Length -gt 65536) { throw 'Pedido MCP muito grande.' }
                    $result = @{ value = Invoke-BridgeControl (ConvertFrom-Json -InputObject $value) }
                } catch { $result = @{ error = $_.Exception.Message } }
                $json = (ConvertTo-Json -InputObject $result -Depth 10 -Compress) + "`n"
                $bytes = [Text.Encoding]::UTF8.GetBytes($json)
                $bridgeControl.Task = $bridgeControl.Pipe.WriteAsync($bytes, 0, $bytes.Length)
                $bridgeControl.Deadline = [datetime]::UtcNow.AddSeconds(5)
                $bridgeControl.Stage = 'write'
            }
            'write' { Close-BridgeControl }
        }
    } catch {
        Close-BridgeControl
        $bridgeControl.ListenAfter = [datetime]::UtcNow.AddSeconds(1)
    }
}
