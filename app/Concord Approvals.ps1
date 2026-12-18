function Add-RoomApprovalCard($Item, $Label, $Request) {
    $hostPanel = if ($Item -eq $state.NativeTurn) { $NativeApprovalCards } else { $RoomApprovalCards }
    $card = [Windows.Controls.Border]::new()
    $card.Padding = '10'
    $card.Margin = '0,0,0,8'
    $card.Background = [Windows.Media.BrushConverter]::new().ConvertFromString('#232733')
    $card.CornerRadius = '8'
    $panel = [Windows.Controls.StackPanel]::new()
    $title = [Windows.Controls.TextBlock]::new()
    $title.Text = (Get-BridgeText 'Autorização · {0}' @($Label))
    $title.FontWeight = 'SemiBold'
    [void] $panel.Children.Add($title)
    $details = [Windows.Controls.TextBox]::new()
    $details.Text = @((Get-BridgeText ([string] $Request.tool)), (ConvertTo-Json -InputObject $Request.details -Depth 30)) -join [Environment]::NewLine
    $details.IsReadOnly = $true
    $details.TextWrapping = 'Wrap'
    $details.MaxHeight = 120
    $details.VerticalScrollBarVisibility = 'Auto'
    [void] $panel.Children.Add($details)
    $buttons = [Windows.Controls.StackPanel]::new()
    $buttons.Orientation = 'Horizontal'
    foreach ($allow in $false,$true) {
        $button = [Windows.Controls.Button]::new()
        $button.Content = if ($allow) { Get-BridgeText 'Autorizar uma vez' } else { Get-BridgeText 'Recusar' }
        $button.Style = $window.Resources['SecondaryButton']
        $button.Margin = '0,6,8,0'
        $button.Add_Click({
            try {
                if (!$Item.Process.HasExited) {
                    $response = ConvertTo-Json -Compress @{ id = $Request.id; allow = $allow }
                    $bytes = [Text.Encoding]::UTF8.GetBytes($response + [Environment]::NewLine)
                    $stream = $Item.Process.StandardInput.BaseStream
                    $stream.Write($bytes, 0, $bytes.Length)
                    $stream.Flush()
                }
            } catch {
                $details.AppendText([Environment]::NewLine + (Get-BridgeText 'O pedido de autorização expirou.'))
            } finally { [void] $hostPanel.Children.Remove($card) }
        }.GetNewClosure())
        [void] $buttons.Children.Add($button)
    }
    [void] $panel.Children.Add($buttons)
    $card.Child = $panel
    $card.Tag = $Item
    $card.Uid = [string] $Request.id
    [void] $hostPanel.Children.Add($card)
}

function Read-NativeRoomCall($Item, [string] $Label) {
    while ($Item.Output -and $Item.Output.IsCompleted) {
        $line = $Item.Output.GetAwaiter().GetResult()
        if ($null -eq $line) { $Item.Output = $null; break }
        $Item.Output = $Item.Process.StandardOutput.ReadLineAsync()
        $frame = ConvertFrom-Json -InputObject $line
        if ($frame.kind -in 'delegation-start','delegation-result') {
            try { Receive-BridgeDelegation $frame }
            catch { Write-BridgeEvent 'room.delegation' 'persist-failed' $frame.agent $_ }
            continue
        }
        if ($frame.kind -eq 'approval-expired') {
            foreach ($hostPanel in $RoomApprovalCards,$NativeApprovalCards) {
                foreach ($card in @($hostPanel.Children | Where-Object { $_.Tag -eq $Item -and $_.Uid -eq [string] $frame.id })) {
                    [void] $hostPanel.Children.Remove($card)
                }
            }
            continue
        }
        if ($frame.kind -ne 'approval') { $Item.Result = $frame; continue }
        if (!$Item.Process.HasExited) { Add-RoomApprovalCard $Item $Label $frame }
    }
    if ($Item.Process.HasExited) {
        foreach ($hostPanel in $RoomApprovalCards,$NativeApprovalCards) {
            foreach ($card in @($hostPanel.Children | Where-Object Tag -eq $Item)) { [void] $hostPanel.Children.Remove($card) }
        }
    }
}
