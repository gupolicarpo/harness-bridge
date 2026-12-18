param(
    [ValidatePattern('^(main|[a-f0-9]{32})$')][string] $RunId,
    [string] $Runtime,
    [string] $NodePath
)

$scheduleScript = $PSCommandPath

if ($RunId) {
    $ErrorActionPreference = 'Stop'
    $directory = $Runtime
    . (Join-Path $PSScriptRoot 'Bridge Local Storage.ps1')
    . (Join-Path $PSScriptRoot 'Bridge Language.ps1')
    $stem = Join-Path $Runtime $(if ($RunId -eq 'main') { 'agent-schedules' } else { "agent-schedules-$RunId" })
    $lock = [IO.File]::Open("$stem.lock", 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $job = ConvertFrom-Json ([IO.File]::ReadAllText("$stem.schedule.json"))
        $history = @(if ([IO.File]::Exists("$stem.json")) { ConvertFrom-Json ([IO.File]::ReadAllText("$stem.json")) })
        $entry = @{ role = 'schedule-result'; label = $job.label; time = [DateTimeOffset]::UtcNow.ToString('o') }
        $failed = $false
        $stage = 'worker-start'
        try {
            $request = @{ action = 'scheduled-prompt'; question = $job.prompt; directory = $Runtime
                harness = $job.harness; model = $job.model; effort = $job.effort }
            $start = [Diagnostics.ProcessStartInfo]::new($NodePath, ('"' + (Join-Path $PSScriptRoot 'Concord Room.mjs') + '"'))
            $start.WorkingDirectory = $Runtime
            $start.UseShellExecute = $false
            $start.CreateNoWindow = $true
            $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
            $start.StandardOutputEncoding = [Text.Encoding]::UTF8
            if ($job.harnessPath) { $start.EnvironmentVariables['Path'] = $job.harnessPath }
            $process = [Diagnostics.Process]::Start($start)
            try {
                $stage = 'worker-input'
                $output = $process.StandardOutput.ReadToEndAsync()
                $errors = $process.StandardError.ReadToEndAsync()
                $bytes = [Text.Encoding]::UTF8.GetBytes((ConvertTo-Json $request -Compress))
                $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
                $process.StandardInput.Close()
                $stage = 'worker-wait'
                if (!$process.WaitForExit(240000)) { $process.Kill(); throw 'Scheduled harness request timed out.' }
                $null = $errors.GetAwaiter().GetResult()
                $stage = 'worker-reply'
                $result = ConvertFrom-Json ($output.GetAwaiter().GetResult())
                if ($process.ExitCode -or !$result.reply) {
                    if ($result.error -match 'where\.exe|spawn.*ENOENT') { throw 'harness-path' }
                    if ($result.error -match 'login.*status|assinatura|conta ChatGPT|not logged') { throw 'harness-login' }
                    throw 'harness-reply'
                }
            } finally { $process.Dispose() }
            $entry.content = $result.reply
        } catch {
            $failed = $true
            $entry.content = Get-BridgeText 'A tarefa agendada falhou. Confira se o harness está conectado.'
            if ($_.Exception.Message -cin 'harness-path','harness-login','harness-reply') { $entry.content += " ($($_.Exception.Message))" }
            else { $entry.content += " ($stage, $($_.Exception.GetBaseException().GetType().Name))" }
        }
        $submitted = @{ role = 'schedule-query'; label = (Get-BridgeText 'Tarefa agendada'); content = $job.prompt; time = $entry.time }
        $history = @(@($history | Where-Object { $_ }) + $submitted + $entry | Select-Object -Last 100)
        Write-ConversationFile "$stem.json" (ConvertTo-Json -InputObject $history -Depth 4)
        if ($failed) { exit 1 }
    } finally { $lock.Dispose() }
    return
}

$scheduleView = @{ Notice = ''; Path = ''; Stamp = 0; Checked = [DateTime]::MinValue; Status = '' }
$cronEditorState = @{ Id = ''; Paused = $false }

function Get-BridgeScheduleName([string] $Id) {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    return "Harness Bridge - Schedule - $sid - $Id"
}

