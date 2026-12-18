function Get-RoomSessionMode([switch] $Restricted) {
    $project = [bool] $ProjectMode.IsChecked
    $permission = if ($Restricted) { 'read-only' } elseif ($project) { [string] $PermissionProfile.SelectedValue } else { 'default' }
    return @{ ProjectMode = $project; PermissionProfile = $permission
        Isolated = $project -and !$Restricted -and [bool] $IsolatedWorktrees.IsChecked
        NativeTools = $project -and ($permission -in 'harness','review','workspace' -or
            ($permission -eq 'default' -and [bool] $NativeTools.IsChecked)) }
}

function Get-RoomSessionExtensions {
    $path = $state.HistoryPath + '.extensions.json'
    $extensions = @(foreach ($entry in (Read-ConversationPreferences $path)) { if ($entry) { $entry } })
    $defaults = @(foreach ($entry in (Read-ConversationPreferences $bridgeExtensionsPath)) { if ($entry) { $entry } })
    $key = if ($defaults.Count -or $extensions.Count) {
        $bytes = if ($defaults.Count) {
            $entries = [ordered] @{}
            foreach ($entry in $defaults) { $entries["$($entry.kind):$($entry.name)"] = $entry }
            foreach ($entry in $extensions) {
                $id = "$($entry.kind):$($entry.name)"
                if (!$entries.Contains($id)) { $entries[$id] = $entry }
            }
            $extensions = @($entries.Values)
            [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $extensions -Depth 4 -Compress))
        } else { [IO.File]::ReadAllBytes($path) }
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            [BitConverter]::ToString($sha.ComputeHash([byte[]] $bytes)).Replace('-', '')
        } finally { $sha.Dispose() }
    }
    return @{ Extensions = $extensions; ExtensionKey = $key }
}

function Get-RoomSessionKey($Agent, $Phase, $Model, $Effort, $Mode) {
    $key = @($Agent, $Phase, $Mode.ProjectMode, $Model, $Effort) -join '|'
    if ($Mode.NativeTools) { $key += '|native' }
    if ($Mode.Isolated) { $key += '|worktree' }
    if ($Mode.PermissionProfile -ne 'default') { $key += "|$($Mode.PermissionProfile)" }
    if ($Agent -in 'claude','codex','gemini' -and $Mode.ExtensionKey) { $key += "|$($Mode.ExtensionKey)" }
    return $key
}

