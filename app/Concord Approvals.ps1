function Show-RoomApproval($Label, $Request) {
    $form = [Windows.Window]::new()
    $form.Owner = $window
    $form.Title = (Get-BridgeText 'Autorização · {0}' @($Label))
    $form.Width = 680
    $form.Height = 470
    $form.WindowStartupLocation = 'CenterOwner'
    $form.Background = $window.Background
    $panel = [Windows.Controls.DockPanel]::new()
    $panel.Margin = [Windows.Thickness]::new(16)
    $buttons = [Windows.Controls.StackPanel]::new()
    $buttons.Orientation = 'Horizontal'
    $buttons.HorizontalAlignment = 'Right'
    [Windows.Controls.DockPanel]::SetDock($buttons, 'Bottom')
    foreach ($labelText in (Get-BridgeText 'Recusar'),(Get-BridgeText 'Autorizar uma vez')) {
        $button = [Windows.Controls.Button]::new()
        $button.Content = $labelText
        $button.Margin = [Windows.Thickness]::new(8,12,0,0)
        if ($labelText -eq (Get-BridgeText 'Recusar')) { $button.IsCancel = $true }
        else { $button.Add_Click({ $form.DialogResult = $true }.GetNewClosure()) }
        $null = $buttons.Children.Add($button)
    }
    $null = $panel.Children.Add($buttons)
    $text = [Windows.Controls.TextBox]::new()
    $details = ConvertTo-Json -InputObject $Request.details -Depth 30
    $text.Text = @($Request.tool, '', $details) -join [Environment]::NewLine
    $text.IsReadOnly = $true
    $text.TextWrapping = 'Wrap'
    $text.VerticalScrollBarVisibility = 'Auto'
    $text.Background = $window.Background
    $text.Foreground = $window.Foreground
    $null = $panel.Children.Add($text)
    $form.Content = $panel
    return ($form.ShowDialog() -eq $true)
}

function Read-NativeRoomCall($Item, [string] $Label) {
    while ($Item.Output -and $Item.Output.IsCompleted) {
        $line = $Item.Output.GetAwaiter().GetResult()
        if ($null -eq $line) { $Item.Output = $null; break }
        $Item.Output = $Item.Process.StandardOutput.ReadLineAsync()
        $frame = ConvertFrom-Json -InputObject $line
        if ($frame.kind -ne 'approval') { $Item.Result = $frame; continue }
        if ($Item.Process.HasExited) { continue }
        $state.ApprovalOpen = $true
        try {
            $allowed = Show-RoomApproval $Label $frame
            if (!$Item.Process.HasExited) {
                $response = ConvertTo-Json -Compress @{ id = $frame.id; allow = [bool] $allowed }
                $bytes = [Text.Encoding]::UTF8.GetBytes($response + [Environment]::NewLine)
                $Item.Process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
                $Item.Process.StandardInput.BaseStream.Flush()
            }
        } finally { $state.ApprovalOpen = $false }
    }
}