function ConvertTo-BridgeScheduleTimes([string] $Text) {
    $times = @($Text -split '[,;]' | ForEach-Object { $_.Trim() } | Select-Object -Unique)
    if (!$times.Count -or $times.Count -gt 12 -or @($times | Where-Object { $_ -notmatch '^(?:[01][0-9]|2[0-3]):[0-5][0-9]$' }).Count) {
        throw (Get-BridgeText 'Informe até 12 horários no formato HH:mm, separados por vírgula.')
    }
    $times | Sort-Object
}

function Save-BridgeSchedule([string] $Name, [string] $Id, [string] $Path, [string] $Prompt, [string[]] $Times, [string] $Day, [hashtable] $Model, [string] $Title, [switch] $Paused) {
    $triggers = foreach ($time in $Times) {
        $at = [DateTime]::Today.Add([TimeSpan]::ParseExact($time, 'hh\:mm', [Globalization.CultureInfo]::InvariantCulture))
        if ($Day) { New-ScheduledTaskTrigger -Weekly -DaysOfWeek $Day -At $at }
        else { New-ScheduledTaskTrigger -Daily -At $at }
    }
    $principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -Disable:$Paused
    $windowsPS = Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
    $arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -File "' + $scheduleScript + '" -RunId ' + $Id + ' -Runtime "' + $directory + '" -NodePath "' + $node + '"'
    $action = New-ScheduledTaskAction -Execute $windowsPS -Argument $arguments -WorkingDirectory $PSScriptRoot
    $previous = if ([IO.File]::Exists($Path)) { [IO.File]::ReadAllText($Path) }
    $config = @{ name = $Title; prompt = $Prompt; times = $Times; day = $Day; harness = $Model.harness
        model = $Model.model; pickerModel = $Model.pickerModel; effort = $Model.effort; label = $Model.label; harnessPath = $env:Path }
    Write-ConversationFile $Path (ConvertTo-Json $config -Compress)
    try { Register-ScheduledTask -TaskName $Name -Trigger @($triggers) -Action $action -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null }
    catch {
        if ($previous) { Write-ConversationFile $Path $previous } else { [IO.File]::Delete($Path) }
        throw
    }
}

function Get-BridgeCronDay([string] $Day) {
    if (!$Day) { return (Get-BridgeText 'Todos os dias') }
    $culture = [Globalization.CultureInfo]::GetCultureInfo($(if ($bridgeLanguage -eq 'pt') { 'pt-BR' } else { 'en-US' }))
    return $culture.DateTimeFormat.GetDayName([DayOfWeek] $Day)
}

