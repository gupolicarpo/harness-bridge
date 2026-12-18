function Get-AgentWorktree([string] $Folder, [string] $Room, [string] $Agent, [switch] $Create) {
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (!$git -or $Agent -notin 'claude','codex','gemini','qwen','deepseek' -or !$Room) {
        if ($Create) { throw (Get-BridgeText 'As cópias por agente precisam do Git e de uma sala salva.') }
        return
    }
    $repo = Invoke-ConcordGit $git.Source $Folder 'rev-parse --show-toplevel --path-format=absolute --git-common-dir'
    if ($repo.Code -ne 0 -or $repo.Lines.Count -ne 2) {
        if ($Create) { throw (Get-BridgeText 'Escolha uma pasta em um repositório Git com pelo menos um commit.') }
        return
    }
    $root = [IO.Path]::GetFullPath($repo.Lines[0])
    $common = [IO.Path]::GetFullPath($repo.Lines[1])
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $key = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$Folder|$Room".ToLowerInvariant()))).Replace('-','').Substring(0,20).ToLowerInvariant()
    } finally { $sha.Dispose() }
    $parent = Join-Path (Join-Path $directory 'agent-worktrees') $key
    $path = Join-Path $parent $Agent
    $branch = "bridge/$key/$Agent"
    $baseline = Join-Path $parent 'room.base'
    if (![IO.Directory]::Exists($path)) {
        if (!$Create) { return }
        [void] [IO.Directory]::CreateDirectory($parent)
        if (![IO.File]::Exists($baseline)) {
            $head = Invoke-ConcordGit $git.Source $root 'rev-parse --verify HEAD'
            if ($head.Code -ne 0) { throw (Get-BridgeText 'Escolha uma pasta em um repositório Git com pelo menos um commit.') }
            Write-ConversationFile $baseline $head.Lines[0]
        }
        $revision = [IO.File]::ReadAllText($baseline)
        if ($revision -notmatch '^[a-f0-9]{40,64}$') { throw (Get-BridgeText 'A referência Git da sala é inválida.') }
        $result = Invoke-ConcordGit $git.Source $root "-c core.hooksPath=NUL worktree add -b $branch `"$path`" $revision"
        if ($result.Code -ne 0) { throw (Get-BridgeText 'O Git não conseguiu criar a cópia isolada do agente {0}.' @($Agent)) }
    }
    $check = Invoke-ConcordGit $git.Source $path 'rev-parse --show-toplevel --path-format=absolute --git-common-dir'
    if ($check.Code -ne 0 -or $check.Lines.Count -ne 2 -or [IO.Path]::GetFullPath($check.Lines[0]) -ine $path -or
        [IO.Path]::GetFullPath($check.Lines[1]) -ine $common) {
        throw (Get-BridgeText 'A cópia do agente não pertence ao repositório do projeto.')
    }
    $relative = $Folder.Substring($root.Length).TrimStart('\','/')
    $working = if ($relative) { Join-Path $path $relative } else { $path }
    if (![IO.Directory]::Exists($working)) {
        throw (Get-BridgeText 'A pasta selecionada precisa existir no último commit para usar cópias isoladas.')
    }
    $base = if ([IO.File]::Exists($baseline)) { [IO.File]::ReadAllText($baseline) }
    return @{ Folder = $working; Root = $path; Base = $base }
}

function Remove-WorktreeTurnSnapshot($Snapshot) {
    if (!$Snapshot) { return }
    $path = [IO.Path]::GetFullPath($Snapshot.Path)
    if ([IO.Path]::GetDirectoryName($path) -ine [IO.Path]::GetFullPath($directory).TrimEnd('\','/') -or
        [IO.Path]::GetFileName($path) -notmatch '^turn-git-[a-f0-9]{32}$') { return }
    try {
        if ([IO.Directory]::Exists($path)) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop }
    } catch { Write-BridgeEvent 'room.diff' 'cleanup-failed' '' $_ }
}

function Read-WorktreeTurnTree($Snapshot) {
    $read = Invoke-ConcordGit $Snapshot.Git $Snapshot.Folder 'read-tree HEAD' $Snapshot.Environment
    if ($read.Code -ne 0) { throw 'Git could not read HEAD into the temporary index.' }
    $stage = Invoke-ConcordGit $Snapshot.Git $Snapshot.Folder "add -A -- $($Snapshot.Paths)" $Snapshot.Environment
    if ($stage.Code -ne 0) { throw 'Git could not snapshot the isolated checkout.' }
    $tree = Invoke-ConcordGit $Snapshot.Git $Snapshot.Folder 'write-tree' $Snapshot.Environment
    if ($tree.Code -ne 0 -or $tree.Lines[0] -notmatch '^[a-f0-9]{40,64}$') { throw 'Git could not write the snapshot tree.' }
    return $tree.Lines[0]
}

function Start-WorktreeTurnSnapshot([string] $Folder) {
    $git = (Get-Command git.exe -ErrorAction Stop).Source
    $objects = Invoke-ConcordGit $git $Folder 'rev-parse --path-format=absolute --git-path objects'
    if ($objects.Code -ne 0 -or !$objects.Lines[0]) { throw 'Git could not locate its object directory.' }
    $filters = Invoke-ConcordGit $git $Folder 'config --name-only --get-regexp "^filter\..*\.(clean|process|required)$"'
    if ($filters.Code -gt 1) { throw 'Git could not read its configured content filters.' }
    $path = Join-Path $directory ('turn-git-' + [Guid]::NewGuid().ToString('N'))
    $paths = '. ":(exclude,icase,glob)**/.env" ":(exclude,icase,glob)**/.env.*" ":(exclude,icase,glob)**/*.pem" ":(exclude,icase,glob)**/*.pfx" ":(exclude,icase,glob)**/*.key"'
    $snapshot = @{ Folder = $Folder; Git = $git; Path = $path; Paths = $paths; Environment = @{
        GIT_INDEX_FILE = (Join-Path $path 'index')
        GIT_OBJECT_DIRECTORY = (Join-Path $path 'objects')
        GIT_ALTERNATE_OBJECT_DIRECTORIES = $objects.Lines[0]
    } }
    $configCount = [int] $env:GIT_CONFIG_COUNT
    foreach ($filter in $filters.Lines | Select-Object -Unique) {
        $snapshot.Environment["GIT_CONFIG_KEY_$configCount"] = $filter
        $snapshot.Environment["GIT_CONFIG_VALUE_$configCount"] = if ($filter.EndsWith('.required')) { 'false' } else { '' }
        $configCount++
    }
    $snapshot.Environment.GIT_CONFIG_COUNT = [string] $configCount
    try {
        [void] [IO.Directory]::CreateDirectory($snapshot.Environment.GIT_OBJECT_DIRECTORY)
        $snapshot.Before = Read-WorktreeTurnTree $snapshot
        return $snapshot
    } catch {
        Remove-WorktreeTurnSnapshot $snapshot
        throw
    }
}

function Complete-WorktreeTurnSnapshot($Snapshot) {
    $after = Read-WorktreeTurnTree $Snapshot
    if ($after -eq $Snapshot.Before) { return }
    $range = "$($Snapshot.Before) $after"
    $status = Invoke-ConcordGit $Snapshot.Git $Snapshot.Folder "diff --name-status --no-ext-diff $range -- $($Snapshot.Paths)" $Snapshot.Environment
    $patch = Invoke-ConcordGit $Snapshot.Git $Snapshot.Folder "diff --no-color --no-ext-diff --no-textconv --no-relative $range -- $($Snapshot.Paths)" $Snapshot.Environment
    if ($status.Code -ne 0 -or $patch.Code -ne 0) { throw 'Git could not compare the two snapshots.' }
    $storedPatch = [Collections.Generic.List[string]]::new()
    $length = 0
    foreach ($line in $patch.Lines) {
        $length += $line.Length + 1
        if ($length -gt 120000 -or $storedPatch.Count -ge 1500) { break }
        $storedPatch.Add($line)
    }
    return @{
        Folder = $Snapshot.Folder
        Status = @($status.Lines | Select-Object -First 500)
        Patch = $storedPatch.ToArray()
        Add = @($patch.Lines -cmatch '^\+(?!\+\+ )').Count
        Remove = @($patch.Lines -cmatch '^-(?!-- )').Count
        Truncated = $storedPatch.Count -lt $patch.Lines.Count -or $status.Lines.Count -gt 500
    }
}

function Show-RoomWorktreeChanges {
    $choices = [ordered] @{ (Get-BridgeText 'Pasta do projeto') = @{ Folder = $state.Workspace } }
    try {
        $labels = [ordered] @{ claude = 'Claude Code'; codex = 'Codex'; gemini = 'Gemini'; qwen = 'Qwen Code'; deepseek = 'DeepSeek' }
        foreach ($agent in $labels.Keys) {
            $copy = Get-AgentWorktree $state.Workspace $state.ConversationId $agent
            if ($copy) { $choices[$labels[$agent]] = $copy }
        }
        $selection = $choices.Keys | Select-Object -First 1
        if ($choices.Count -gt 1) {
            $entry = Read-ConcordFields (Get-BridgeText 'Ver alterações') @(
                @{ Key = 'copy'; Label = (Get-BridgeText 'Pasta para revisar'); Choices = @($choices.Keys) }
            )
            if (!$entry) { return }
            $selection = $entry.copy
        }
        $target = $choices[$selection]
        Show-ConcordChanges $target.Folder $target.Base
    } catch { Show-ConcordText (Get-BridgeText 'Ver alterações') $_.Exception.Message }
}
