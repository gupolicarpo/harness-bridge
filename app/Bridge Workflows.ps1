$workflowView = @{ Workspace = ''; Root = ''; Updating = $false }
$workflowSteps = @(
    @{ Title = 'Planejar'; Default = 'claude'; Prompt = 'Inspect the project as needed without editing files. Return only JSON with a summary string and a tasks array of actionable subtask strings, in the language of the user. Each subtask should be implementable by one agent. Include relevant verification steps.' }
    @{ Title = 'Implementar'; Default = 'codex'; Prompt = 'Implement only the assigned, approved subtask. Verify your changes locally with the available tools. Report what changed, checks performed, and any blockers.' }
    @{ Title = 'Revisar'; Default = 'claude'; Prompt = 'Review the current files and the implementation report against the task. Identify actionable findings and unverified behavior. Do not edit files.' }
)

function Get-WorkflowModels([string] $Harness) {
    switch ($Harness) {
        'gemini' { $picker = $Gemini }
        'claude' { $picker = $Claude }
        'codex' { $picker = $Codex }
    }
    $catalog = @($picker.Items | ForEach-Object { @{ id = [string] $_.Tag; name = [string] $_.Content } })
    if ($Harness -eq 'gemini') { return (Get-SpecialistGeminiModels $catalog) }
    foreach ($item in $catalog) {
        $model = $state.Models[$Harness] | Where-Object id -eq $item.id | Select-Object -First 1
        $item.efforts = @($model.efforts | Where-Object { $_ } | Select-Object -Unique)
        $item
    }
}

function Set-WorkflowPickers($Step, [string] $ModelId, [string] $Effort) {
    $Step.Models = @(Get-WorkflowModels $Step.Harness.SelectedItem.Tag)
    if ($Step.Title -eq 'Subtarefa' -and $ModelId -and $ModelId -notin $Step.Models.id) {
        $Step.Models += @{ id = $ModelId; name = $ModelId; efforts = @($Effort) }
    }
    $Step.Model.Items.Clear()
    foreach ($model in $Step.Models) { Add-AgentPickerItem $Step.Model $model.id $model.name }
    $Step.Model.SelectedValue = $ModelId
    if (!$Step.Model.SelectedItem -and $Step.Model.Items.Count) { $Step.Model.SelectedIndex = 0 }
    Set-WorkflowEffort $Step $Effort
}

function Set-WorkflowEffort($Step, [string] $Preferred) {
    $model = $Step.Models | Where-Object id -eq $Step.Model.SelectedItem.Tag | Select-Object -First 1
    $levels = @($model.efforts | Where-Object { $_ })
    $Step.Effort.Items.Clear()
    if (!$model.variants) { Add-AgentPickerItem $Step.Effort '' (Get-BridgeText 'Padrão') }
    foreach ($level in $levels) {
        $label = if ($effortLabels.ContainsKey($level)) { $effortLabels[$level] } else { $level }
        Add-AgentPickerItem $Step.Effort $level $label
    }
    if ($model.variants -and !$Preferred -and $model.variants.medium) { $Preferred = 'medium' }
    $Step.Effort.SelectedValue = $Preferred
    if (!$Step.Effort.SelectedItem -and $Step.Effort.Items.Count) { $Step.Effort.SelectedIndex = 0 }
    $Step.Effort.IsEnabled = $Step.Effort.Items.Count -gt 1
}

function Get-WorkflowChoice($Step) {
    $id = [string] $Step.Model.SelectedItem.Tag
    $effort = [string] $Step.Effort.SelectedItem.Tag
    $model = $Step.Models | Where-Object id -eq $id | Select-Object -First 1
    @{
        harness = [string] $Step.Harness.SelectedItem.Tag; family = $id
        model = if ($model.variants) { $model.variants[$effort] } else { $id }
        effort = $effort; label = [string] $Step.Model.SelectedItem.Content
    }
}

function Get-WorkflowChoices {
    foreach ($step in $workflowSteps) { Get-WorkflowChoice $step }
}