function Read-BridgeCronToml([string] $Text) {
    # Codex writes these fields as top-level TOML strings. Skip tables and consume
    # multiline values as a unit so text inside a prompt cannot become metadata.
    $fields = @{}
    $pattern = @'
(?m)^[ \t]*(?:\[(?<table>[^\r\n]*)|(?<key>[a-zA-Z0-9_-]+)[ \t]*=[ \t]*(?<value>"""[\s\S]*?"""|'''[\s\S]*?'''|"(?:\\.|[^"\\\r\n])*"|'[^'\r\n]*'))
'@
    foreach ($match in [regex]::Matches($Text, $pattern)) {
        if ($match.Groups['table'].Success) { break }
        $key = $match.Groups['key'].Value
        $value = $match.Groups['value'].Value
        if ($value.StartsWith('"""') -or $value.StartsWith("'''")) {
            $fields[$key] = $value.Substring(3, $value.Length - 6) -replace '^\r?\n', ''
        } elseif ($value.StartsWith('"')) {
            try { $fields[$key] = ConvertFrom-Json $value -ErrorAction Stop } catch { continue }
        } else { $fields[$key] = $value.Substring(1, $value.Length - 2) }
    }
    return $fields
}

function Format-BridgeNativeCronTime([string] $Schedule) {
    $time = $null
    if ($Schedule -match '^(?:(?<zone>CRON_TZ=\S+) )?(?<minute>\d{1,2}) (?<hour>\d{1,2}) \* \* (?<day>\*|[0-7])$') {
        $parts = $Matches.Clone()
        if ([int] $parts.hour -lt 24 -and [int] $parts.minute -lt 60) {
            $day = if ($parts.day -ne '*') { ([DayOfWeek] ([int] $parts.day % 7)).ToString() }
            $zone = if ($parts.zone) { " · " + $parts.zone.Substring(8) }
            $time = '{0:00}:{1:00}{2}' -f [int] $parts.hour, [int] $parts.minute, $zone
        }
    } elseif ($Schedule -match '^(?:RRULE:)?FREQ=(?<freq>DAILY|WEEKLY);(?:INTERVAL=1;)?BYHOUR=(?<hour>\d{1,2});BYMINUTE=(?<minute>\d{1,2})(?:;BYSECOND=0)?(?:;BYDAY=(?<day>MO|TU|WE|TH|FR|SA|SU))?$') {
        $parts = $Matches.Clone()
        if (($parts.freq -eq 'WEEKLY') -eq [bool] $parts.day -and [int] $parts.hour -lt 24 -and [int] $parts.minute -lt 60) {
            $days = @{MO='Monday';TU='Tuesday';WE='Wednesday';TH='Thursday';FR='Friday';SA='Saturday';SU='Sunday'}
            $day = if ($parts.day) { $days[$parts.day] }
            $time = '{0:00}:{1:00}' -f [int] $parts.hour, [int] $parts.minute
        }
    }
    if ($time) { return "$(Get-BridgeCronDay $day) · $time" }
    return $Schedule
}

function New-BridgeNativeCronRow($Id, $Origin, $Name, $Prompt, $Schedule, $Model, $State, $PromptFile, $PromptSource, $PromptHeader) {
    $status = switch ($State) {
        'active' { Get-BridgeText 'Ativo' }
        'paused' { Get-BridgeText 'Pausado' }
        default { Get-BridgeText 'Status indisponível' }
    }
    [pscustomobject]@{
        id = $Id; origin = $Origin; name = $Name; prompt = $Prompt; recurrence = (Format-BridgeNativeCronTime $Schedule); scheduleSource = $Schedule
        modelLabel = $(if ($Model) { $Model } else { Get-BridgeText 'Padrão' })
        status = $status; native = $true; promptFile = $PromptFile; promptSource = $PromptSource; promptHeader = $PromptHeader
    }
}

function Get-BridgeNativeCronRows([string[]] $CodexHomes, [string] $ClaudeData, [string] $ClaudeHome, [string] $GeminiConfig) {
    foreach ($homePath in ($CodexHomes | Where-Object { $_ } | Select-Object -Unique)) {
        foreach ($folder in Get-ChildItem -LiteralPath (Join-Path $homePath 'automations') -Directory -ErrorAction SilentlyContinue) {
            $path = Join-Path $folder.FullName 'automation.toml'
            try { $job = Read-BridgeCronToml ([IO.File]::ReadAllText($path)) } catch { continue }
            if (!$job.rrule -or !$job.name -or !$job.id) { continue }
            $model = @($job.model, $job.reasoning_effort | Where-Object { $_ }) -join ' · '
            New-BridgeNativeCronRow "codex:$path" 'Codex' $job.name $job.prompt $job.rrule $model $job.status
        }
    }

    $promptRoot = Join-Path $ClaudeHome 'scheduled-tasks'
    $promptRootInfo = Get-Item -LiteralPath $promptRoot -ErrorAction SilentlyContinue
    $claudeHomeInfo = Get-Item -LiteralPath $ClaudeHome -ErrorAction SilentlyContinue
    foreach ($mode in 'claude-code-sessions','local-agent-mode-sessions') {
        $modeRoot = Join-Path $ClaudeData $mode
        foreach ($account in Get-ChildItem -LiteralPath $modeRoot -Directory -ErrorAction SilentlyContinue) {
            foreach ($space in Get-ChildItem -LiteralPath $account.FullName -Directory -ErrorAction SilentlyContinue) {
                $path = Join-Path $space.FullName 'scheduled-tasks.json'
                try { $catalog = ConvertFrom-Json ([IO.File]::ReadAllText($path)) -ErrorAction Stop } catch { continue }
                $items = if ($catalog -is [array] -or $catalog.id) { $catalog }
                    elseif ($catalog.PSObject.Properties['scheduledTasks']) { $catalog.scheduledTasks }
                    else { $catalog.tasks }
                foreach ($job in $items) {
                    if ($job.id -notmatch '^[a-zA-Z0-9][a-zA-Z0-9_-]*$') { continue }
                    $name = if ($job.displayName) { $job.displayName } elseif ($job.name) { $job.name } else { $job.id }
                    $source = $header = $promptFile = $null
                    $prompt = $job.description
                    $promptFolder = Join-Path $promptRoot $job.id
                    $expected = Join-Path $promptFolder 'SKILL.md'
                    $registrantPath = if ($job.filePath) { [string] $job.filePath } else { $expected }
                    if ($registrantPath -eq $expected) {
                        $folderInfo = Get-Item -LiteralPath $promptFolder -ErrorAction SilentlyContinue
                        $fileInfo = Get-Item -LiteralPath $expected -ErrorAction SilentlyContinue
                        if ($fileInfo -is [IO.FileInfo] -and !$fileInfo.PSIsContainer -and
                            !(@($claudeHomeInfo, $promptRootInfo, $folderInfo, $fileInfo) | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })) {
                            try {
                                $source = [IO.File]::ReadAllText($expected)
                                $parts = [regex]::Match($source, '\A(?<header>---\r?\n[\s\S]*?\r?\n---[ \t]*\r?\n)(?<body>[\s\S]*)\z')
                                if ($parts.Success) {
                                    $prompt = $parts.Groups['body'].Value.Trim()
                                    $header = $parts.Groups['header'].Value
                                    if ($mode -eq 'claude-code-sessions') { $promptFile = $expected }
                                }
                            } catch {}
                        }
                    }
                    $schedule = if ($job.cronExpression) { $job.cronExpression }
                        elseif ($job.fireAt -is [ValueType]) {
                            try { [DateTimeOffset]::FromUnixTimeMilliseconds($job.fireAt).ToLocalTime().ToString('g') } catch { Get-BridgeText 'Horário indisponível' }
                        } else { Get-BridgeText 'Manual' }
                    $jobState = if ($job.enabled -is [bool]) { if ($job.enabled) { 'active' } else { 'paused' } }
                    $origin = if ($mode -eq 'claude-code-sessions') { 'Claude Code' } else { 'Claude Cowork' }
                    New-BridgeNativeCronRow "claude:$path/$($job.id)" $origin $name $prompt $schedule $job.model $jobState $promptFile $source $header
                }
            }
        }
    }

    $settings = $null
    try { $settings = ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $GeminiConfig 'config.json'))) -ErrorAction Stop } catch {}
    $roots = @(Get-Item -LiteralPath (Join-Path $GeminiConfig 'sidecars') -ErrorAction SilentlyContinue)
    foreach ($plugin in Get-ChildItem -LiteralPath (Join-Path $GeminiConfig 'plugins') -Directory -ErrorAction SilentlyContinue) {
        $roots += Get-Item -LiteralPath (Join-Path $plugin.FullName 'sidecars') -ErrorAction SilentlyContinue
    }
    foreach ($root in $roots | Where-Object { $_ }) {
        foreach ($folder in Get-ChildItem -LiteralPath $root.FullName -Directory -ErrorAction SilentlyContinue) {
            $path = Join-Path $folder.FullName 'sidecar.json'
            try { $job = ConvertFrom-Json ([IO.File]::ReadAllText($path)) -ErrorAction Stop } catch { continue }
            if ($job.builtin -ne 'schedule' -or $job.args.Count -lt 4 -or $job.args[1] -ne 'agentapi' -or
                $job.args[2] -notin 'new-conversation','send-message') { continue }
            $id = if ($root.Parent.FullName -eq $GeminiConfig) { $folder.Name } else { "$($root.Parent.Name)/$($folder.Name)" }
            $sidecar = if ($settings.sidecars) { $settings.sidecars.PSObject.Properties[$id].Value }
            $jobState = if ($settings) { if ($sidecar.enabled -eq $true) { 'active' } else { 'paused' } }
            $name = if ($job.display_name) { $job.display_name } else { $folder.Name }
            $model = if ($sidecar.model) { $sidecar.model } else { $job.model }
            New-BridgeNativeCronRow "gemini:$path" 'Antigravity' $name $job.args[-1] $job.args[0] $model $jobState
        }
    }
}

