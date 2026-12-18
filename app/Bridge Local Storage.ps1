function Write-ConversationFile([string] $Path, [string] $Text) {
    $temporary = $Path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        [IO.File]::WriteAllText($temporary, $Text, [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally { [IO.File]::Delete($temporary) }
}

Add-Type -AssemblyName System.Security

function Read-BridgeProtectedRecord([string] $Path) {
    if (![IO.File]::Exists($Path)) { return }
    $hex = [IO.File]::ReadAllText($Path).Trim()
    if (!$hex -or ($hex.Length % 2) -or $hex -notmatch '^[0-9a-f]+$') { throw 'Invalid protected Bridge record.' }
    $encrypted = [byte[]]::new($hex.Length / 2)
    for ($i = 0; $i -lt $encrypted.Length; $i++) {
        $encrypted[$i] = [Convert]::ToByte($hex.Substring($i * 2, 2), 16)
    }
    $bytes = [Security.Cryptography.ProtectedData]::Unprotect($encrypted, $null, 'CurrentUser')
    try { ConvertFrom-Json ([Text.Encoding]::Unicode.GetString($bytes)) }
    finally { [Array]::Clear($bytes, 0, $bytes.Length) }
}

function Write-BridgeProtectedRecord([string] $Path, $Record) {
    $bytes = [Text.Encoding]::Unicode.GetBytes((ConvertTo-Json $Record -Depth 4 -Compress))
    try {
        $encrypted = [Security.Cryptography.ProtectedData]::Protect($bytes, $null, 'CurrentUser')
        # Match the hexadecimal DPAPI format used by Windows PowerShell for existing connections.
        Write-ConversationFile $Path ([BitConverter]::ToString($encrypted).Replace('-', ''))
    } finally { [Array]::Clear($bytes, 0, $bytes.Length) }
}
