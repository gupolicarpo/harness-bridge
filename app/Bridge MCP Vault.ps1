param([ValidateSet('read','write','delete')][string] $Action, [string] $Path)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Bridge Local Storage.ps1')
switch ($Action) {
    'read' {
        $record = Read-BridgeProtectedRecord $Path
        if ($record) { [Console]::Write((ConvertTo-Json -InputObject $record -Depth 20 -Compress)) }
    }
    'write' {
        $record = ConvertFrom-Json -InputObject ([Console]::In.ReadToEnd())
        Write-BridgeProtectedRecord $Path $record
    }
    'delete' { [IO.File]::Delete($Path) }
}
