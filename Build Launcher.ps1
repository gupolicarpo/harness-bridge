$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (!(Test-Path -LiteralPath $compiler)) { throw 'O compilador do .NET Framework 4.x não foi encontrado.' }
$source = Join-Path $PSScriptRoot 'launcher\HarnessBridgeLauncher.cs'
$destination = Join-Path $PSScriptRoot 'app\Harness Bridge.exe'
& $compiler /nologo /target:winexe /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "/out:$destination" $source
if ($LASTEXITCODE -ne 0) { throw 'Não foi possível compilar o launcher.' }
