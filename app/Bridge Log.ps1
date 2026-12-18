$bridgeLogPath = Join-Path (Split-Path -Parent $directory) 'logs\bridge.jsonl'

function Write-BridgeEvent([string] $Operation, [string] $Code, [string] $Provider, $Failure) {
    try {
        $entry = [ordered] @{
            time = [DateTimeOffset]::Now.ToString('o')
            operation = $Operation
            code = $Code
        }
        if ($Provider) { $entry.provider = $Provider }
        if ($Failure) {
            $exception = if ($Failure -is [Management.Automation.ErrorRecord]) { $Failure.Exception } else { $Failure }
            $base = $exception.GetBaseException()
            $entry.exception = $base.GetType().Name
            $entry.hresult = '0x{0:X8}' -f $base.HResult
            if ($Failure.InvocationInfo.ScriptName -and (Split-Path -Parent $Failure.InvocationInfo.ScriptName) -eq $PSScriptRoot) {
                $entry.source = Split-Path -Leaf $Failure.InvocationInfo.ScriptName
                $entry.line = $Failure.InvocationInfo.ScriptLineNumber
            }
        }
        [void] [IO.Directory]::CreateDirectory((Split-Path -Parent $bridgeLogPath))
        if ([IO.File]::Exists($bridgeLogPath) -and [IO.FileInfo]::new($bridgeLogPath).Length -ge 1MB) {
            $previous = $bridgeLogPath + '.1'
            [IO.File]::Delete($previous)
            [IO.File]::Move($bridgeLogPath, $previous)
        }
        [IO.File]::AppendAllText($bridgeLogPath, ((ConvertTo-Json -InputObject $entry -Compress) + [Environment]::NewLine), [Text.UTF8Encoding]::new($false))
    } catch { [Diagnostics.Trace]::TraceWarning('Harness Bridge could not write its local diagnostic log.') }
}

function Get-BridgeLogTail {
    if (![IO.File]::Exists($bridgeLogPath)) { return @() }
    foreach ($line in Get-Content -LiteralPath $bridgeLogPath -Encoding UTF8 -Tail 30) {
        try { ConvertFrom-Json -InputObject $line } catch { continue }
    }
}
