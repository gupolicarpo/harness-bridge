param(
    [Parameter(Mandatory)][string] $CompilerPath,
    [Parameter(Mandatory)][string] $OutputDirectory,
    [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+(?:-[a-zA-Z0-9.-]+)?$')]
    [string] $Version = '0.1.0-preview.1',
    [string] $Revision = 'HEAD'
)

$ErrorActionPreference = 'Stop'
$repository = Split-Path -Parent $PSScriptRoot
$compiler = (Resolve-Path -LiteralPath $CompilerPath).Path
$node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
$nodeHome = Split-Path -Parent $node
$npm = (Get-Command npm.cmd -CommandType Application | Select-Object -First 1).Source
$signature = Get-AuthenticodeSignature -LiteralPath $node
if ($signature.Status -ne 'Valid' -or
    $signature.SignerCertificate.Subject -notmatch 'OpenJS Foundation' -or (& $node -p 'process.arch') -ne 'x64') {
    throw 'Install a signed x64 Node.js distribution to build this installer.'
}
if (([Version] (& $node -p 'process.versions.node')) -lt [Version] '22.12.0') { throw 'Node.js 22.12 or later is required.' }

[void] [IO.Directory]::CreateDirectory($OutputDirectory)
$output = (Resolve-Path -LiteralPath $OutputDirectory).Path
$build = Join-Path $output ('build-' + [Guid]::NewGuid().ToString('N'))
$source = Join-Path $build 'source'
[void] [IO.Directory]::CreateDirectory($source)
$archive = Join-Path $build 'source.zip'
$commit = git -C $repository rev-parse --verify "$Revision^{commit}"
if ($LASTEXITCODE) { throw 'The source revision could not be resolved.' }

git -C $repository archive --format=zip -o $archive $commit -- app launcher 'Build Launcher.ps1' package.json package-lock.json LICENSE LICENSE-CONCORD requirements-media.txt
if ($LASTEXITCODE) { throw 'Could not export the tracked release sources.' }
Expand-Archive -LiteralPath $archive -DestinationPath $source

@'
const fs = require('node:fs');
const lock = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
for (const entry of Object.values(lock.packages)) {
  if (!entry.resolved) continue;
  const url = new URL(entry.resolved);
  if (url.protocol !== 'https:' || url.host !== 'registry.npmjs.org' ||
      url.username || url.password || url.search || !entry.integrity) {
    throw new Error('All dependencies must use public npm registry URLs and an integrity hash.');
  }
}
'@ | & $node - (Join-Path $source 'package-lock.json')
if ($LASTEXITCODE) { throw 'Dependency source validation failed.' }

$userConfig = Join-Path $build 'user.npmrc'
$globalConfig = Join-Path $build 'global.npmrc'
[IO.File]::WriteAllText($userConfig, '')
[IO.File]::WriteAllText($globalConfig, '')
Push-Location -LiteralPath $source
try {
    & $npm ci --omit=dev --ignore-scripts --no-audit --no-fund --registry=https://registry.npmjs.org "--userconfig=$userConfig" "--globalconfig=$globalConfig"
    if ($LASTEXITCODE) { throw 'Could not install the locked production dependencies.' }
    if (Get-ChildItem -LiteralPath 'node_modules' -Recurse -Directory -Filter 'claude-agent-sdk*') {
        throw 'The Claude Agent SDK must be installed separately from the release payload.'
    }
    & (Join-Path $source 'Build Launcher.ps1')
} finally { Pop-Location }

$runtime = Join-Path $source 'runtime'
[void] [IO.Directory]::CreateDirectory($runtime)
Copy-Item -LiteralPath $node -Destination (Join-Path $runtime 'node.exe')
Copy-Item -LiteralPath (Join-Path $nodeHome 'LICENSE') -Destination (Join-Path $runtime 'LICENSE-node.txt')
& $compiler "/DBridgeVersion=$Version" "/DReleaseDir=$output" "/DPayloadDir=$source" (Join-Path $source 'launcher\HarnessBridge.iss')
if ($LASTEXITCODE) { throw 'Inno Setup could not compile the installer.' }

$installer = Join-Path $output "HarnessBridge-$Version-windows-x64-setup.exe"
$sha = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$installer.sha256", "$sha  $([IO.Path]::GetFileName($installer))" + [Environment]::NewLine)
[pscustomobject] @{ Revision = $commit; Installer = $installer; SHA256 = $sha; BuildSource = $source }
