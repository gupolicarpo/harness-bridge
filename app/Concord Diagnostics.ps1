function Format-ConnectionDiagnostics($Result, $Job) {
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add("Pasta  $($Job.Workspace)")
    $lines.Add("Conversa  $($Job.Conversation)")
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Contas e conectores'))
    foreach ($agent in 'claude','codex') {
        $label = if ($agent -eq 'claude') { 'Claude Code' } else { 'Codex' }
        $account = $Result.catalog.$agent
        $status = if (!$account.signedIn) { (Get-BridgeText 'login da assinatura não confirmado') }
            elseif ($account.error) { (Get-BridgeText 'login da assinatura confirmado, catálogo indisponível') }
            else { (Get-BridgeText 'login da assinatura confirmado, {0} modelos no catálogo nativo' @((@($account.models).Count))) }
        $lines.Add("• $label  |  $status")
    }
    $status = if ($Result.antigravity.signedIn) { (Get-BridgeText 'CLI instalado, login reconhecido pelo CLI') }
        elseif ($Result.antigravity.installed) { (Get-BridgeText 'CLI instalado, login não confirmado') }
        else { (Get-BridgeText 'CLI não detectado') }
    $lines.Add((Get-BridgeText '• Antigravity  |  {0}' @($status)))
    $lines.Add((Get-BridgeText '• DeepSeek  |  Integração pendente. Uso pela assinatura ainda não confirmado.'))
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Ferramentas na sala'))
    if ($Job.NativeTools) {
        $mode = (Get-BridgeText 'Ferramentas nativas selecionadas. O inventário é confirmado quando o harness responde a um envio.')
    } elseif ($Job.ProjectMode) {
        $mode = (Get-BridgeText 'Ferramentas nativas desativadas. A sala limita as ferramentas e a configuração pessoal.')
    } else { $mode = (Get-BridgeText 'Modo conversa selecionado.') }
    $lines.Add((Get-BridgeText '• Seletor da sala  |  {0}' @($mode)))
    if ($Job.ProjectMode -and $Job.PermissionProfile) {
        $lines.Add((Get-BridgeText '• Permissões selecionadas  |  {0}' @(($Job.PermissionProfile))))
    }
    if ($Result.files -contains '.concord/WORK_STATE.json') {
        $lines.Add('• Concord MCP  |  A pasta tem o arquivo de estado. O uso do MCP depende da etapa e da configuração da sala.')
    }
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Arquivos encontrados na pasta'))
    if ($Result.files.Count) {
        foreach ($file in $Result.files) { $lines.Add("• $file") }
    } else {
        $lines.Add((Get-BridgeText '• Nenhum dos arquivos ou diretórios verificados foi encontrado.'))
    }
    $lines.Add((Get-BridgeText 'A presença indica que o caminho existe. O carregamento pelo harness ainda precisa ser verificado.'))
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Envio mais recente registrado nesta conversa'))
    if ($Job.Dispatch) {
        $lines.Add((Get-BridgeText '• {0} pedidos encaminhados aos conectores' @(($Job.Dispatch.Entries.Count))))
        foreach ($entry in $Job.Dispatch.Entries) {
            $phase = if ($entry.Phase -eq 1) { (Get-BridgeText 'Resposta') } else { (Get-BridgeText 'Réplica') }
            $attempts = if ($null -ne $entry.Attempts) { (Get-BridgeText '  |  Tentativas no CLI: {0}' @(($entry.Attempts))) }
            $lines.Add("  $phase  |  $($entry.Label)  |  $($entry.Outcome)$attempts")
            if ($entry.PermissionProfile) { $lines.Add((Get-BridgeText '    Permissões  |  {0}' @(($entry.PermissionProfile)))) }
            if ($entry.NativeTools) {
                foreach ($list in @(
                    @{ Key = 'tools'; Label = (Get-BridgeText 'Ferramentas') },
                    @{ Key = 'mcp'; Label = 'MCPs' },
                    @{ Key = 'plugins'; Label = 'Plugins' },
                    @{ Key = 'skills'; Label = 'Skills' },
                    @{ Key = 'instructions'; Label = (Get-BridgeText 'Arquivos de instruções') }
                )) {
                    $values = $entry.Inventory.($list.Key)
                    $names = if ($null -eq $values) { (Get-BridgeText 'Não informado pelo harness') }
                        elseif ($values.Count) { $values -join ', ' }
                        else { (Get-BridgeText 'Nenhum informado') }
                    $lines.Add("    $($list.Label)  |  $names")
                }
            }
        }
        $lines.Add((Get-BridgeText 'A contagem é local. O diagnóstico não mede tokens ou cobrança.'))
    } else {
        $lines.Add((Get-BridgeText '• Nenhum envio registrado.'))
    }
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Esta verificação consulta login, catálogo e arquivos. Nenhuma mensagem é enviada aos modelos.'))
    return ($lines -join [Environment]::NewLine)
}

function Start-ConnectionDiagnostics([switch] $Quiet) {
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
        $job.Quiet = [bool] $Quiet
        $state.DiagnosticJob = $job
        Show-Status
    } catch {
        if ($Quiet) { throw }
        Show-ConcordText (Get-BridgeText 'Diagnóstico de conexão') (Get-BridgeText 'A verificação não pôde ser iniciada.')
    }
}

function Complete-ConnectionDiagnostics {
    $job = $state.DiagnosticJob
    if (!$job -or !$job.Process.HasExited -or !$job.Output.IsCompleted) { return }
    $state.DiagnosticJob = $null
    try {
        $result = ConvertFrom-Json -InputObject $job.Output.Result
        if ($result.error -or !$result.catalog) { throw (Get-BridgeText 'Relatório indisponível.') }
        $report = Format-ConnectionDiagnostics $result $job
    } catch {
        $report = (Get-BridgeText 'A verificação terminou sem um relatório. Tente novamente.')
    } finally {
        $job.Process.Dispose()
        Show-Status
    }
    $state.LastConnectionDiagnostics = $report
    if (!$job.Quiet) { Show-ConcordText (Get-BridgeText 'Diagnóstico de conexão') $report }
}