function Start-SessionCompaction {
    if (!$CompactSession.IsEnabled) {
        $state.Notice = Get-BridgeText 'Selecione Claude Code, Codex ou Gemini para compactar o contexto.'
        Show-Status
        return $false
    }
    try { $lock = Open-RoomOperationLock }
    catch {
        $state.Notice = (Get-BridgeText 'Outra janela está usando esta sala. Aguarde a resposta.')
        Show-Status
        return $false
    }

    $job = @{ Lock = $lock; Pending = @{}; Completed = [Collections.Generic.List[string]]::new()
        SessionKeys = @{}; Sessions = $null; Path = $null; Clock = [Diagnostics.Stopwatch]::StartNew()
        Missing = [Collections.Generic.List[string]]::new(); Skipped = ''; Errors = [Collections.Generic.List[string]]::new() }
    try {
        $path = (Get-ConversationStem $state.ConversationId) + '.sessions.json'
        $sessions = Read-ConversationPreferences $path
        $job.Sessions = $sessions
        $job.Path = $path
        $unsupported = @(if ($QwenActive.IsChecked) { 'Qwen' }; if ($DeepSeekActive.IsChecked) { 'DeepSeek' })
        if ($unsupported.Count) {
            $job.Skipped = Get-BridgeText 'Ignorado na compactação: {0}.' @(($unsupported -join ', '))
        }
        $mode = Get-RoomSessionMode
        $mode.ExtensionKey = (Get-RoomSessionExtensions).ExtensionKey
        $onlyCodex = $CodexActive.IsChecked -and !$ClaudeActive.IsChecked -and !$GeminiActive.IsChecked -and
            !$QwenActive.IsChecked -and !$DeepSeekActive.IsChecked
        $targets = @(
            if ($ClaudeActive.IsChecked) { @{ Agent = 'claude'; Label = 'Claude Code'; Model = Get-ModelId $Claude; Effort = $ClaudeEffort.SelectedValue } }
            if ($CodexActive.IsChecked) { @{ Agent = 'codex'; Label = 'Codex'; Model = Get-ModelId $Codex; Effort = $CodexEffort.SelectedValue } }
            if ($GeminiActive.IsChecked) { @{ Agent = 'gemini'; Label = 'Gemini'; Model = Get-ModelId $Gemini } }
        )
        foreach ($target in $targets) {
            $agent = $target.Agent
            $label = $target.Label
            $phase = if ($agent -eq 'codex' -and $onlyCodex -and $mode.ProjectMode) { 2 } else { 1 }
            $key = Get-RoomSessionKey $agent $phase $target.Model $target.Effort $mode
            $saved = if ($sessions) { $sessions.PSObject.Properties[$key] }
            if (!$saved.Value.id) {
                $job.Missing.Add($label)
                continue
            }
            try {
                $copy = if ($mode.Isolated) { Get-AgentWorktree $state.Workspace $state.ConversationId $agent }
                if ($mode.Isolated -and !$copy) {
                    $job.Missing.Add($label)
                    continue
                }
                $job.Pending[$label] = Start-RoomCall @{ action = 'compact'; agent = $agent
                    model = $target.Model; session = $saved.Value.id; directory = $directory; workspace = if ($copy) { $copy.Folder } else { $state.Workspace }
                    projectMode = $mode.ProjectMode; nativeTools = $mode.NativeTools }
                $job.SessionKeys[$label] = $key
            } catch { $job.Errors.Add("$label · $($_.Exception.Message)") }
        }
    } catch { $job.Errors.Add($_.Exception.Message) }
    finally {
        if ($job.Pending.Count) {
            $state.CompactJob = $job
            $state.Notice = ''
        } else {
            $lock.Dispose()
            $state.Notice = Get-SessionCompactionNotice $job
        }
        Show-Status
    }
    return ($job.Pending.Count -gt 0)
}

function Complete-SessionCompaction {
    $job = $state.CompactJob
    if (!$job) { return }
    $activeDot = [int] [Math]::Floor($job.Clock.ElapsedMilliseconds / 230) % $CompactProgress.Children.Count
    for ($index = 0; $index -lt $CompactProgress.Children.Count; $index++) {
        $CompactProgress.Children[$index].Opacity = if ($index -eq $activeDot) { 1.0 } else { 0.3 }
    }
    foreach ($label in @($job.Pending.Keys)) {
        $call = $job.Pending[$label]
        if (!$call.Process.HasExited -or !$call.Output.IsCompleted) { continue }
        $job.Pending.Remove($label)
        try {
            $result = ConvertFrom-Json -InputObject $call.Output.Result
            if ($result.error) { throw (Get-BridgeText $result.error) }
            if (!$result.compacted) { throw (Get-BridgeText 'O harness não confirmou a compactação.') }
            $job.Completed.Add($label)
            $saved = $job.Sessions.PSObject.Properties[$job.SessionKeys[$label]].Value
            $saved.PSObject.Properties.Remove('tokenUsage')
        } catch { $job.Errors.Add("$label · $($_.Exception.Message)") }
        finally { $call.Process.Dispose() }
    }
    if ($job.Pending.Count) { return }
    $state.CompactJob = $null
    try {
        if ($job.Completed.Count) { Write-ConversationFile $job.Path (ConvertTo-Json $job.Sessions -Depth 6 -Compress) }
    } catch { $job.Errors.Add($_.Exception.Message) }
    finally { $job.Lock.Dispose() }
    $state.Notice = Get-SessionCompactionNotice $job
    Show-Status
}

function Get-SessionCompactionNotice($Job) {
    $notices = @(
        if ($Job.Completed.Count) { Get-BridgeText 'Contexto compactado em {0}.' @(($Job.Completed -join ', ')) }
        if ($Job.Missing.Count) {
            Get-BridgeText 'Nenhum contexto salvo com os modelos e ajustes atuais de {0}. Envie uma mensagem na sala e aguarde a resposta antes de compactar.' @(($Job.Missing -join ', '))
        }
        $Job.Errors
        if ($Job.Skipped) { $Job.Skipped }
    )
    return ($notices -join ' ')
}

