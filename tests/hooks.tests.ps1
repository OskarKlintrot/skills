#Requires -Version 7
# Dependency-free tests for the hooks. Run: pwsh -NoProfile -File tests\hooks.tests.ps1
$ErrorActionPreference = 'Stop'
$scripts = Join-Path $PSScriptRoot '..' 'com.github.copilot' 'hooks' 'scripts'
$enforce = Join-Path $scripts 'enforce-git-conventions.ps1'
$failures = 0
$count = 0

function Invoke-Hook {
    param([string]$Script, [string]$Json)
    $Json | pwsh -NoProfile -NonInteractive -File $Script
}

function Test-Case {
    param([string]$Name, [string]$ToolName, $ToolArgs, [bool]$ExpectDeny, [string]$Cwd = $PSScriptRoot, [switch]$VsCodeFormat)
    $script:count++
    $payload = if ($VsCodeFormat) {
        @{ hook_event_name = 'PreToolUse'; session_id = 's'; timestamp = '2026-01-01T00:00:00Z'; cwd = $Cwd; tool_name = $ToolName; tool_input = $ToolArgs }
    }
    else {
        @{ sessionId = 's'; timestamp = 0; cwd = $Cwd; toolName = $ToolName; toolArgs = ($ToolArgs | ConvertTo-Json -Compress -Depth 5) }
    }
    $out = (Invoke-Hook $enforce ($payload | ConvertTo-Json -Compress -Depth 5)) -join "`n"
    $denied = $false
    if ($out.Trim()) {
        $denied = ($out | ConvertFrom-Json).permissionDecision -eq 'deny'
    }
    if ($denied -ne $ExpectDeny) {
        $script:failures++
        Write-Host "FAIL: $Name (expected $(if ($ExpectDeny) { 'deny' } else { 'allow' })) output: $out" -ForegroundColor Red
    }
    else {
        Write-Host "ok:   $Name"
    }
}

function Sh([string]$Command) { @{ command = $Command; description = 'test' } }

# Commit messages (bash)
Test-Case 'bash valid commit' 'bash' (Sh 'git commit -m "feat: Add name to payment card"') $false
Test-Case 'bash valid commit with scope' 'bash' (Sh 'git add . && git commit -m "fix(api): Handle missing card"') $false
Test-Case 'bash invalid type' 'bash' (Sh 'git commit -m "feature: Add card"') $true
Test-Case 'bash lowercase subject' 'bash' (Sh 'git commit -m "feat: add card"') $true
Test-Case 'bash no type' 'bash' (Sh "git commit -m 'Add card'") $true
Test-Case 'bash uppercase type' 'bash' (Sh 'git commit -m "Feat: Add card"') $true
Test-Case 'bash swedish' 'bash' (Sh 'git commit -m "feat: Lägg till kort"') $true
Test-Case 'bash too long' 'bash' (Sh ('git commit -m "feat: ' + ('A' * 70) + '"')) $true
Test-Case 'bash -am' 'bash' (Sh 'git commit -am "docs: Explain setup"') $false
Test-Case 'bash -am invalid' 'bash' (Sh 'git commit -am "updated docs"') $true
Test-Case 'bash --message=' 'bash' (Sh 'git commit --message="test: Add tests"') $false
Test-Case 'bash --message= invalid' 'bash' (Sh 'git commit --message="wip"') $true
Test-Case 'bash git -C' 'bash' (Sh 'git -C /tmp/repo commit -m "wip"') $true
Test-Case 'bash heredoc valid' 'bash' (Sh "git commit -m `"`$(cat <<'EOF'`nbuild: Update pipeline`n`nLonger body.`nEOF`n)`"") $false
Test-Case 'bash heredoc invalid' 'bash' (Sh "git commit -m `"`$(cat <<'EOF'`nUpdate pipeline`nEOF`n)`"") $true
Test-Case 'bash multiple -m first checked' 'bash' (Sh 'git commit -m "refactor: Rename variable" -m "Body text"') $false
Test-Case 'bash amend no-edit' 'bash' (Sh 'git commit --amend --no-edit') $false
Test-Case 'bash fixup' 'bash' (Sh 'git commit --fixup HEAD~1') $false
Test-Case 'bash variable message' 'bash' (Sh 'git commit -m "$MSG"') $false
Test-Case 'bash chained invalid' 'bash' (Sh 'git status; git commit -m "oops" && git push') $true
Test-Case 'bash not git' 'bash' (Sh 'echo "git commit -m oops"') $false
Test-Case 'bash git log' 'bash' (Sh 'git --no-pager log --oneline -5') $false