function Read-BridgeNativeCronSources {
    $codexHomes = @($env:CODEX_HOME, (Join-Path $env:USERPROFILE '.codex'))
    $claudeHome = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
    Get-BridgeNativeCronRows $codexHomes (Join-Path $env:APPDATA 'Claude') $claudeHome (Join-Path $env:USERPROFILE '.gemini/config')
}

function Update-BridgeCronButtons {
    $row = $CronRows.SelectedItem
    $CronEdit.IsEnabled = [bool] $row -and $(if ($row.native) { [bool] $row.promptFile } else { $row.state -ne 'Running' })
    $CronEdit.Content = Get-BridgeText $(if ($row.native) { 'Editar instruções' } else { 'Editar' })
    $CronNativeNotice.Visibility = if ($row.native) { 'Visible' } else { 'Collapsed' }
    $CronRun.IsEnabled = [bool] $row -and $row.state -eq 'Ready'
    $CronPause.IsEnabled = [bool] $row -and $row.state -in 'Ready','Disabled'
    $CronPause.Content = Get-BridgeText $(if ($row.state -eq 'Disabled') { 'Retomar tarefa' } else { 'Pausar tarefa' })
    $CronHistory.IsEnabled = [bool] $row -and !$row.native
}

function Update-BridgeCronRows([string] $SelectId = [string] $CronRows.SelectedItem.id) {
    $rows = foreach ($file in Get-ChildItem -LiteralPath $directory -Filter 'agent-schedules*.schedule.json' -File) {
        if ($file.Name -cnotmatch '^agent-schedules(?:-([a-f0-9]{32}))?\.schedule\.json$') { continue }
        $id = if ($Matches[1]) { $Matches[1] } else { 'main' }
        try {
            $config = ConvertFrom-Json ([IO.File]::ReadAllText($file.FullName)) -ErrorAction Stop
            $day = Get-BridgeCronDay $config.day
        } catch { continue }
        $taskName = Get-BridgeScheduleName $id
        $task = try { Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue } catch { $null }
        $status = switch ([string] $task.State) {
            'Running' { Get-BridgeText 'Em execução' }
            'Disabled' { Get-BridgeText 'Pausado' }
            'Ready' { Get-BridgeText 'Ativo' }
            default { Get-BridgeText 'Inativo' }
        }
        $name = if ($config.name) { $config.name }
            elseif ($bridgeAgents.schedules.Sessions[$id]) { $bridgeAgents.schedules.Sessions[$id].Title }
            else { Get-BridgeText 'Tarefa agendada' }
        $modelLabel = "$($specialistHarnessNames[$config.harness]) · $(if ($config.model) { $config.model } else { Get-BridgeText 'Padrão' })"
        if ($config.effort) { $modelLabel += " · $($config.effort)" }
        [pscustomobject]@{ id = $id; origin = 'Bridge'; name = $name; prompt = $config.prompt; recurrence = "$day`n$($config.times -join ', ')"
            scheduleSource = "$day`n$($config.times -join ', ')"; modelLabel = $modelLabel; state = [string] $task.State; status = $status; taskName = $taskName; config = $config }
    }
    $rows = [object[]] @((@($rows) + @(Read-BridgeNativeCronSources)) | Where-Object { $_ } | Sort-Object name, origin)
    $columns = 'id','name','prompt','recurrence','scheduleSource','modelLabel','status','promptFile','state'
    $before = ConvertTo-Json -InputObject @($CronRows.Items | Select-Object $columns) -Compress
    $after = ConvertTo-Json -InputObject @($rows | Select-Object $columns) -Compress
    if ($before -cne $after) { $CronRows.ItemsSource = $rows }
    $CronEmpty.Visibility = if ($CronRows.Items.Count) { 'Collapsed' } else { 'Visible' }
    $CronRows.SelectedItem = $CronRows.Items | Where-Object id -CEQ $SelectId | Select-Object -First 1
    Update-BridgeCronButtons
}

