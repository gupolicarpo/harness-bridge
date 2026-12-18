function Get-NativeTerminalSdk {
    $packageDir = if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES }
        else { Join-Path ([Environment]::GetFolderPath('UserProfile')) '.nuget\packages' }
    $local = Join-Path (Split-Path $PSScriptRoot) 'node_modules\.bridge-webview2'
    foreach ($sdk in @($local) + @(Get-ChildItem (Join-Path $packageDir 'microsoft.web.webview2') -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)) {
        if (Test-Path -LiteralPath (Join-Path $sdk 'lib\net462\Microsoft.Web.WebView2.Wpf.dll')) { return $sdk }
    }
    throw (Get-BridgeText 'Instale o SDK WebView2 para abrir o terminal integrado. Veja a seção de sessões individuais no README.')
}

function Show-NativeTerminal($Session, [string] $Command) {
    $lock = $null
    $ui = @{ Job = $null; Ended = $false }
    try {
        $modules = Join-Path (Split-Path $PSScriptRoot) 'node_modules'
        $sdk = Get-NativeTerminalSdk
        if (!('Microsoft.Web.WebView2.Wpf.WebView2' -as [type])) {
            $arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } elseif ([Environment]::Is64BitProcess) { 'x64' } else { 'x86' }
            Add-Type -Path (Join-Path $sdk 'lib\net462\Microsoft.Web.WebView2.Core.dll')
            [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::SetLoaderDllFolderPath((Join-Path $sdk "runtimes\win-$arch\native"))
            Add-Type -Path (Join-Path $sdk 'lib\net462\Microsoft.Web.WebView2.Wpf.dll')
        }
        $ui.Html = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'Native Terminal.html')).
            Replace('/* XTERM_CSS */', [IO.File]::ReadAllText((Join-Path $modules '@xterm\xterm\css\xterm.css'))).
            Replace('/* XTERM_JS */', [IO.File]::ReadAllText((Join-Path $modules '@xterm\xterm\lib\xterm.js'))).
            Replace('/* FIT_JS */', [IO.File]::ReadAllText((Join-Path $modules '@xterm\addon-fit\lib\addon-fit.js')))
        $ui.Site = Join-Path $directory 'terminal-page'
        [void] [IO.Directory]::CreateDirectory($ui.Site)
        [IO.File]::WriteAllText((Join-Path $ui.Site 'index.html'), $ui.Html, [Text.UTF8Encoding]::new($false))
        $ui.Url = 'https://terminal.bridge.invalid/index.html'
        $lockPath = Join-Path $directory "native-$($Session.Id).lock"
        $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
        $ui.Request = @{ action = 'native-terminal'; agent = $Session.NativeAgent; id = $Session.Id; directory = $directory }
        if (!$Session.Id) { $ui.Request.folder = $Session.Folder }
        $ui.Worker = (Get-Command Start-RoomCall -CommandType Function).ScriptBlock
        $state.NativeTurn = @{ Terminal = $true }
        Update-NativeComposer
        Show-Status

        $form = [Windows.Window]::new()
        $form.Owner = $window
        $form.WindowStartupLocation = 'CenterOwner'
        $form.Title = "$(Get-BridgeText 'Terminal nativo') · $($nativeLabels[$Session.NativeAgent]) · $($Session.Title)"
        $form.Width = [Math]::Min(1000, [Math]::Max(640, $window.ActualWidth - 60))
        $form.Height = [Math]::Min(720, [Math]::Max(480, $window.ActualHeight - 60))
        $form.Background = $window.Background
        $form.Foreground = $window.Foreground
        $panel = [Windows.Controls.DockPanel]::new()
        $hint = [Windows.Controls.TextBlock]::new()
        $hint.Margin = [Windows.Thickness]::new(12,9,12,9)
        $hint.TextWrapping = 'Wrap'
        $hint.Text = if ($Command) { Get-BridgeText 'Digite {0} no terminal nativo para executar.' @($Command) }
            else { Get-BridgeText 'Digite / para ver os comandos oferecidos pelo harness.' }
        [Windows.Controls.DockPanel]::SetDock($hint, 'Top')
        [void] $panel.Children.Add($hint)
        $view = [Microsoft.Web.WebView2.Wpf.WebView2]::new()
        $view.CreationProperties = [Microsoft.Web.WebView2.Wpf.CoreWebView2CreationProperties]::new()
        $view.CreationProperties.UserDataFolder = Join-Path $directory 'terminal-webview'
        [void] $panel.Children.Add($view)
        $form.Content = $panel
        $ui.Hint = $hint
        $ui.View = $view
        $ui.StartError = Get-BridgeText 'Não foi possível iniciar o terminal nativo.'
        $ui.Finished = Get-BridgeText 'O terminal nativo foi encerrado. Feche esta janela para voltar à sessão.'
        $poll = [Windows.Threading.DispatcherTimer]::new()
        $poll.Interval = [TimeSpan]::FromMilliseconds(35)
        $poll.Add_Tick({
            if ($ui.Init -and $ui.Init.IsFaulted -and !$ui.Ended) {
                $ui.Ended = $true
                $ui.Hint.Text = "$($ui.StartError) $($ui.Init.Exception.GetBaseException().Message)"
            }
            if (!$ui.PageReady -and !$ui.Ended -and $ui.View.CoreWebView2) {
                $ui.PageReady = $true
                try {
                    $core = $ui.View.CoreWebView2
                    $core.Settings.AreDevToolsEnabled = $false
                    $core.Settings.AreDefaultContextMenusEnabled = $false
                    $core.Add_NewWindowRequested({ param($sender, $eventArgs) $eventArgs.Handled = $true })
                    $core.SetVirtualHostNameToFolderMapping('terminal.bridge.invalid', $ui.Site,
                        [Microsoft.Web.WebView2.Core.CoreWebView2HostResourceAccessKind]::Deny)
                    $bridgeTerminal = $ui
                    $core.Add_NavigationStarting({
                        param($sender, $eventArgs)
                        if ($eventArgs.Uri -ne 'https://terminal.bridge.invalid/index.html') { $eventArgs.Cancel = $true }
                    }.GetNewClosure())
                    $core.Add_WebMessageReceived({
                        param($sender, $eventArgs)
                        if ($eventArgs.Source -ne 'https://terminal.bridge.invalid/index.html' -or $bridgeTerminal.Ended) { return }
                        $json = $eventArgs.WebMessageAsJson
                        $frame = ConvertFrom-Json -InputObject $json
                        try {
                            if ($frame.kind -eq 'open' -and !$bridgeTerminal.Job) {
                                $bridgeTerminal.Request.cols = $frame.cols
                                $bridgeTerminal.Request.rows = $frame.rows
                                $bridgeTerminal.Job = & $bridgeTerminal.Worker $bridgeTerminal.Request
                            } elseif ($bridgeTerminal.Job -and !$bridgeTerminal.Job.Process.HasExited -and $frame.kind -in 'input','size') {
                                $bytes = [Text.Encoding]::UTF8.GetBytes($json + [Environment]::NewLine)
                                $stream = $bridgeTerminal.Job.Process.StandardInput.BaseStream
                                $stream.Write($bytes, 0, $bytes.Length)
                                $stream.Flush()
                            }
                        } catch {
                            $bridgeTerminal.Ended = $true
                            $bridgeTerminal.Hint.Text = "$($bridgeTerminal.StartError) $($_.Exception.Message)"
                        }
                    }.GetNewClosure())
                    $core.Navigate($ui.Url)
                } catch { $ui.Hint.Text = "$($ui.StartError) $($_.Exception.Message)" }
            }
            $job = $ui.Job
            if (!$job -or !$job.Output) { return }
            for ($count = 0; $count -lt 100 -and $job.Output.IsCompleted; $count++) {
                $line = $job.Output.GetAwaiter().GetResult()
                if ($null -eq $line) {
                    $job.Output = $null
                    $ui.Ended = $true
                    if (!$ui.Error) { $ui.Hint.Text = $ui.Finished }
                    break
                }
                $job.Output = $job.Process.StandardOutput.ReadLineAsync()
                $frame = ConvertFrom-Json -InputObject $line
                if ($frame.kind -eq 'terminal') { $ui.View.CoreWebView2.PostWebMessageAsJson($line) }
                if ($frame.error) { $ui.Error = $true; $ui.Hint.Text = $frame.error }
            }
        }.GetNewClosure())
        $poll.Start()
        $form.Add_Loaded({
            try { $ui.Init = $ui.View.EnsureCoreWebView2Async($null) }
            catch { $ui.Hint.Text = "$($ui.StartError) $($_.Exception.Message)" }
        }.GetNewClosure())
        [void] $form.ShowDialog()
    } catch {
        if ($Session.Id) { $NativeHistoryStatus.Text = $_.Exception.Message }
        else { [void] [Windows.MessageBox]::Show($window, $_.Exception.Message, (Get-BridgeText 'Terminal nativo')) }
    } finally {
        if ($poll) { $poll.Stop() }
        if ($ui.Job) {
            $process = $ui.Job.Process
            $process.StandardInput.Close()
            if (!$process.WaitForExit(2500)) { $process.Kill(); $process.WaitForExit() }
            $process.Dispose()
        }
        if ($view) { $view.Dispose() }
        if ($lock) {
            $lock.Dispose()
            $state.NativeTurn = $null
            Update-NativeComposer
            Show-Status
            Start-NativeHistoryRead $Session.NativeAgent
            if ($Session.Id) { Start-NativeHistoryRead $Session.NativeAgent $Session -Quiet }
        }
    }
}

function Open-NativeCodexDesktop($Session, [string] $Command) {
    if ($Session.NativeAgent -ne 'codex' -or $Session.Id -notmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') { return }
    try {
        Start-Process -FilePath "codex://threads/$($Session.Id)" -ErrorAction Stop
        if ($Command) { $NativeHistoryStatus.Text = Get-BridgeText 'Na mesma conversa no Codex Desktop, digite {0}.' @($Command) }
    } catch {
        $NativeHistoryStatus.Text = Get-BridgeText 'Não foi possível abrir esta sessão no Codex Desktop. {0}' @($_.Exception.Message)
    }
}