function Update-WorkflowCatalog($Choices) {
    if (!$Choices) { $Choices = @(Get-WorkflowChoices) }
    $workflowView.Updating = $true
    try {
        for ($i = 0; $i -lt $workflowSteps.Count; $i++) {
            $step = $workflowSteps[$i]
            $choice = $Choices[$i]
            $step.Harness.SelectedValue = $choice.harness
            if (!$step.Harness.SelectedItem) { $step.Harness.SelectedValue = $step.Default }
            Set-WorkflowPickers $step $choice.family $choice.effort
        }
    } finally { $workflowView.Updating = $false }
}

function Read-WorkflowAvailability([string] $Root) {
    $path = Join-Path $Root 'availability.json'
    if ([IO.File]::Exists($path)) { return (Read-ConversationPreferences $path).enabled -eq $true }
    return [IO.File]::Exists((Join-Path $Root 'settings.json'))
}

function Sync-WorkflowAvailability {
    $workflowView.AvailabilityWorkspace = $state.Workspace
    $workflowView.AvailabilityRoot = (Get-RoomHistoryPath $state.Workspace) + '.workflows'
    $workflowView.Enabled = Read-WorkflowAvailability $workflowView.AvailabilityRoot
    $workflowView.SyncingToggle = $true
    try { $WorkflowToggle.IsChecked = $workflowView.Enabled }
    finally { $workflowView.SyncingToggle = $false }
}