# Commit messages (PowerShell)
Test-Case 'pwsh valid commit' 'powershell' (Sh 'git commit -m "perf: Use HashSet"') $false
Test-Case 'pwsh invalid commit' 'powershell' (Sh "git commit -m 'Fixed stuff'") $true
Test-Case 'pwsh backtick newline' 'powershell' (Sh 'git commit -m "style: Format code`n`nCo-authored-by: X <x@y>"') $false
Test-Case 'pwsh here-string valid' 'powershell' (Sh "git commit -m @`"`nfeat: Add thing`n`nBody`n`"@") $false
Test-Case 'pwsh here-string invalid' 'powershell' (Sh "git commit -m @'`nadd thing`n'@") $true
Test-Case 'pwsh git.exe' 'powershell' (Sh '& "C:\Program Files\Git\cmd\git.exe" commit -m "nope"') $true

# Commit message from file
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) "gc-hook-tests-$PID"
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    Set-Content -LiteralPath (Join-Path $tmp 'good.txt') -Value "# comment`nfeat: Add file support`n`nBody" -Encoding utf8
    Set-Content -LiteralPath (Join-Path $tmp 'bad.txt') -Value "added file support" -Encoding utf8
    Test-Case 'commit -F valid' 'powershell' (Sh 'git commit -F good.txt') $false -Cwd $tmp
    Test-Case 'commit -F invalid' 'powershell' (Sh 'git commit -F bad.txt') $true -Cwd $tmp
    Test-Case 'commit -F missing' 'powershell' (Sh 'git commit -F missing.txt') $false -Cwd $tmp
}
finally {
    Remove-Item -Recurse -Force $tmp
}

# Branches
Test-Case 'checkout -b valid' 'bash' (Sh 'git checkout -b feature/add-payment-card') $false
Test-Case 'checkout -b invalid' 'bash' (Sh 'git checkout -b add-payment-card') $true
Test-Case 'checkout -b uppercase' 'bash' (Sh 'git checkout -b feature/AddCard') $true
Test-Case 'checkout -b swedish' 'bash' (Sh 'git checkout -b feature/lägg-till') $true
Test-Case 'checkout existing' 'bash' (Sh 'git checkout master') $false
Test-Case 'switch -c valid' 'powershell' (Sh 'git switch -c feature/fix-null-check') $false
Test-Case 'switch -c invalid' 'powershell' (Sh 'git switch -c bugfix/null') $true
Test-Case 'switch --create=' 'powershell' (Sh 'git switch --create=my-branch') $true
Test-Case 'branch create valid' 'bash' (Sh 'git branch feature/new-thing origin/master') $false
Test-Case 'branch create invalid' 'bash' (Sh 'git branch new-thing') $true
Test-Case 'branch delete' 'bash' (Sh 'git branch -D whatever') $false
Test-Case 'branch list' 'bash' (Sh 'git branch --list "feat*"') $false
Test-Case 'branch show-current' 'bash' (Sh 'git branch --show-current') $false
Test-Case 'branch rename invalid' 'bash' (Sh 'git branch -m old-name new_name') $true
Test-Case 'branch rename valid' 'bash' (Sh 'git branch -m feature/better-name') $false
Test-Case 'worktree add -b invalid' 'bash' (Sh 'git worktree add -b temp ../wt') $true
Test-Case 'release branch' 'bash' (Sh 'git checkout -b release/1.2.0') $false

