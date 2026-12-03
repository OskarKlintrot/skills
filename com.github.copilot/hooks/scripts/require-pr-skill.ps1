#Requires -Version 7
# Requires the `pr` skill (skills/pr/SKILL.md) to be loaded before the agent creates or updates a pull request.
# postToolUse on `skill`/`view`: records that the skill was loaded in this session.
# preToolUse on shell and pull request tools: denies PR create/update calls until it has been loaded.
# Prints nothing (default permission flow) when the call is fine, unrelated, or cannot be parsed.
param(
    [string]$Payload
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Reuses the shell parsing helpers; the dot-sourced script's own param block would reset $Payload.
$inputPayload = $Payload
. (Join-Path $PSScriptRoot 'enforce-git-conventions.ps1')
$Payload = $inputPayload

$script:StateDir = Join-Path ([System.IO.Path]::GetTempPath()) 'copilot-pr-skill'

function Get-MarkerPath {
    param([string]$SessionId)
    $hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $hasher.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($SessionId))
        $name = [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
        return Join-Path $script:StateDir "$name.loaded"
    }
    finally {
        $hasher.Dispose()
    }
}

function Get-ComparablePath {
    param([string]$Path)
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    if ($IsWindows -and $fullPath.StartsWith('\\?\', [StringComparison]::OrdinalIgnoreCase)) {
        if ($fullPath.StartsWith('\\?\UNC\', [StringComparison]::OrdinalIgnoreCase)) {
            return '\\' + $fullPath.Substring(8)
        }
        return $fullPath.Substring(4)
    }
    return $fullPath
}

function Test-PrSkillPath {
    param([string]$Path, [string]$Cwd)
    if ($Path -match '^[a-zA-Z][a-zA-Z0-9+.-]*://') { return $false }

    $hookDirectory = Get-Item -LiteralPath (Split-Path $PSScriptRoot -Parent)
    $target = $hookDirectory.ResolveLinkTarget($true)
    if ($target) { $hookDirectory = $target }
    $skillsDirectory = Get-ComparablePath (Join-Path $hookDirectory.FullName '..' '..' 'skills')
    $candidate = Get-ComparablePath ([System.IO.Path]::GetFullPath($Path, $Cwd))
    $comparison = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    if ([string]::Equals($candidate, (Join-Path $skillsDirectory 'pr' 'SKILL.md'), $comparison)) { return $true }

    $homeDir = if ($env:COPILOT_HOME) { $env:COPILOT_HOME } else { Join-Path $HOME '.copilot' }
    $globalSkills = Get-Item -LiteralPath (Join-Path $homeDir 'skills') -ErrorAction SilentlyContinue
    if ($globalSkills) {
        $target = $globalSkills.ResolveLinkTarget($true)
        if ($target -and [string]::Equals((Get-ComparablePath $target.FullName), $skillsDirectory, $comparison)) {
            return [string]::Equals($candidate, (Get-ComparablePath (Join-Path $globalSkills.FullName 'pr' 'SKILL.md')), $comparison)
        }
    }
    return $false
}

function Test-PrSkillLoad {
    param([string]$ToolName, $ToolArgs, [string]$Cwd)
    if ($ToolName -match '^(?i)skill$') {
        $skill = Get-ArgString $ToolArgs @('skill', 'name')
        if ($skill -and $skill.Trim() -match '^(?i)(pr|oskar-tools:pr)$') { return $true }
    }
    elseif ($ToolName -match '^(?i)(view|read)$') {
        $path = Get-ArgString $ToolArgs @('path', 'file_path', 'filePath')
        if ($path -and (Test-PrSkillPath -Path $path -Cwd $Cwd)) { return $true }
    }
    return $false
}

function Get-NextSubcommand {
    param([string[]]$Tokens, [int]$Index, [string]$Tool)
    while ($Index -lt $Tokens.Count -and $Tokens[$Index].StartsWith('-')) {
        $option = $Tokens[$Index]
        if ($option -in '-h', '--help') { return $null }
        if (($Tool -eq 'gh' -and $option -in '-R', '--repo', '--hostname') -or
            ($Tool -eq 'az' -and $option -in '-o', '--output', '--query', '--subscription')) {
            $Index += 2
        }
        else {
            $Index++
        }
    }
    if ($Index -ge $Tokens.Count) { return $null }
    return @{ Value = $Tokens[$Index]; Next = $Index + 1 }
}

function Test-ShellPrChange {
    param([string]$Command, [bool]$IsPowerShell)
    foreach ($segment in (Split-ShellCommand -Command $Command -IsPowerShell $IsPowerShell)) {
        $tokens = @($segment | Where-Object { $_ -notmatch '^[A-Za-z_][A-Za-z0-9_]*=' })
        if ($tokens.Count -lt 3) { continue }
        switch (Get-CommandBaseName $tokens[0]) {
            'gh' {
                $first = Get-NextSubcommand $tokens 1 'gh'
                if (-not $first -or $first.Value -ne 'pr') { break }
                $action = Get-NextSubcommand $tokens $first.Next 'gh'
                if ($action -and $action.Value -in 'create', 'new', 'edit') { return $true }
            }
            'az' {
                $first = Get-NextSubcommand $tokens 1 'az'
                if (-not $first -or $first.Value -ne 'repos') { break }
                $second = Get-NextSubcommand $tokens $first.Next 'az'
                if (-not $second -or $second.Value -ne 'pr') { break }
                $action = Get-NextSubcommand $tokens $second.Next 'az'
                if ($action -and $action.Value -in 'create', 'update') { return $true }
            }
        }
    }
    return $false
}

function Test-PrChange {
    param([string]$ToolName, $ToolArgs)
    if ($ToolName -match '^(?i)(bash|powershell|pwsh|shell)$') {
        $command = Get-ArgString $ToolArgs @('command')
        return [bool]($command -and (Test-ShellPrChange -Command $command -IsPowerShell ($ToolName -match '^(?i)(powershell|pwsh)$')))
    }
    # GitHub/GitHub Enterprise app and MCP tools.
    if ($ToolName -match '(?i)(^|[-_])(create|update)_pull_request$') { return $true }
    # Azure DevOps MCP tool; other actions (vote, reviewers, ...) don't touch the PR description.
    if ($ToolName -match '(?i)pull_request_write$') {
        $action = Get-ArgString $ToolArgs @('action')
        return [bool]($action -and $action -match '^(?i)(create|update)$')
    }
    return $false
}

try {
    [Console]::InputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    if (-not $Payload) { $Payload = [Console]::In.ReadToEnd() }
    $data = $Payload | ConvertFrom-Json

    $props = $data.PSObject.Properties
    $toolName = if ($props['toolName']) { $data.toolName } elseif ($props['tool_name']) { $data.tool_name } else { '' }
    $toolArgs = if ($props['toolArgs']) { $data.toolArgs } elseif ($props['tool_input']) { $data.tool_input } else { $null }
    if ($toolArgs -is [string]) {
        try { $toolArgs = $toolArgs | ConvertFrom-Json } catch { $toolArgs = $null }
    }
    $sessionId = if ($props['sessionId']) { $data.sessionId } elseif ($props['session_id']) { $data.session_id } else { $null }
    $cwd = if ($props['cwd'] -and $data.cwd) { $data.cwd } else { (Get-Location).Path }
    # Without a session id the skill load cannot be tracked, so never block.
    if ($null -eq $toolArgs -or -not $sessionId) { exit 0 }

    $marker = Get-MarkerPath $sessionId
    if (Test-PrSkillLoad -ToolName $toolName -ToolArgs $toolArgs -Cwd $cwd) {
        New-Item -ItemType Directory -Force $script:StateDir | Out-Null
        Set-Content -LiteralPath $marker -Value '' -NoNewline
        Get-ChildItem -LiteralPath $script:StateDir -Filter '*.loaded' |
            Where-Object LastWriteTime -lt (Get-Date).AddDays(-7) |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
    elseif ((Test-PrChange -ToolName $toolName -ToolArgs $toolArgs) -and -not (Test-Path -LiteralPath $marker)) {
        $reason = 'PR skill required: load the `pr` skill with the skill tool (or read its skills/pr/SKILL.md) before creating or updating a pull request, write the PR body with its template, then try again.'
        @{ permissionDecision = 'deny'; permissionDecisionReason = $reason } | ConvertTo-Json -Compress
    }
}
catch {
    # Never block a tool call because the hook itself failed.
}
exit 0