function Update-BridgeCronEfforts([string] $Preferred) {
    $harness = [string] $CronHarness.SelectedItem.Tag
    $model = $state.Models[$harness] | Where-Object id -CEQ $CronModel.SelectedItem.Tag | Select-Object -First 1
    $CronEffort.Items.Clear()
    Add-AgentPickerItem $CronEffort '' (Get-BridgeText 'Padrão')
    foreach ($level in @($model.efforts | Where-Object { $_ } | Select-Object -Unique)) {
        $label = if ($effortLabels.ContainsKey($level)) { $effortLabels[$level] } else { $level }
        Add-AgentPickerItem $CronEffort $level $label
    }
    $CronEffort.SelectedValue = if ($Preferred -in $model.efforts) { $Preferred } else { '' }
}

function Update-BridgeCronModels([string] $Preferred, [string] $Effort) {
    $harness = [string] $CronHarness.SelectedItem.Tag
    if (!$harness) { return }
    $models = $state.Models[$harness]
    if (!$models) { $models = $specialistFallbackModels[$harness] }
    $CronModel.Items.Clear()
    if ($harness -ne 'deepseek') { Add-AgentPickerItem $CronModel '' (Get-BridgeText 'Padrão') }
    foreach ($model in $models) {
        if (!$model.id -or $model.id -eq 'default') { continue }
        Add-AgentPickerItem $CronModel $model.id $model.name
        if ($model.variants -and $Preferred -and $Preferred -in @($model.variants.Values)) { $Preferred = $model.id }
    }
    if ($Preferred -and $Preferred -notin @($CronModel.Items | ForEach-Object Tag)) {
        Add-AgentPickerItem $CronModel $Preferred $Preferred
    }
    $CronModel.SelectedValue = $Preferred
    if ($CronModel.SelectedIndex -lt 0) { $CronModel.SelectedIndex = 0 }
    Update-BridgeCronEfforts $Effort
}