# gh (GitHub and GitHub Enterprise) and az (Azure DevOps)
Test-Case 'gh pr create valid' 'bash' (Sh 'gh pr create --title "feat: Add card" --body "Adds it."') $false
Test-Case 'gh pr create invalid' 'bash' (Sh 'gh pr create --title "Add card" --body "x"') $true
Test-Case 'gh pr create -t invalid' 'powershell' (Sh 'gh pr create -t "add card"') $true
Test-Case 'gh pr create GHE' 'bash' (Sh 'GH_HOST=github.example.com gh pr create --title="WIP"') $true
Test-Case 'gh pr edit invalid' 'bash' (Sh 'gh pr edit 12 --title "Update"') $true
Test-Case 'gh pr merge subject invalid' 'bash' (Sh 'gh pr merge 12 --squash --subject "Merge it"') $true
Test-Case 'gh pr merge subject valid' 'bash' (Sh 'gh pr merge 12 --squash --subject "fix: Correct price"') $false
Test-Case 'gh pr view' 'bash' (Sh 'gh pr view 12') $false
Test-Case 'az pr create invalid' 'powershell' (Sh 'az repos pr create --title "Add card" --source-branch feature/x') $true
Test-Case 'az pr create valid' 'powershell' (Sh 'az repos pr create --title "feat: Add card" --source-branch feature/x') $false
Test-Case 'az pr update merge msg invalid' 'powershell' (Sh 'az repos pr update --id 1 --merge-commit-message "merged"') $true

# MCP / app tools
Test-Case 'ADO PR create invalid' 'azure-devops-repo_pull_request_write' @{ action = 'create'; title = 'Add card'; repositoryId = 'r' } $true
Test-Case 'ADO PR create valid' 'azure-devops-repo_pull_request_write' @{ action = 'create'; title = 'feat: Add card'; repositoryId = 'r' } $false
Test-Case 'ADO PR vote' 'azure-devops-repo_pull_request_write' @{ action = 'vote'; vote = 'Approved' } $false
Test-Case 'ADO merge commit invalid' 'azure-devops-repo_pull_request_write' @{ action = 'update'; mergeCommitMessage = 'squashed' } $true
Test-Case 'ADO branch invalid' 'azure-devops-repo_create_branch' @{ repositoryId = 'r'; branchName = 'my-branch' } $true
Test-Case 'ADO branch valid' 'azure-devops-repo_create_branch' @{ repositoryId = 'r'; branchName = 'feature/my-branch' } $false
Test-Case 'GitHub MCP PR create invalid' 'github-mcp-server-create_pull_request' @{ owner = 'o'; repo = 'r'; title = 'Update stuff' } $true
Test-Case 'GitHub MCP PR update valid' 'github-mcp-server-update_pull_request' @{ title = 'docs: Explain setup' } $false
Test-Case 'GitHub MCP merge invalid' 'github-mcp-server-merge_pull_request' @{ commit_title = 'Merge PR'; merge_method = 'squash' } $true
Test-Case 'GitHub MCP branch invalid' 'github-mcp-server-create_branch' @{ branch = 'Fix_Thing' } $true
Test-Case 'App create_pull_request invalid' 'create_pull_request' @{ title = 'Lägg till kort' } $true
Test-Case 'App update_pull_request valid' 'update_pull_request' @{ title = 'test: Cover edge case' } $false
Test-Case 'VS Code format deny' 'Bash' (Sh 'git commit -m "oops"') $true -VsCodeFormat
Test-Case 'unrelated tool' 'view' @{ path = 'x' } $false

# Robustness: garbage input must not deny
$script:count++
$out = (Invoke-Hook $enforce 'not json') -join ''
if ($out.Trim()) { $failures++; Write-Host "FAIL: garbage input produced output: $out" -ForegroundColor Red } else { Write-Host 'ok:   garbage input' }

# Skill packaging
$script:count++
$pluginRoot = (Get-Item (Join-Path $scripts '..' '..' '..')).FullName
$git = Get-Content -LiteralPath (Join-Path $pluginRoot 'skills' 'git-conventions' 'SKILL.md') -Raw -Encoding utf8
if ($git -notmatch '\A---\r?\nname: git-conventions\r?\ndescription: [^\r\n]+\r?\n---\r?\n' -or
    $git -match '(?m)^disable-model-invocation:\s*true\s*$') {
    $failures++; Write-Host 'FAIL: git skill must be discoverable' -ForegroundColor Red
}
else { Write-Host 'ok:   git skill metadata' }

