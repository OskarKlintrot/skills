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
    return Join-Path $script:StateDir (($SessionId -replace '[^\w.-]', '_') + '.loaded')
}

function Test-PrSkillLoad {
    param([string]$ToolName, $ToolArgs)
    if ($ToolName -match '^(?i)skill$') {
        $skill = Get-ArgString $ToolArgs @('skill', 'name')
        if ($skill -and $skill.Trim() -match '^(?i)(pr|oskar-tools:pr)$') { return $true }
        $uri = Get-ArgString $ToolArgs @('uri')
        if ($uri -and $uri -match '(?i)(^|[\\/])skills[\\/]pr[\\/]SKILL\.md$') { return $true }
    }
    elseif ($ToolName -match '^(?i)(view|read)$') {
        $path = Get-ArgString $ToolArgs @('path', 'file_path', 'filePath')
        if ($path -and $path -match '(?i)(^|[\\/])skills[\\/]pr[\\/]SKILL\.md$') { return $true }
    }
    return $false
}

function Test-ShellPrChange {
    param([string]$Command, [bool]$IsPowerShell)
    foreach ($segment in (Split-ShellCommand -Command $Command -IsPowerShell $IsPowerShell)) {
        $tokens = @($segment | Where-Object { $_ -notmatch '^[A-Za-z_][A-Za-z0-9_]*=' })
        if ($tokens.Count -lt 3) { continue }
        switch (Get-CommandBaseName $tokens[0]) {
            'gh' { if ($tokens[1] -eq 'pr' -and $tokens[2] -in 'create', 'new', 'edit') { return $true } }
            'az' { if ($tokens.Count -ge 4 -and $tokens[1] -eq 'repos' -and $tokens[2] -eq 'pr' -and $tokens[3] -in 'create', 'update') { return $true } }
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
    # Without a session id the skill load cannot be tracked, so never block.
    if ($null -eq $toolArgs -or -not $sessionId) { exit 0 }

    $marker = Get-MarkerPath $sessionId
    if (Test-PrSkillLoad -ToolName $toolName -ToolArgs $toolArgs) {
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