function Set-ProjectWorkflowAvailability([bool] $Enabled) {
    if ($workflowView.SyncingToggle) { return }
    $lock = $null
    try {
        $root = $workflowView.AvailabilityRoot
        [void] [IO.Directory]::CreateDirectory($root)
        $lock = [IO.File]::Open((Join-Path $root 'workflow.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        Write-ConversationFile (Join-Path $root 'availability.json') (ConvertTo-Json -InputObject @{ enabled = $Enabled })
        $WorkflowStatus.Text = ''
    } catch { $WorkflowStatus.Text = $_.Exception.Message }
    finally {
        if ($lock) { $lock.Dispose() }
        Sync-WorkflowAvailability
        Show-Status
    }
}

function Update-WorkflowControls([bool] $Idle) {
    if ($workflowView.AvailabilityWorkspace -ine $state.Workspace) { Sync-WorkflowAvailability }
    $enabled = $workflowView.Enabled
    $ready = $enabled -and $Idle -and !($state.Catalog -and $workflowView.PendingChoices)
    $WorkflowToggle.IsEnabled = $Idle
    $WorkflowDisabledHint.Visibility = if ($enabled) { 'Collapsed' } else { 'Visible' }
    $WorkflowPlan.IsEnabled = $enabled -and $Idle -and !$state.Catalog
    $WorkflowConfiguration.Visibility = if ($enabled) { 'Visible' } else { 'Collapsed' }
    $WorkflowConfiguration.IsEnabled = $ready
    $RunWorkflow.IsEnabled = $ready -and [bool] $WorkflowDraft.Text.Trim()
    $RoomToWorkflow.IsEnabled = $enabled -and $Idle
    $RoomToWorkflow.Visibility = if ($enabled) { 'Visible' } else { 'Collapsed' }
}

function Show-WorkflowHistory {
    $item = $WorkflowRuns.SelectedItem
    if (!$item) {
        Sync-WorkflowPlan $null
        $WorkflowHistory.Text = Get-BridgeText 'Nenhuma execução neste projeto.'
        return
    }
    $run = Read-ConversationPreferences $item.path
    Sync-WorkflowPlan $run
    if (!$run) { return }
    $status = $run.status
    if ($status -eq 'Em andamento' -and !$state.Workflow) {
        try {
            $lock = [IO.File]::Open((Join-Path $workflowView.Root 'workflow.lock'), 'Open', 'ReadWrite', 'None')
            $lock.Dispose()
            $status = 'Execução interrompida'
        } catch { }
    }
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add((Get-BridgeText $status))
    $lines.Add('')
    $lines.Add((Get-BridgeText 'Tarefa'))
    $lines.Add($run.task)
    if ($run.context) {
        $lines.Add('')
        $lines.Add((Get-BridgeText 'Contexto da sala'))
        foreach ($message in $run.context) { $lines.Add("$($message.label): $($message.content)") }
    }
    for ($i = 0; $i -lt $workflowSteps.Count; $i++) {
        $choice = $run.choices[$i]
        $stage = $run.stages[$i]
        $effort = if ($choice.effort -and $effortLabels.ContainsKey($choice.effort)) { $effortLabels[$choice.effort] }
            elseif ($choice.effort) { $choice.effort } else { Get-BridgeText 'Padrão' }
        $lines.Add('')
        $title = Get-BridgeText $workflowSteps[$i].Title
        if ($i -eq 1 -and $run.tasks.Count) { $lines.Add($title) }
        else { $lines.Add("$title · $($specialistHarnessNames[$choice.harness]) · $($choice.label) · $effort") }
        $lines.Add((Get-BridgeText $stage.status))
        if ($i -eq 0 -and $run.planSummary) { $lines.Add($run.planSummary) }
        elseif ($stage.reply) { $lines.Add($stage.reply) }
        if ($stage.error) { $lines.Add($stage.error) }
        if ($i -eq 1) {
            $number = 0
            foreach ($part in $run.tasks) {
                $number++
                $partEffort = if ($part.choice.effort -and $effortLabels.ContainsKey($part.choice.effort)) { $effortLabels[$part.choice.effort] }
                    else { Get-BridgeText 'Padrão' }
                $lines.Add('')
                $lines.Add("$number. $($part.text)")
                $lines.Add("$($specialistHarnessNames[$part.choice.harness]) · $($part.choice.label) · $partEffort · $((Get-BridgeText $part.status))")
                if ($part.reply) { $lines.Add($part.reply) }
                if ($part.error) { $lines.Add($part.error) }
            }
        }
    }
    $WorkflowHistory.Text = $lines -join [Environment]::NewLine
}

function Refresh-WorkflowRuns([string] $SelectId) {
    if (!$SelectId) { $SelectId = $WorkflowRuns.SelectedItem.id }
    $items = @(Get-ChildItem -LiteralPath $workflowView.Root -File -Filter 'run-*.json' -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | ForEach-Object {
            $record = Read-ConversationPreferences $_.FullName
            if ($record) {
                $task = ($record.task -replace '\s+', ' ').Trim()
                if ($task.Length -gt 65) { $task = $task.Substring(0,65) + '…' }
                [pscustomobject] @{ id = $record.id; path = $_.FullName; label = "$($record.started) · $task" }
            }
        })
    $workflowView.Refreshing = $true
    try {
        $WorkflowRuns.ItemsSource = [object[]] $items
        $selected = $items | Where-Object id -eq $SelectId | Select-Object -First 1
        if ($selected) { $WorkflowRuns.SelectedItem = $selected }
        elseif ($items.Count) { $WorkflowRuns.SelectedIndex = 0 }
    } finally { $workflowView.Refreshing = $false }
    Show-WorkflowHistory
}

function Open-WorkflowProject {
    Sync-WorkflowAvailability
    if ($workflowView.Workspace -ine $state.Workspace) {
        $workflowView.Workspace = $state.Workspace
        $workflowView.Root = (Get-RoomHistoryPath $state.Workspace) + '.workflows'
        $WorkflowFolder.Text = $state.Workspace
        $WorkflowDraft.Clear()
        $WorkflowContext.ItemsSource = $null
        $WorkflowContextPanel.Visibility = 'Collapsed'
        $WorkflowStatus.Text = ''
        $saved = Read-ConversationPreferences (Join-Path $workflowView.Root 'settings.json')
        if (!$saved.choices) { $saved = @{ choices = @($workflowSteps | ForEach-Object { @{ harness = $_.Default } }) } }
        $workflowView.PendingChoices = if (!$state.CatalogLoaded) { $saved.choices }
        Update-WorkflowCatalog $saved.choices
    }
    Refresh-WorkflowRuns
    Update-WorkflowControls ([bool] $ConversationPicker.IsEnabled)
}

function Save-WorkflowRun($Job) {
    Write-ConversationFile $Job.Path (ConvertTo-Json -InputObject $Job.Record -Depth 7)
    if ($WorkflowRuns.SelectedItem.id -eq $Job.Record.id) { Show-WorkflowHistory }
}

function Get-SuggestedWorkflowTasks([string] $Reply, $DefaultChoice, $Record) {
    $text = $Reply.Trim()
    if ($text -match '(?s)^\s*```(?:json)?\s*(.*?)\s*```\s*$') { $text = $Matches[1] }
    $plan = try { ConvertFrom-Json -InputObject $text -ErrorAction Stop } catch { $null }
    if ($plan.summary -is [string]) { $Record.planSummary = $plan.summary }
    foreach ($task in $plan.tasks) {
        if ($task -is [string] -and $task.Trim()) {
            @{ text = $task.Trim(); choice = $DefaultChoice; status = 'Aguardando'; reply = ''; error = '' }
        }
    }
}

function Add-WorkflowTaskRow($Task) {
    $choice = $Task.choice
    $row = @{ Title = 'Subtarefa'; Container = [Windows.Controls.StackPanel]::new() }
    $row.Container.Margin = '0,0,0,9'
    $row.Text = [Windows.Controls.TextBox]::new()
    $row.Text.AcceptsReturn = $true
    $row.Text.TextWrapping = 'Wrap'
    $row.Text.MinHeight = 42
    $row.Text.MaxHeight = 140
    $row.Text.VerticalScrollBarVisibility = 'Auto'
    $row.Text.Margin = '0,0,0,4'
    $row.Text.Text = [string] $Task.text
    [Windows.Automation.AutomationProperties]::SetName($row.Text, (Get-BridgeText 'Subtarefa'))
    [void] $row.Container.Children.Add($row.Text)
    $fields = [Windows.Controls.WrapPanel]::new()
    New-WorkflowAssignmentFields $row $fields @('claude','codex')
    $remove = [Windows.Controls.Button]::new()
    $remove.Content = Get-BridgeText 'Remover'
    $remove.Style = $window.FindResource('SecondaryButton')
    $remove.Margin = '0,0,0,3'
    $remove.Tag = $row
    $remove.Add_Click({
        $WorkflowPlanRows.Children.Remove($this.Tag.Container)
        [void] $workflowView.PlanRows.Remove($this.Tag)
    })
    [void] $fields.Children.Add($remove)
    [void] $row.Container.Children.Add($fields)
    $workflowView.Updating = $true
    try {
        $row.Harness.SelectedValue = $choice.harness
        Set-WorkflowPickers $row $choice.family $choice.effort
    } finally { $workflowView.Updating = $false }
    $workflowView.PlanRows.Add($row)
    [void] $WorkflowPlanRows.Children.Add($row.Container)
}

function Sync-WorkflowPlan($Run) {
    $pending = $Run.status -eq 'Aguardando aprovação'
    $WorkflowPlan.Visibility = if ($pending) { 'Visible' } else { 'Collapsed' }
    if (!$pending) { $workflowView.PlanId = ''; return }
    if ($workflowView.PlanId -eq $Run.id) { return }
    $workflowView.PlanId = $Run.id
    $workflowView.PlanVersion = $Run.planVersion
    $workflowView.PlanDefault = $Run.choices[1]
    $workflowView.PlanWaitingForCatalog = [bool] $state.Catalog
    $workflowView.PlanRows = [Collections.Generic.List[object]]::new()
    $WorkflowPlanRows.Children.Clear()
    foreach ($task in $Run.tasks) { Add-WorkflowTaskRow $task }
}

function Save-WorkflowPlan([bool] $Approve) {
    if (!$WorkflowPlan.IsEnabled -or $WorkflowPlan.Visibility -ne 'Visible' -or
        $WorkflowRuns.SelectedItem.id -ne $workflowView.PlanId) { return }
    $tasks = @(foreach ($row in $workflowView.PlanRows) {
        @{ text = $row.Text.Text.Trim(); choice = Get-WorkflowChoice $row; status = 'Aguardando'; reply = ''; error = '' }
    })
    if ($Approve -and (!$tasks.Count -or ($tasks | Where-Object { !$_.text -or !$_.choice.model }))) {
        $WorkflowStatus.Text = Get-BridgeText 'Adicione ao menos uma subtarefa e preencha as descrições e os responsáveis.'
        return
    }

    $path = $WorkflowRuns.SelectedItem.path
    $lock = $null
    try {
        $lock = [IO.File]::Open((Join-Path $workflowView.Root 'workflow.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        if (!(Read-WorkflowAvailability $workflowView.Root)) {
            Sync-WorkflowAvailability
            throw (Get-BridgeText 'Ative os fluxos deste projeto para continuar.')
        }
        $record = Read-ConversationPreferences $path
        if ($record.status -ne 'Aguardando aprovação' -or $record.planVersion -ne $workflowView.PlanVersion) {
            throw (Get-BridgeText 'O plano mudou em outra janela. Abra a execução novamente para ver a versão atual.')
        }
        $record.tasks = $tasks
        $record.planVersion++
        if ($Approve) {
            $record.status = 'Em andamento'
            $record.approved = [DateTimeOffset]::UtcNow.ToString('o')
        }
        Write-ConversationFile $path (ConvertTo-Json -InputObject $record -Depth 7)
        $workflowView.PlanVersion = $record.planVersion
        if (!$Approve) {
            $WorkflowStatus.Text = Get-BridgeText 'Plano salvo.'
            return
        }
        $job = @{ Record = $record; Path = $path; Index = 1; TaskIndex = 0; Workspace = $state.Workspace; Lock = $lock }
        $state.Workflow = $job
        $lock = $null
        Start-WorkflowStep $job
    } catch {
        if ($state.Workflow) { Stop-WorkflowRun $state.Workflow $_.Exception.Message }
        else { $WorkflowStatus.Text = $_.Exception.Message }
    } finally {
        if ($lock) { $lock.Dispose() }
        Show-Status
    }
}

function Start-WorkflowStep($Job) {
    $index = $Job.Index
    $step = $workflowSteps[$index]
    $choice = $Job.Record.choices[$index]
    $prior = @()
    $task = "$($step.Prompt)`n`nUser task:`n$($Job.Record.task)"
    if ($index -gt 0) {
        $approved = @(for ($i = 0; $i -lt $Job.Record.tasks.Count; $i++) {
            $part = $Job.Record.tasks[$i]
            [pscustomobject] @{ index = $i + 1; text = $part.text; report = $part.reply }
        })
        $prior = @(@{ role = 'assistant'; label = 'Approved work and results'; content = ConvertTo-Json -InputObject $approved -Depth 4 })
        $task += "`n`nUse the user-approved subtasks to determine the work in scope."
    }
    if ($index -eq 1) {
        $part = $Job.Record.tasks[$Job.TaskIndex]
        $choice = $part.choice
        $part.status = 'Em andamento'
        $task += "`n`nOnly perform approved subtask $($Job.TaskIndex + 1):`n$($part.text)"
    }
    $Job.Record.stages[$index].status = 'Em andamento'
    Save-WorkflowRun $Job
    $request = @{
        agent = $choice.harness; model = $choice.model; workspace = $Job.Workspace; projectMode = $true
        directory = $directory; phase = 1; solo = $true; remember = $false
        round = if ($index -eq 1) { [Guid]::NewGuid().ToString('N').Substring(0,12) } else { $Job.Record.id }
        nativeTools = $false; permissionProfile = if ($index -eq 1) { 'workspace' } else { 'read-only' }
        transcript = @($Job.Record.context) + $prior + @{ role = 'user'; label = 'User'; content = $task }
        historyForLookup = @($Job.Record.context)
    }
    if ($choice.effort -and $choice.harness -ne 'gemini') { $request.effort = $choice.effort }
    $Job.Call = Start-RoomCall $request
    $WorkflowStatus.Text = if ($index -eq 1) {
        Get-BridgeText 'Implementando subtarefa {0} de {1}…' @(($Job.TaskIndex + 1), $Job.Record.tasks.Count)
    } else { Get-BridgeText '{0} em andamento…' @((Get-BridgeText $step.Title)) }
}

function Stop-WorkflowRun($Job, [string] $Failure) {
    try {
        if ($Failure) {
            $Job.Record.stages[$Job.Index].status = 'Falhou'
            $Job.Record.stages[$Job.Index].error = $Failure
            if ($Job.Index -eq 1 -and $Job.TaskIndex -lt $Job.Record.tasks.Count) {
                $Job.Record.tasks[$Job.TaskIndex].status = 'Falhou'
                $Job.Record.tasks[$Job.TaskIndex].error = $Failure
            }
            $Job.Record.status = 'Falhou'
        } else { $Job.Record.status = 'Concluído' }
        Save-WorkflowRun $Job
        $WorkflowStatus.Text = if ($Failure) { $Failure } else { Get-BridgeText 'Fluxo concluído.' }
    } catch { $WorkflowStatus.Text = $_.Exception.Message }
    finally {
        $Job.Lock.Dispose()
        $state.Workflow = $null
        Show-Status
    }
}

function Start-ProjectWorkflow {
    if (!$RunWorkflow.IsEnabled -or !$WorkflowConfiguration.IsEnabled) { return }
    $choices = @(Get-WorkflowChoices)
    if ($choices.Count -ne 3 -or ($choices | Where-Object { !$_.model }) -or $choices[1].harness -notin 'claude','codex') {
        $WorkflowStatus.Text = Get-BridgeText 'Escolha um modelo para cada etapa.'
        return
    }
    $lock = $null
    try {
        [void] [IO.Directory]::CreateDirectory($workflowView.Root)
        $lock = [IO.File]::Open((Join-Path $workflowView.Root 'workflow.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
        if (!(Read-WorkflowAvailability $workflowView.Root)) {
            Sync-WorkflowAvailability
            throw (Get-BridgeText 'Ative os fluxos deste projeto para continuar.')
        }
        $id = [Guid]::NewGuid().ToString('N').Substring(0,12)
        $now = [DateTime]::Now
        $record = @{
            id = $id; started = $now.ToString('yyyy-MM-dd HH:mm'); task = $WorkflowDraft.Text.Trim()
            choices = $choices; status = 'Em andamento'; tasks = @(); planVersion = 0; approved = ''; planSummary = ''
            context = @($WorkflowContext.SelectedItems | ForEach-Object { @{ role = 'assistant'; label = $_.label; content = $_.content } })
            stages = @(foreach ($step in $workflowSteps) { @{ status = 'Aguardando'; reply = ''; error = '' } })
        }
        $path = Join-Path $workflowView.Root ('run-' + $now.ToString('yyyyMMddHHmmssfff') + '-' + $id + '.json')
        Write-ConversationFile (Join-Path $workflowView.Root 'settings.json') (ConvertTo-Json -InputObject @{ choices = $choices } -Depth 5)
        $state.Workflow = @{ Record = $record; Path = $path; Index = 0; Workspace = $state.Workspace; Lock = $lock }
        $lock = $null
        Save-WorkflowRun $state.Workflow
        Refresh-WorkflowRuns $id
        Start-WorkflowStep $state.Workflow
    } catch {
        if ($state.Workflow) { Stop-WorkflowRun $state.Workflow $_.Exception.Message }
        else { $WorkflowStatus.Text = Get-BridgeText 'Não foi possível iniciar o fluxo. {0}' @($_.Exception.Message) }
    } finally {
        if ($lock) { $lock.Dispose() }
        Show-Status
    }
}

function Receive-WorkflowStep {
    $job = $state.Workflow
    if (!$job -or !$job.Call.Process.HasExited -or !$job.Call.Output.IsCompleted) { return }
    try {
        try {
            $result = ConvertFrom-Json -InputObject $job.Call.Output.Result
        } finally {
            $job.Call.Process.Dispose()
            $job.Call = $null
        }
        if ($result.error) { throw $result.error }
        if (!$result.reply) { throw (Get-BridgeText 'O agente encerrou sem responder.') }
        $stage = $job.Record.stages[$job.Index]
        if ($job.Index -eq 0) {
            $stage.status = 'Concluído'
            $stage.reply = $result.reply
            $job.Record.tasks = @(Get-SuggestedWorkflowTasks $result.reply $job.Record.choices[1] $job.Record)
            $job.Record.status = 'Aguardando aprovação'
            Save-WorkflowRun $job
            $job.Lock.Dispose()
            $state.Workflow = $null
            $WorkflowStatus.Text = if ($job.Record.tasks.Count) { Get-BridgeText 'Revise e aprove o plano para começar a implementação.' }
                else { Get-BridgeText 'Leia a resposta do planejador e adicione subtarefas ao plano.' }
            Show-Status
        } elseif ($job.Index -eq 1) {
            $part = $job.Record.tasks[$job.TaskIndex]
            $part.status = 'Concluído'
            $part.reply = $result.reply
            Save-WorkflowRun $job
            $job.TaskIndex++
            if ($job.TaskIndex -ge $job.Record.tasks.Count) {
                $stage.status = 'Concluído'
                $job.Index++
            }
            Start-WorkflowStep $job
        } else {
            $stage.status = 'Concluído'
            $stage.reply = $result.reply
            Stop-WorkflowRun $job
        }
    } catch { Stop-WorkflowRun $job $_.Exception.Message }
}

function New-WorkflowAssignmentFields($Step, $Row, $Harnesses) {
    foreach ($spec in @(@('Harness', 145, 'Harness'), @('Model', 190, 'Modelo'), @('Effort', 100, 'Esforço'))) {
        $field = [Windows.Controls.ComboBox]::new()
        $field.Width = $spec[1]
        $field.Margin = '0,0,6,3'
        $field.SelectedValuePath = 'Tag'
        $label = "$(Get-BridgeText $step.Title) · $(Get-BridgeText $spec[2])"
        $field.ToolTip = $label
        [Windows.Automation.AutomationProperties]::SetName($field, $label)
        $field.Tag = $step
        $step[$spec[0]] = $field
        [void] $row.Children.Add($field)
    }
    foreach ($id in $harnesses) { Add-AgentPickerItem $step.Harness $id $specialistHarnessNames[$id] }
    $step.Harness.Add_SelectionChanged({
        if ($workflowView.Updating -or !$this.SelectedItem) { return }
        $workflowView.Updating = $true
        try { Set-WorkflowPickers $this.Tag } finally { $workflowView.Updating = $false }
    })
    $step.Model.Add_SelectionChanged({
        if (!$workflowView.Updating -and $this.SelectedItem) { Set-WorkflowEffort $this.Tag }
    })
}

foreach ($step in $workflowSteps) {
    $row = [Windows.Controls.WrapPanel]::new()
    $row.Margin = '0,0,0,6'
    $title = [Windows.Controls.TextBlock]::new()
    $title.Text = Get-BridgeText $step.Title
    $title.Width = 92
    $title.VerticalAlignment = 'Center'
    [void] $row.Children.Add($title)
    $harnesses = if ($step.Title -eq 'Implementar') { @('claude','codex') } else { @('claude','codex','gemini') }
    New-WorkflowAssignmentFields $step $row $harnesses
    [void] $WorkflowPickers.Children.Add($row)
}

$WorkflowToggle.Add_Checked({ Set-ProjectWorkflowAvailability $true })
$WorkflowToggle.Add_Unchecked({ Set-ProjectWorkflowAvailability $false })
$WorkflowDraft.Add_TextChanged({ Show-Status })
$WorkflowRuns.Add_SelectionChanged({ if (!$workflowView.Refreshing) { Show-WorkflowHistory } })
$RunWorkflow.Add_Click({ Start-ProjectWorkflow })
$AddWorkflowTask.Add_Click({ Add-WorkflowTaskRow @{ text = ''; choice = $workflowView.PlanDefault } })
$SaveWorkflowPlan.Add_Click({ Save-WorkflowPlan $false })
$ApproveWorkflowPlan.Add_Click({ Save-WorkflowPlan $true })
$RoomToWorkflow.Add_Click({
    if (!$RoomToWorkflow.IsEnabled) { return }
    $Sections.SelectedItem = $WorkflowsTab
    if ($Draft.Text.Trim()) { $WorkflowDraft.Text = $Draft.Text }
    $WorkflowContext.ItemsSource = [object[]] @($state.History | Select-Object -Last 30 | ForEach-Object {
        if (!$_.content) { return }
        $preview = "$($_.label): " + ($_.content -replace '\s+', ' ')
        if ($preview.Length -gt 135) { $preview = $preview.Substring(0,135) + '…' }
        [pscustomobject] @{ label = $_.label; content = $_.content; preview = $preview }
    })
    $WorkflowContextPanel.Visibility = if ($WorkflowContext.Items.Count) { 'Visible' } else { 'Collapsed' }
    $WorkflowContextPanel.IsExpanded = $WorkflowContext.Items.Count -gt 0
    [void] $WorkflowDraft.Focus()
})