$script:count++
$readme = Get-Content -LiteralPath (Join-Path $pluginRoot 'skills' 'readme-conventions' 'SKILL.md') -Raw -Encoding utf8
if ($readme -notmatch '\A---\r?\nname: readme-conventions\r?\ndescription: [^\r\n]*creating or editing README\.md[^\r\n]*\r?\n---\r?\n' -or
    $readme -match '(?m)^disable-model-invocation:\s*true\s*$' -or
    $readme -notmatch 'only when creating or editing a file named README\.md') {
    $failures++; Write-Host 'FAIL: README skill must be discoverable and scoped to README.md files' -ForegroundColor Red
}
else { Write-Host 'ok:   README skill metadata and scope' }

foreach ($ruleName in 'git', 'readme') {
    $script:count++
    if ((Test-Path -LiteralPath (Join-Path $scripts "inject-$ruleName-conventions.ps1")) -or
        (Test-Path -LiteralPath (Join-Path $scripts "$ruleName-conventions.md"))) {
        $failures++; Write-Host "FAIL: $ruleName conventions must live only in the skill" -ForegroundColor Red
    }
    else { Write-Host "ok:   no legacy $ruleName hook files" }
}

# Registered hooks: conventions and PR skill checks before tools, PR skill load tracking after them.
$hooks = (Get-Content -LiteralPath (Join-Path $scripts '..' 'hooks.json') -Raw | ConvertFrom-Json).hooks
$script:count++
$registered = @($hooks.PSObject.Properties.Name | Sort-Object) -join ','
$preScripts = @($hooks.preToolUse | ForEach-Object { [regex]::Match($_.powershell, "'([\w-]+\.ps1)'").Groups[1].Value }) -join ','
$postScripts = @($hooks.postToolUse | ForEach-Object { [regex]::Match($_.powershell, "'([\w-]+\.ps1)'").Groups[1].Value }) -join ','
if ($registered -ne 'postToolUse,preToolUse' -or
    $preScripts -ne 'enforce-git-conventions.ps1,require-pr-skill.ps1' -or
    $postScripts -ne 'require-pr-skill.ps1') {
    $failures++; Write-Host "FAIL: unexpected hook registration: $registered / pre=$preScripts / post=$postScripts" -ForegroundColor Red
}
else { Write-Host 'ok:   hook registration' }

# PR skill requirement
$requirePr = Join-Path $scripts 'require-pr-skill.ps1'
$markerDir = Join-Path ([System.IO.Path]::GetTempPath()) 'copilot-pr-skill'

# The PR hook must work when packaged with the shared parser but without the conventions hook.
$script:count++
$sharedParser = Join-Path $scripts 'shell-parsing.ps1'
$isolatedHooks = Join-Path ([System.IO.Path]::GetTempPath()) "isolated-pr-hook-$([guid]::NewGuid())"
try {
    New-Item -ItemType Directory -Path $isolatedHooks | Out-Null
    Copy-Item -LiteralPath $requirePr -Destination $isolatedHooks
    if (Test-Path -LiteralPath $sharedParser) {
        Copy-Item -LiteralPath $sharedParser -Destination $isolatedHooks
        $payload = @{
            sessionId = [guid]::NewGuid().ToString()
            toolName = 'powershell'
            toolArgs = (@{ command = 'gh pr create --title x' } | ConvertTo-Json -Compress)
        } | ConvertTo-Json -Compress
        $output = (Invoke-Hook (Join-Path $isolatedHooks 'require-pr-skill.ps1') $payload) -join "`n"
        $passed = $LASTEXITCODE -eq 0 -and $output.Trim() -and
            ($output | ConvertFrom-Json).permissionDecision -eq 'deny'
    }
    else { $passed = $false }
    if ($passed) { Write-Host 'ok:   PR hook works without conventions hook script' }
    else { $failures++; Write-Host 'FAIL: PR hook must work without conventions hook script' -ForegroundColor Red }
}
finally {
    Remove-Item -LiteralPath $isolatedHooks -Recurse -Force
}