function Edit-BridgeCronJob($Row) {
    if ($Row.native -and !$Row.promptFile) { return }
    $cronEditorState.Native = if ($Row.native) { $Row }
    foreach ($control in @($CronName, $CronTimes, $CronDay, $CronHarness, $CronModel, $CronEffort)) {
        $control.IsEnabled = !$Row.native
    }
    $CronPrompt.MaxLength = if ($Row.native) { 0 } else { 2000 }
    $cronEditorState.Id = if ($Row) { $Row.id } else { [Guid]::NewGuid().ToString('N') }
    $cronEditorState.Paused = $Row.state -eq 'Disabled'
    $CronName.Text = [string] $Row.name
    $CronPrompt.Text = [string] $Row.prompt
    $CronTimes.Text = $Row.config.times -join ', '
    $CronDay.SelectedValue = [string] $Row.config.day
    $CronHarness.SelectedValue = if ($Row.config.harness) { $Row.config.harness } else { 'codex' }
    $preferred = if ($Row.config.pickerModel) { $Row.config.pickerModel } else { [string] $Row.config.model }
    Update-BridgeCronModels $preferred ([string] $Row.config.effort)
    $CronEditor.Visibility = 'Visible'
    $CronStatus.Text = ''
    if ($Row.native) { [void] $CronPrompt.Focus() } else { [void] $CronName.Focus() }
}