function Update-RoomTokenUsage {
    if ($state.AgentView -or $state.NativeHistory -or $Sections.SelectedItem -ne $RoomTab) {
        $RoomTokenUsage.Visibility = 'Collapsed'
        return
    }
    $targets = @(
        if ($ClaudeActive.IsChecked) { @{ Agent = 'claude'; Label = 'Claude Code'; Model = Get-ModelId $Claude; Effort = $ClaudeEffort.SelectedValue } }
        if ($CodexActive.IsChecked) { @{ Agent = 'codex'; Label = 'Codex'; Model = Get-ModelId $Codex; Effort = $CodexEffort.SelectedValue } }
        if ($GeminiActive.IsChecked) { @{ Agent = 'gemini'; Label = 'Gemini'; Model = Get-ModelId $Gemini } }
        if ($QwenActive.IsChecked) { @{ Agent = 'qwen'; Label = 'Qwen'; Model = Get-ModelId $Qwen } }
        if ($DeepSeekActive.IsChecked) { @{ Agent = 'deepseek'; Label = 'DeepSeek'; Model = Get-ModelId $DeepSeek; Effort = $DeepSeekEffort.SelectedValue } }
    )
    if (!$targets.Count) { $RoomTokenUsage.Visibility = 'Collapsed'; return }
    $path = (Get-ConversationStem $state.ConversationId) + '.sessions.json'
    $mode = Get-RoomSessionMode
    $refreshKey = @($path, [IO.File]::GetLastWriteTimeUtc($path).Ticks,
        [IO.File]::GetLastWriteTimeUtc($state.HistoryPath + '.extensions.json').Ticks,
        [IO.File]::GetLastWriteTimeUtc($bridgeExtensionsPath).Ticks,
        $mode.ProjectMode, $mode.PermissionProfile, $mode.NativeTools
        foreach ($target in $targets) { $target.Agent; $target.Model; $target.Effort }) -join '|'
    if ($refreshKey -cne $state.TokenUsageKey) {
        $state.TokenUsageKey = $refreshKey
        $mode.ExtensionKey = (Get-RoomSessionExtensions).ExtensionKey
        $sessions = Read-ConversationPreferences $path
        $culture = [Globalization.CultureInfo]::GetCultureInfo($(if ($bridgeLanguage -eq 'pt') { 'pt-BR' } else { 'en-US' }))
        $labels = foreach ($target in $targets) {
            $phase = if ($target.Agent -eq 'codex' -and $targets.Count -eq 1 -and $mode.ProjectMode) { 2 } else { 1 }
            $key = Get-RoomSessionKey $target.Agent $phase $target.Model $target.Effort $mode
            $saved = if ($sessions) { $sessions.PSObject.Properties[$key].Value }
            $usage = $saved.tokenUsage
            $label = $target.Label
            if ($null -ne $usage.used -and $usage.limit -gt 0) {
                $used = ([long] $usage.used).ToString('N0', $culture)
                $limit = ([long] $usage.limit).ToString('N0', $culture)
                $left = [Math]::Max(0L, ([long] $usage.limit - [long] $usage.used)).ToString('N0', $culture)
                Get-BridgeText '{0} {1}/{2} ({3} livres)' @($label, $used, $limit, $left)
            } elseif ($null -ne $usage.used) {
                Get-BridgeText '{0} {1} em uso (limite indisponível)' @($label, (([long] $usage.used).ToString('N0', $culture)))
            } elseif ($null -ne $usage.turn) {
                Get-BridgeText '{0} {1} na última rodada' @($label, (([long] $usage.turn).ToString('N0', $culture)))
            } elseif (!$saved.id) {
                Get-BridgeText '{0} aguarda primeira resposta' @($label)
            } elseif ($target.Agent -in 'claude','codex','gemini' -and !$usage) {
                Get-BridgeText '{0} mede na próxima resposta' @($label)
            } else {
                Get-BridgeText '{0} sem medição disponível' @($label)
            }
        }
        $RoomTokenUsage.Text = (Get-BridgeText 'Contexto (tokens)') + ' · ' + ($labels -join '  ·  ')
    }
    $RoomTokenUsage.ToolTip = Get-BridgeText 'Última medição do harness nesta sala. O espaço livre usa o limite informado pelo modelo. Alguns harnesses só informam o consumo da última rodada.'
    $RoomTokenUsage.Visibility = 'Visible'
}