function Test-PrSkillCase {
    param([string]$Name, [string]$Session, [string]$ToolName, $ToolArgs, [bool]$ExpectDeny, [string]$Cwd = $pluginRoot)
    $script:count++
    $payload = @{ sessionId = $Session; timestamp = 0; cwd = $Cwd; toolName = $ToolName; toolArgs = ($ToolArgs | ConvertTo-Json -Compress -Depth 5) }
    $out = (Invoke-Hook $requirePr ($payload | ConvertTo-Json -Compress -Depth 5)) -join "`n"
    $denied = $false
    $reason = ''
    if ($out.Trim()) {
        $decision = $out | ConvertFrom-Json
        $denied = $decision.permissionDecision -eq 'deny'
        $reason = $decision.permissionDecisionReason
    }
    if ($denied -ne $ExpectDeny -or ($denied -and
        ($reason -notmatch 'pr-description' -or $reason -notmatch 'skills/pr-description/SKILL\.md'))) {
        $script:failures++
        Write-Host "FAIL: $Name (expected $(if ($ExpectDeny) { 'deny' } else { 'allow' })) output: $out" -ForegroundColor Red
    }
    else { Write-Host "ok:   $Name" }
}

function Remove-TestPrSkillMarker {
    param([string]$Session)
    $hasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $hasher.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Session))
        $name = [System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
        Remove-Item -LiteralPath (Join-Path $markerDir "$name.loaded") -Force -ErrorAction SilentlyContinue
    }
    finally {
        $hasher.Dispose()
    }
}

