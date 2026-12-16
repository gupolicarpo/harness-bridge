function Format-ConnectionDiagnostics($Result, $Job) {
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("Pasta  $($Job.Workspace)")
    $lines.Add("Conversa  $($Job.Conversation)")
    $lines.Add('')
    $lines.Add('Contas e conectores')
    foreach ($agent in 'claude','codex') {
        $label = if ($agent -eq 'claude') { 'Claude Code' } else { 'Codex' }
        $account = $Result.catalog.$agent
        $status = if (!$account.signedIn) { 'login da assinatura não confirmado' }
            elseif ($account.error) { 'login da assinatura confirmado, catálogo indisponível' }
            else { "login da assinatura confirmado, $(@($account.models).Count) modelos no catálogo nativo" }
        $lines.Add("• $label  |  $status")
    }
    $status = if ($Result.antigravity.signedIn) { 'CLI instalado, login reconhecido pelo CLI' }
        elseif ($Result.antigravity.installed) { 'CLI instalado, login não confirmado' }
        else { 'CLI não detectado' }
    $lines.Add("• Antigravity  |  $status. Integração pendente.")
    $lines.Add('• DeepSeek  |  Integração pendente. Uso pela assinatura ainda não confirmado.')
    $lines.Add('')
    $lines.Add('Ferramentas na sala')
    if ($Job.NativeTools) {
        $mode = 'Ferramentas nativas selecionadas. O inventário é confirmado quando o harness responde a um envio.'
    } elseif ($Job.ProjectMode) {
        $mode = 'Ferramentas nativas desativadas. A sala limita as ferramentas e a configuração pessoal.'
    } else { $mode = 'Modo conversa selecionado.' }
    $lines.Add("• Seletor da sala  |  $mode")
    if ($Job.ProjectMode -and $Job.PermissionProfile) {
        $lines.Add("• Permissões selecionadas  |  $($Job.PermissionProfile)")
    }
    if ($Result.files -contains '.concord/WORK_STATE.json') {
        $lines.Add('• Concord MCP  |  A pasta tem o arquivo de estado. O uso do MCP depende da etapa e da configuração da sala.')
    }
    $lines.Add('')
    $lines.Add('Arquivos encontrados na pasta')
    if ($Result.files.Count) {
        foreach ($file in $Result.files) { $lines.Add("• $file") }
    } else {
        $lines.Add('• Nenhum dos arquivos ou diretórios verificados foi encontrado.')
    }
    $lines.Add('A presença indica que o caminho existe. O carregamento pelo harness ainda precisa ser verificado.')
    $lines.Add('')
    $lines.Add('Envio mais recente registrado nesta conversa')
    if ($Job.Dispatch) {
        $lines.Add("• $($Job.Dispatch.Entries.Count) pedidos encaminhados aos conectores")
        foreach ($entry in $Job.Dispatch.Entries) {
            $phase = if ($entry.Phase -eq 1) { 'Resposta' } else { 'Réplica' }
            $attempts = if ($null -ne $entry.Attempts) { "  |  Tentativas no CLI: $($entry.Attempts)" }
            $lines.Add("  $phase  |  $($entry.Label)  |  $($entry.Outcome)$attempts")
            if ($entry.PermissionProfile) { $lines.Add("    Permissões  |  $($entry.PermissionProfile)") }
            if ($entry.NativeTools) {
                foreach ($list in @(
                    @{ Key = 'tools'; Label = 'Ferramentas' },
                    @{ Key = 'mcp'; Label = 'MCPs' },
                    @{ Key = 'plugins'; Label = 'Plugins' },
                    @{ Key = 'skills'; Label = 'Skills' },
                    @{ Key = 'instructions'; Label = 'Arquivos de instruções' }
                )) {
                    $values = $entry.Inventory.($list.Key)
                    $names = if ($null -eq $values) { 'Não informado pelo harness' }
                        elseif ($values.Count) { $values -join ', ' }
                        else { 'Nenhum informado' }
                    $lines.Add("    $($list.Label)  |  $names")
                }
            }
        }
        $lines.Add('A contagem é local. O diagnóstico não mede tokens ou cobrança.')
    } else {
        $lines.Add('• Nenhum envio registrado.')
    }
    $lines.Add('')
    $lines.Add('Esta verificação consulta login, catálogo e arquivos. Nenhuma mensagem é enviada aos modelos.')
    return ($lines -join [Environment]::NewLine)
}

function Start-ConnectionDiagnostics {
    if ($state.DiagnosticJob) { return }
    try {
        $job = Start-RoomCall @{ action = 'diagnostics'; directory = $directory; workspace = $state.Workspace }
        $job.Workspace = $state.Workspace
        $job.Conversation = $RoomTitle.Text
        $job.ProjectMode = [bool] $ProjectMode.IsChecked
        $permission = $PermissionProfile.SelectedValue
        $job.PermissionProfile = $PermissionProfile.SelectedItem.Content
        $job.NativeTools = $job.ProjectMode -and ($permission -in 'harness','review','workspace' -or
            ($permission -eq 'default' -and [bool] $NativeTools.IsChecked))
        $job.Dispatch = if ($state.Round) { @{ Entries = $state.Round.Dispatch.ToArray() } } else { $state.LastDispatch }
        $state.DiagnosticJob = $job
        Show-Status
    } catch {
        Show-ConcordText 'Diagnóstico de conexão' 'A verificação não pôde ser iniciada.'
    }
}

function Complete-ConnectionDiagnostics {
    $job = $state.DiagnosticJob
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $state.DiagnosticJob = $null
    try {
        $result = ConvertFrom-Json -InputObject $job.Output.Result
        if ($result.error -or !$result.catalog) { throw 'Relatório indisponível.' }
        $report = Format-ConnectionDiagnostics $result $job
    } catch {
        $report = 'A verificação terminou sem um relatório. Tente novamente.'
    } finally {
        $job.Process.Dispose()
        Show-Status
    }
    Show-ConcordText 'Diagnóstico de conexão' $report
}