function Save-BridgeCronEditor {
    try {
        $name = $CronName.Text.Trim()
        $prompt = $CronPrompt.Text.Trim()
        if ($cronEditorState.Native) {
            if (!$prompt) { throw (Get-BridgeText 'Informe a função do job.') }
            $original = $cronEditorState.Native
            $current = Read-BridgeNativeCronSources | Where-Object id -CEQ $original.id | Select-Object -First 1
            if (!$current.promptFile -or $current.promptSource -cne $original.promptSource) {
                throw (Get-BridgeText 'O job mudou no harness original. Feche o editor e abra o job novamente.')
            }
            Write-ConversationFile $current.promptFile ($current.promptHeader + $prompt + [Environment]::NewLine)
            $CronEditor.Visibility = 'Collapsed'
            Update-BridgeCronRows $original.id
            $CronStatus.Text = Get-BridgeText 'Instruções salvas no harness original.'
            return
        }
        if (!$name -or !$prompt) { throw (Get-BridgeText 'Informe o nome e a função do job.') }
        $id = $cronEditorState.Id
        $taskName = Get-BridgeScheduleName $id
        $history = if ($id -eq 'main') { Get-BridgeAgentHistory 'schedules' '' } else { Get-BridgeAgentHistory 'schedules' $id }
        $configPath = $history -replace '\.json$', '.schedule.json'
        $model = Get-BridgeSpecialistModel $name $CronHarness $CronModel $CronEffort
        if (!$model.harness -or ($model.harness -eq 'deepseek' -and !$model.model)) { throw (Get-BridgeText 'Escolha um harness, modelo e esforço válidos.') }
        $model.pickerModel = [string] $CronModel.SelectedValue
        $times = @(ConvertTo-BridgeScheduleTimes $CronTimes.Text)
        Save-BridgeSchedule $taskName $id $configPath $prompt $times ([string] $CronDay.SelectedValue) $model -Title $name -Paused:$cronEditorState.Paused
        if ($id -ne 'main') {
            Write-ConversationFile (Join-Path $directory "agent-schedules-$id.session") $name
            $session = $bridgeAgents.schedules.Sessions[$id]
            if ($session) {
                $session.Title = $name
                $session.Node.Header.Text = $name
                $session.Node.ToolTip = $name
                [Windows.Automation.AutomationProperties]::SetName($session.Node, $name)
            } else { Add-BridgeAgentSessionNode 'schedules' $id $name }
        }
        $CronEditor.Visibility = 'Collapsed'
        Update-BridgeCronRows $id
        $CronStatus.Text = Get-BridgeText 'Cron job salvo.'
    } catch { $CronStatus.Text = $_.Exception.Message }
}

function Invoke-BridgeCronAction([string] $Action) {
    $row = $CronRows.SelectedItem
    if (!$row -or $row.native) { return }
    try {
        if ($Action -eq 'run') { Start-ScheduledTask -TaskName $row.taskName -ErrorAction Stop }
        elseif ($row.state -eq 'Disabled') { Enable-ScheduledTask -TaskName $row.taskName -ErrorAction Stop | Out-Null }
        else { Disable-ScheduledTask -TaskName $row.taskName -ErrorAction Stop | Out-Null }
        $CronStatus.Text = if ($Action -eq 'run') { Get-BridgeText 'Execução solicitada.' } else { '' }
        Update-BridgeCronRows $row.id
    } catch { $CronStatus.Text = $_.Exception.Message }
}

function Show-BridgeSchedules {
    $id = if ($state.AgentView -eq 'schedules' -and $state.AgentSession) { $state.AgentSession } else { 'main' }
    Show-BridgeSettings 'cron'
    Update-BridgeCronRows $id
    if ($id -ne 'main' -and !$CronRows.SelectedItem -and $bridgeAgents.schedules.Sessions[$id]) {
        Edit-BridgeCronJob ([pscustomobject]@{ id = $id; name = $bridgeAgents.schedules.Sessions[$id].Title })
    }
}

function Sync-BridgeSchedule {
    if ($state.AgentView -ne 'schedules') { return }
    $path = Get-BridgeAgentHistory 'schedules'
    $stamp = [IO.File]::GetLastWriteTimeUtc($path).Ticks
    if ($scheduleView.Path -ne $path -or $scheduleView.Stamp -ne $stamp) {
        $scheduleView.Path = $path
        $scheduleView.Stamp = $stamp
        $scheduleView.Checked = [DateTime]::MinValue
        Refresh-BridgeAgentHistory 'schedules'
    }
    $AgentConversationStatus.Text = if ($state.AgentHistoryError) { $state.AgentHistoryError } else { Get-BridgeScheduleStatus }
}