$s1 = "pr-skill-tests-$PID-1"
$s2 = "pr-skill-tests-$PID-2"
$s3 = "pr-skill-tests-$PID-3"
$s4 = "pr-skill-tests-$PID-4"
$s5 = "pr-skill-tests-$PID-5"
$s6 = "pr-skill-tests-$PID-6"
$s7 = "pr-skill-tests-$PID-7"
$s8 = "pr-skill-tests-$PID-8"
$collision1 = "pr-skill-tests-$PID/collision"
$collision2 = "pr-skill-tests-$PID`_collision"
try {
    Test-PrSkillCase 'gh pr create without skill' $s1 'bash' (Sh 'gh pr create --title "feat: Add card" --body x') $true
    Test-PrSkillCase 'gh pr edit without skill' $s1 'powershell' (Sh 'git push; gh pr edit 12 --body x') $true
    Test-PrSkillCase 'az pr update without skill' $s1 'powershell' (Sh 'az repos pr update --id 1 --description x') $true
    Test-PrSkillCase 'gh leading repo option' $s1 'bash' (Sh 'gh --repo owner/repo pr create --title x') $true
    Test-PrSkillCase 'gh equals repo option' $s1 'bash' (Sh 'gh --repo=owner/repo pr edit 12 --body x') $true
    Test-PrSkillCase 'gh attached repo option between subcommands' $s1 'powershell' (Sh 'gh pr -Rowner/repo edit 12 --body x') $true
    Test-PrSkillCase 'gh leading hostname option' $s1 'bash' (Sh 'gh --hostname github.example.com pr create --title x') $true
    Test-PrSkillCase 'gh equals hostname option' $s1 'powershell' (Sh 'gh --hostname=github.example.com pr edit 12 --body x') $true
    Test-PrSkillCase 'az leading options' $s1 'powershell' (Sh 'az --subscription subscription --output=json repos pr update --id 1') $true
    Test-PrSkillCase 'gh option value is not a subcommand' $s1 'bash' (Sh 'gh --repo pr issue create --title x') $false
    Test-PrSkillCase 'gh pr view with leading option' $s1 'bash' (Sh 'gh -R owner/repo pr view 12') $false
    Test-PrSkillCase 'gh hostname value is not a subcommand' $s1 'bash' (Sh 'gh --hostname pr issue create --title x') $false
    Test-PrSkillCase 'gh help with leading option' $s1 'bash' (Sh 'gh --help pr create') $false
    Test-PrSkillCase 'app create_pull_request without skill' $s1 'create_pull_request' @{ title = 'feat: Add card' } $true
    Test-PrSkillCase 'GitHub MCP update without skill' $s1 'github-mcp-server-update_pull_request' @{ body = 'x' } $true
    Test-PrSkillCase 'ADO create without skill' $s1 'azure-devops-repo_pull_request_write' @{ action = 'create'; title = 'feat: X' } $true
    Test-PrSkillCase 'ADO vote without skill' $s1 'azure-devops-repo_pull_request_write' @{ action = 'vote'; vote = 'Approved' } $false
    Test-PrSkillCase 'gh pr view without skill' $s1 'bash' (Sh 'gh pr view 12') $false
    Test-PrSkillCase 'merge without skill' $s1 'github-mcp-server-merge_pull_request' @{ merge_method = 'squash' } $false
    Test-PrSkillCase 'other skill does not count' $s1 'skill' @{ skill = 'git-conventions' } $false
    Test-PrSkillCase 'still denied after other skill' $s1 'create_pull_request' @{ title = 'feat: Add card' } $true
    Test-PrSkillCase 'old skill name does not count' $s2 'skill' @{ skill = 'oskar-tools:pr' } $false
    Test-PrSkillCase 'still denied after old skill name' $s2 'create_pull_request' @{ title = 'feat: Add card' } $true

    Test-PrSkillCase 'load pr-description skill' $s1 'skill' @{ skill = 'oskar-tools:pr-description' } $false
    Test-PrSkillCase 'gh pr create after skill' $s1 'bash' (Sh 'gh pr create --title "feat: Add card" --body x') $false
    Test-PrSkillCase 'gh hostname create after skill' $s1 'bash' (Sh 'gh --hostname github.example.com pr create --title x') $false
    Test-PrSkillCase 'app update after skill' $s1 'update_pull_request' @{ body = 'x' } $false
    Test-PrSkillCase 'other session still denied' $s2 'create_pull_request' @{ title = 'feat: Add card' } $true
    Test-PrSkillCase 'load pr-description skill for session with slash' $collision1 'skill' @{ skill = 'oskar-tools:pr-description' } $false
    Test-PrSkillCase 'loaded session with slash can create' $collision1 'create_pull_request' @{ title = 'feat: Add card' } $false
    Test-PrSkillCase 'session with underscore remains denied' $collision2 'create_pull_request' @{ title = 'feat: Add card' } $true

    Test-PrSkillCase 'load unqualified pr-description skill' $s8 'skill' @{ skill = 'pr-description' } $false
    Test-PrSkillCase 'create after unqualified skill' $s8 'create_pull_request' @{ title = 'feat: Add card' } $false
    Test-PrSkillCase 'read pr-description SKILL.md' $s3 'view' @{ path = (Join-Path $pluginRoot 'skills' 'pr-description' 'SKILL.md') } $false
    Test-PrSkillCase 'create after reading SKILL.md' $s3 'create_pull_request' @{ title = 'feat: Add card' } $false
    Test-PrSkillCase 'read relative pr-description SKILL.md' $s4 'read' @{ path = (Join-Path 'skills' 'pr-description' 'SKILL.md') } $false
    Test-PrSkillCase 'create after reading relative SKILL.md' $s4 'create_pull_request' @{ title = 'feat: Add card' } $false
    Test-PrSkillCase 'read unrelated skill path' $s5 'view' @{ path = (Join-Path $PSScriptRoot 'other' 'skills' 'pr-description' 'SKILL.md') } $false
    Test-PrSkillCase 'unrelated skill path does not unlock' $s5 'create_pull_request' @{ title = 'feat: Add card' } $true
    Test-PrSkillCase 'load remote skill URI' $s6 'skill' @{ server = 'other'; uri = 'https://example.invalid/skills/pr/SKILL.md' } $false
    Test-PrSkillCase 'remote skill URI does not unlock' $s6 'create_pull_request' @{ title = 'feat: Add card' } $true
    if ($IsWindows) {
        Test-PrSkillCase 'read extended Windows skill path' $s7 'view' @{ path = ('\\?\' + (Join-Path $pluginRoot 'skills' 'pr-description' 'SKILL.md')) } $false
        Test-PrSkillCase 'create after reading extended Windows path' $s7 'create_pull_request' @{ title = 'feat: Add card' } $false
    }
    Test-PrSkillCase 'no session id never blocks' '' 'create_pull_request' @{ title = 'feat: Add card' } $false
}
finally {
    foreach ($s in $s1, $s2, $s3, $s4, $s5, $s6, $s7, $s8, $collision1, $collision2) { Remove-TestPrSkillMarker $s }
}

$script:count++
$prSkill = Get-Content -LiteralPath (Join-Path $pluginRoot 'skills' 'pr-description' 'SKILL.md') -Raw -Encoding utf8
if ($prSkill -notmatch '\A---\r?\nname: pr-description\r?\ndescription: [^\r\n]+\r?\n' -or
    -not (Test-Path -LiteralPath (Join-Path $pluginRoot 'skills' 'pr-description' 'CREDITS.md'))) {
    $failures++; Write-Host 'FAIL: pr skill must be discoverable and credited' -ForegroundColor Red
}
else { Write-Host 'ok:   pr skill metadata and credits' }

$hookHome = Join-Path ([System.IO.Path]::GetTempPath()) "conventions-validation-tests-$PID"
$originalHome = $env:COPILOT_HOME
New-Item -ItemType Directory -Path $hookHome -ErrorAction Stop | Out-Null
try {
    $linkType = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
    New-Item -ItemType $linkType -Path (Join-Path $hookHome 'hooks') -Target (Get-Item (Join-Path $scripts '..')).FullName -ErrorAction Stop | Out-Null
    New-Item -ItemType $linkType -Path (Join-Path $hookHome 'skills') -Target (Join-Path $pluginRoot 'skills') -ErrorAction Stop | Out-Null
    $env:COPILOT_HOME = $hookHome
    foreach ($route in 'plugin', 'global') {
        $command = $hooks.preToolUse[0].powershell
        if ($route -eq 'plugin') {
            $command = $command.Replace('${PLUGIN_ROOT}', $pluginRoot.Replace("'", "''"))
        }
        foreach ($subject in 'build: Update tools', 'invalid message') {
            $script:count++
            $payload = @{
                toolName = 'powershell'
                toolArgs = (Sh "git commit -m '$subject'" | ConvertTo-Json -Compress)
            } | ConvertTo-Json -Compress
            $output = ($payload | & pwsh -NoProfile -NonInteractive -Command $command) -join "`n"
            $exitCode = $LASTEXITCODE
            $denied = $false
            if ($output.Trim()) {
                $denied = ($output | ConvertFrom-Json).permissionDecision -eq 'deny'
            }
            if ($exitCode -ne 0 -or $denied -ne ($subject -eq 'invalid message')) {
                $failures++; Write-Host "FAIL: $route validation for '$subject': $output" -ForegroundColor Red
            }
            else { Write-Host "ok:   $route validation for '$subject'" }
        }
    }
    $globalSession = "pr-skill-global-tests-$PID"
    $loadCommand = $hooks.postToolUse[0].powershell
    $checkCommand = $hooks.preToolUse[1].powershell
    $payload = @{
        sessionId = $globalSession; cwd = $pluginRoot; toolName = 'view'
        toolArgs = (@{ path = (Join-Path $hookHome 'skills' 'pr-description' 'SKILL.md') } | ConvertTo-Json -Compress)
    } | ConvertTo-Json -Compress
    $output = ($payload | & pwsh -NoProfile -NonInteractive -Command $loadCommand) -join "`n"
    $loadExit = $LASTEXITCODE
    $payload = @{
        sessionId = $globalSession; cwd = $pluginRoot; toolName = 'create_pull_request'
        toolArgs = (@{ title = 'feat: Add card' } | ConvertTo-Json -Compress)
    } | ConvertTo-Json -Compress
    $output = ($payload | & pwsh -NoProfile -NonInteractive -Command $checkCommand) -join "`n"
    $script:count++
    if ($loadExit -ne 0 -or $LASTEXITCODE -ne 0 -or $output.Trim()) {
        $failures++; Write-Host "FAIL: mapped global PR skill must unlock the hook: $output" -ForegroundColor Red
    }
    else { Write-Host 'ok:   mapped global PR skill unlocks the hook' }
}
finally {
    $env:COPILOT_HOME = $originalHome
    Remove-TestPrSkillMarker "pr-skill-global-tests-$PID"
    foreach ($mapping in 'hooks', 'skills') {
        if (Test-Path -LiteralPath (Join-Path $hookHome $mapping)) {
            (Get-Item -LiteralPath (Join-Path $hookHome $mapping)).Delete()
        }
    }
    Remove-Item -LiteralPath $hookHome -Force
}

Write-Host "`n$($count - $failures)/$count passed"
exit [int]($failures -gt 0)
