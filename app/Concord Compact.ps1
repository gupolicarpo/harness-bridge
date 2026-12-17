function Start-SessionCompaction {
    if (!$CompactSession.IsEnabled) { return $false }
    try { $lock = Open-RoomOperationLock }
    catch {
        $state.Notice = (Get-BridgeText 'Outra janela está usando esta sala. Aguarde a resposta.')
        Show-Status
        return $false
    }

    $job = @{ Lock = $lock; Pending = @{}; Completed = [Collections.Generic.List[string]]::new()
        Errors = [Collections.Generic.List[string]]::new() }
    try {
        $path = (Get-ConversationStem $state.ConversationId) + '.sessions.json'
        $sessions = Read-ConversationPreferences $path
        foreach ($agent in 'claude','codex') {
            if (($agent -eq 'claude' -and !$ClaudeActive.IsChecked) -or
                ($agent -eq 'codex' -and !$CodexActive.IsChecked)) { continue }
            $saved = $sessions.PSObject.Properties | Where-Object { $_.Name -like "$agent|*" -and $_.Value.id } |
                Sort-Object { $_.Value.replyIndex } -Descending | Select-Object -First 1
            if (!$saved) { continue }
            $parts = $saved.Name.Split('|')
            $label = if ($agent -eq 'claude') { 'Claude Code' } else { 'Codex' }
            try {
                $job.Pending[$label] = Start-RoomCall @{ action = 'compact'; agent = $agent
                    model = $parts[3]; session = $saved.Value.id; directory = $directory; workspace = $state.Workspace
                    projectMode = $parts[2] -eq 'True'; nativeTools = $parts -contains 'native' }
            } catch { $job.Errors.Add("$label · $($_.Exception.Message)") }
        }
    } catch { $job.Errors.Add($_.Exception.Message) }
    finally {
        if ($job.Pending.Count) {
            $state.CompactJob = $job
            $state.Notice = ''
        } else {
            $lock.Dispose()
            $state.Notice = if ($job.Errors.Count) { $job.Errors -join ' · ' }
                else { (Get-BridgeText 'Envie uma mensagem para criar uma sessão que possa ser compactada.') }
        }
        Show-Status
    }
    return ($job.Pending.Count -gt 0)
}

function Complete-SessionCompaction {
    $job = $state.CompactJob
    if (!$job) { return }
    foreach ($label in @($job.Pending.Keys)) {
        $call = $job.Pending[$label]
        if (!$call.Process.HasExited -or !$call.Output.IsCompleted) { continue }
        $job.Pending.Remove($label)
        try {
            $result = ConvertFrom-Json -InputObject $call.Output.Result
            if ($result.error) { throw $result.error }
            if (!$result.compacted) { throw (Get-BridgeText 'O harness não confirmou a compactação.') }
            $job.Completed.Add($label)
        } catch { $job.Errors.Add("$label · $($_.Exception.Message)") }
        finally { $call.Process.Dispose() }
    }
    if ($job.Pending.Count) { return }
    $state.CompactJob = $null
    $job.Lock.Dispose()
    $notices = @(
        if ($job.Completed.Count) { (Get-BridgeText 'Contexto compactado em {0}.' @(($job.Completed -join ' e '))) }
        $job.Errors
    )
    $state.Notice = $notices -join ' '
    Show-Status
}