function Get-BridgeScheduleStatus {
    if ($scheduleView.Notice) { return $scheduleView.Notice }
    if ($scheduleView.Path -eq (Get-BridgeAgentHistory 'schedules') -and ([DateTime]::UtcNow - $scheduleView.Checked).TotalSeconds -lt 4) {
        return $scheduleView.Status
    }
    $id = if ($state.AgentSession) { $state.AgentSession } else { 'main' }
    $config = (Get-BridgeAgentHistory 'schedules') -replace '\.json$', '.schedule.json'
    $task = if ([IO.File]::Exists($config)) {
        try { Get-ScheduledTask -TaskName (Get-BridgeScheduleName $id) -ErrorAction SilentlyContinue } catch { $null }
    }
    $scheduleView.Status = if (!$task) { Get-BridgeText 'Nenhuma tarefa configurada nesta sessão.' }
        elseif ($task.State -eq 'Running') { Get-BridgeText 'Tarefa em execução…' }
        elseif ($task.State -eq 'Disabled') { Get-BridgeText 'Tarefa pausada.' }
        else {
            $next = try { (Get-ScheduledTaskInfo -InputObject $task -ErrorAction SilentlyContinue).NextRunTime } catch { $null }
            if ($next -and $next.Year -gt 2000) { Get-BridgeText 'Próxima execução: {0}' @($next.ToString('g')) }
            else { Get-BridgeText 'Agendamento ativo.' }
        }
    $scheduleView.Checked = [DateTime]::UtcNow
    return $scheduleView.Status
}

function Register-BridgeSchedules {
    $button = New-BridgeAgentButton (Get-BridgeText 'Agendamento')
    $button.Add_Click({ Show-BridgeSchedules })
    Register-BridgeAgent -Id 'schedules' -Title 'Tarefas agendadas' -Icon 0xE823 -OpenLabel 'Abrir execuções' -SettingsButton $button `
        -Harnesses @('claude','codex','gemini','qwen','deepseek') -ModelAction 'scheduled-prompt' -NoticeKey 'SchedulePromptNotice' `
        -ModelHint 'Gerencie seus jobs em Configurações → Cron Jobs.' `
        -Status { Get-BridgeScheduleStatus } -Submit {
            param($text)
            Start-BridgeSpecialistCall 'schedules' $text
            if ($state.WebJob) { $AgentConversationDraft.Clear() }
        }
    foreach ($harness in $bridgeAgents.schedules.Harnesses) { Add-AgentPickerItem $CronHarness $harness $specialistHarnessNames[$harness] }
    Add-AgentPickerItem $CronDay '' (Get-BridgeCronDay '')
    foreach ($day in @('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday')) {
        Add-AgentPickerItem $CronDay $day (Get-BridgeCronDay $day)
    }
    $CronHarness.Add_SelectionChanged({ Update-BridgeCronModels })
    $CronModel.Add_SelectionChanged({ Update-BridgeCronEfforts })
    $CronRows.Add_SelectionChanged({ Update-BridgeCronButtons })
    $CronNew.Add_Click({ Edit-BridgeCronJob })
    $CronEdit.Add_Click({ if ($CronRows.SelectedItem) { Edit-BridgeCronJob $CronRows.SelectedItem } })
    $CronSave.Add_Click({ Save-BridgeCronEditor })
    $CronCancel.Add_Click({ $CronEditor.Visibility = 'Collapsed' })
    $CronRun.Add_Click({ Invoke-BridgeCronAction 'run' })
    $CronPause.Add_Click({ Invoke-BridgeCronAction 'toggle' })
    $CronHistory.Add_Click({
        $id = $CronRows.SelectedItem.id
        if ($id -and !$CronRows.SelectedItem.native) {
            Close-BridgeSettings
            Open-BridgeAgent 'schedules' $(if ($id -ne 'main') { $id })
        }
    })
}
