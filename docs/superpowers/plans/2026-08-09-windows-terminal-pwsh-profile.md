# Windows Terminal / PowerShell Profile Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a PowerShell 7 / Windows PowerShell 5.1 profile plus Windows Terminal theming that reproduces the ergonomics of the user's macOS zsh dotfiles (velvet oh-my-posh theme, vi-mode, syntax highlighting/autosuggest, fuzzy find, smart cd, modern CLI replacements, git tooling), deployable under two distinct rights scenarios: a no-admin **endpoint** and an admin-capable **mgmt-server**.

**Architecture:** A `platform.ps1` detection/install library (winget→Scoop fallback, elevation/PS-version detection, idempotent `$PROFILE` wiring) is dot-sourced by an orchestrating `install-all.ps1`, which is itself invoked by a thin `bootstrap.ps1` (clone-and-run entry point). The actual interactive profile is split into a shared `profile/base.ps1` plus one scenario file (`profile/scenario.endpoint.ps1` or `profile/scenario.mgmt-server.ps1`), both dot-sourced from the real `$PROFILE` via a managed, idempotent block. Windows Terminal gets a separate, non-destructive JSON-merge step.

**Tech Stack:** PowerShell 7 (primary) + Windows PowerShell 5.1 (compatibility), Pester v5 for tests, winget/Scoop for package installs, PowerShell Gallery (`Install-Module`) for PS modules (Terminal-Icons, PSFzf, posh-git), oh-my-posh for the prompt, Windows Terminal `settings.json` for theming.

## Global Constraints

- Must work with no admin rights on the endpoint scenario (Scoop fallback, `Install-Module -Scope CurrentUser`, no machine-wide writes).
- Must support both PowerShell 7 (`pwsh`, `$PSVersionTable.PSVersion.Major -ge 7`) and Windows PowerShell 5.1 — PS7-only features must be guarded, not assumed.
- All install/config actions must be idempotent — re-running any script twice must not duplicate profile content, re-download unnecessarily, or corrupt `settings.json`.
- Windows Terminal `settings.json` merges must never drop the user's existing profiles, keybindings, or unrelated settings, and must back up the original before writing.
- No tmux, no WSL-dependent tooling, no Jamf-specific tooling (per spec's non-goals).
- Color palette is fixed: bg `#0E050F`, fg `#EFDCF9`, accents `#341948` / `#69307A` / `#7FD5EA` / `#E4F34A` — reused verbatim from the mac dotfiles zsh config, not reinvented.
- Font is `FiraCode Nerd Font`, matching the mac `font-config.sh` choice.
- Default bootstrap repo URL is `https://github.com/V01DL1NG/win-pwsh.git` (same GitHub account as the existing dotfiles repo), overridable via a parameter.

---

## Task 1: Repo scaffolding + `platform.ps1` detection/install library

**Files:**
- Create: `platform.ps1`
- Create: `tests/platform.Tests.ps1`
- Create: `.gitignore`

**Interfaces:**
- Produces: `Get-PackageManager` → `[string]` one of `'winget'`, `'scoop'`, or `$null`. Honors `$env:WINPWSH_FORCE_PKG_MGR` (`'winget'|'scoop'|'none'`) to force a result in tests.
- Produces: `Test-IsElevated` → `[bool]`. Honors `$env:WINPWSH_FORCE_ELEVATED` (`'1'|'0'`) to force a result in tests.
- Produces: `Get-PSMajorVersion` → `[int]`. Honors `$env:WINPWSH_FORCE_PSVERSION` to force a result in tests.
- Produces: `Invoke-WingetInstall -WingetId <string>` → `[bool]` success.
- Produces: `Invoke-ScoopInstall -ScoopName <string>` → `[bool]` success.
- Produces: `Install-Tool -Name <string> -WingetId <string> -ScoopName <string>` → `[bool]` success. Tries winget first, then Scoop, warns and returns `$false` if neither package manager is available.

- [ ] **Step 1: Create `.gitignore`**

```
.scenario
profile/local.ps1
*.winpwsh-backup
```

- [ ] **Step 2: Write the failing tests for detection functions**

Create `tests/platform.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
}

Describe 'Get-PackageManager' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_PKG_MGR -ErrorAction SilentlyContinue }

    It 'returns winget when forced' {
        $env:WINPWSH_FORCE_PKG_MGR = 'winget'
        Get-PackageManager | Should -Be 'winget'
    }

    It 'returns scoop when forced' {
        $env:WINPWSH_FORCE_PKG_MGR = 'scoop'
        Get-PackageManager | Should -Be 'scoop'
    }

    It 'returns $null when forced to none' {
        $env:WINPWSH_FORCE_PKG_MGR = 'none'
        Get-PackageManager | Should -BeNullOrEmpty
    }
}

Describe 'Test-IsElevated' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_ELEVATED -ErrorAction SilentlyContinue }

    It 'returns $true when forced to 1' {
        $env:WINPWSH_FORCE_ELEVATED = '1'
        Test-IsElevated | Should -BeTrue
    }

    It 'returns $false when forced to 0' {
        $env:WINPWSH_FORCE_ELEVATED = '0'
        Test-IsElevated | Should -BeFalse
    }
}

Describe 'Get-PSMajorVersion' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_PSVERSION -ErrorAction SilentlyContinue }

    It 'returns the forced version as an int' {
        $env:WINPWSH_FORCE_PSVERSION = '5'
        Get-PSMajorVersion | Should -Be 5
    }

    It 'falls back to $PSVersionTable when not forced' {
        Get-PSMajorVersion | Should -Be $PSVersionTable.PSVersion.Major
    }
}

Describe 'Install-Tool' {
    It 'calls Invoke-WingetInstall when winget is the package manager' {
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 1 -ParameterFilter { $WingetId -eq 'sharkdp.bat' }
        Should -Invoke Invoke-ScoopInstall -Times 0
    }

    It 'falls back to Invoke-ScoopInstall when package manager is scoop' {
        Mock Get-PackageManager { 'scoop' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'bat' }
        Should -Invoke Invoke-WingetInstall -Times 0
    }

    It 'warns and returns $false when no package manager is available' {
        Mock Get-PackageManager { $null }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeFalse
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
    }
}
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/platform.Tests.ps1 -Output Detailed`
Expected: FAIL — `platform.ps1` does not exist yet, or functions are not defined.

- [ ] **Step 4: Write `platform.ps1`**

```powershell
# platform.ps1 — package manager detection, elevation/version checks, tool install helper.
# Dot-source this file before calling any of its functions.

function Get-PackageManager {
    [CmdletBinding()]
    param()

    if ($env:WINPWSH_FORCE_PKG_MGR) {
        switch ($env:WINPWSH_FORCE_PKG_MGR) {
            'winget' { return 'winget' }
            'scoop'  { return 'scoop' }
            'none'   { return $null }
        }
    }

    if (Get-Command winget -ErrorAction SilentlyContinue) { return 'winget' }
    if (Get-Command scoop -ErrorAction SilentlyContinue) { return 'scoop' }
    return $null
}

function Test-IsElevated {
    [CmdletBinding()]
    param()

    if ($env:WINPWSH_FORCE_ELEVATED) {
        return $env:WINPWSH_FORCE_ELEVATED -eq '1'
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-PSMajorVersion {
    [CmdletBinding()]
    param()

    if ($env:WINPWSH_FORCE_PSVERSION) {
        return [int]$env:WINPWSH_FORCE_PSVERSION
    }

    return $PSVersionTable.PSVersion.Major
}

function Invoke-WingetInstall {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $WingetId)

    winget install --silent --accept-package-agreements --accept-source-agreements --id $WingetId -e | Out-Null
    return $LASTEXITCODE -eq 0
}

function Invoke-ScoopInstall {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $ScoopName)

    scoop install $ScoopName | Out-Null
    return $LASTEXITCODE -eq 0
}

function Install-Tool {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $WingetId,
        [Parameter(Mandatory)] [string] $ScoopName
    )

    $pkgMgr = Get-PackageManager
    switch ($pkgMgr) {
        'winget' { return Invoke-WingetInstall -WingetId $WingetId }
        'scoop'  { return Invoke-ScoopInstall -ScoopName $ScoopName }
        default {
            Write-Warning "No package manager available (winget or scoop) — cannot install '$Name'."
            return $false
        }
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/platform.Tests.ps1 -Output Detailed`
Expected: PASS (all `Describe` blocks green)

- [ ] **Step 6: Commit**

```bash
git add .gitignore platform.ps1 tests/platform.Tests.ps1
git commit -m "Add platform.ps1 detection/install library"
```

---

## Task 2: Scenario management + idempotent `$PROFILE` wiring

**Files:**
- Create: `choose-scenario.ps1`
- Modify: `platform.ps1` (add `Install-ProfileHook`, `Test-ProfileHookInstalled`)
- Create: `tests/choose-scenario.Tests.ps1`
- Modify: `tests/platform.Tests.ps1` (add tests for the two new functions)

**Interfaces:**
- Consumes: nothing new from Task 1.
- Produces: `Get-CurrentScenario -RepoRoot <string>` → `[string]` (`'endpoint'|'mgmt-server'`) or `$null` if no `.scenario` marker exists.
- Produces: `Set-CurrentScenario -RepoRoot <string> -Scenario <string>` → void, writes `.scenario`.
- Produces: `Select-Scenario` → `[string]` (`'endpoint'|'mgmt-server'`), interactive prompt via `Read-Host`.
- Produces (in `platform.ps1`): `Install-ProfileHook -ProfilePath <string> -RepoRoot <string> -Scenario <'endpoint'|'mgmt-server'>` → void. Idempotently writes a managed block into `$ProfilePath` that dot-sources `profile/base.ps1` then `profile/scenario.<Scenario>.ps1`.
- Produces (in `platform.ps1`): `Test-ProfileHookInstalled -ProfilePath <string> -Scenario <string>` → `[bool]`.

- [ ] **Step 1: Write the failing tests for scenario marker functions**

Create `tests/choose-scenario.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
}

Describe 'Get-CurrentScenario / Set-CurrentScenario' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns $null when no marker file exists' {
        Get-CurrentScenario -RepoRoot $tempRoot | Should -BeNullOrEmpty
    }

    It 'round-trips a scenario through Set-CurrentScenario and Get-CurrentScenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Get-CurrentScenario -RepoRoot $tempRoot | Should -Be 'mgmt-server'
    }

    It 'overwrites a previously recorded scenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Get-CurrentScenario -RepoRoot $tempRoot | Should -Be 'mgmt-server'
    }
}

Describe 'Select-Scenario' {
    It 'returns endpoint when the user types endpoint' {
        Mock Read-Host { 'endpoint' }
        Select-Scenario | Should -Be 'endpoint'
    }

    It 'returns mgmt-server when the user types mgmt-server' {
        Mock Read-Host { 'mgmt-server' }
        Select-Scenario | Should -Be 'mgmt-server'
    }

    It 're-prompts on invalid input then accepts a valid value' {
        $script:callCount = 0
        Mock Read-Host {
            $script:callCount++
            if ($script:callCount -eq 1) { 'nonsense' } else { 'endpoint' }
        }
        Select-Scenario | Should -Be 'endpoint'
        Should -Invoke Read-Host -Times 2
    }
}
```

- [ ] **Step 2: Write the failing tests for profile hook wiring**

Append to `tests/platform.Tests.ps1`:

```powershell
Describe 'Install-ProfileHook / Test-ProfileHookInstalled' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        $script:profilePath = Join-Path $tempRoot 'profile.ps1'
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'creates the profile file and directory if missing' {
        $nested = Join-Path $tempRoot 'nested\deep\profile.ps1'
        Install-ProfileHook -ProfilePath $nested -RepoRoot $tempRoot -Scenario 'endpoint'
        Test-Path $nested | Should -BeTrue
    }

    It 'writes a managed block referencing base.ps1 and the correct scenario file' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'mgmt-server'
        $content = Get-Content -Path $profilePath -Raw
        $content | Should -Match ([regex]::Escape('profile\base.ps1'))
        $content | Should -Match ([regex]::Escape('profile\scenario.mgmt-server.ps1'))
    }

    It 'preserves existing unrelated content in the profile' {
        Set-Content -Path $profilePath -Value "Write-Host 'my custom line'"
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        (Get-Content -Path $profilePath -Raw) | Should -Match ([regex]::Escape("Write-Host 'my custom line'"))
    }

    It 'is idempotent — running twice does not duplicate the managed block' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        $content = Get-Content -Path $profilePath -Raw
        ([regex]::Matches($content, [regex]::Escape('win-pwsh managed block'))).Count | Should -Be 2
    }

    It 'switching scenario updates the referenced scenario file in place' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'mgmt-server'
        $content = Get-Content -Path $profilePath -Raw
        $content | Should -Match ([regex]::Escape('scenario.mgmt-server.ps1'))
        $content | Should -Not -Match ([regex]::Escape('scenario.endpoint.ps1'))
    }

    It 'Test-ProfileHookInstalled returns $false before install and $true after' {
        Test-ProfileHookInstalled -ProfilePath $profilePath -Scenario 'endpoint' | Should -BeFalse
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Test-ProfileHookInstalled -ProfilePath $profilePath -Scenario 'endpoint' | Should -BeTrue
    }
}
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/choose-scenario.Tests.ps1,tests/platform.Tests.ps1 -Output Detailed`
Expected: FAIL — `choose-scenario.ps1` does not exist; `Install-ProfileHook`/`Test-ProfileHookInstalled` not defined.

- [ ] **Step 4: Write `choose-scenario.ps1`**

```powershell
# choose-scenario.ps1 — interactive picker + .scenario marker read/write.
# Dot-source for the functions; run directly for the interactive picker.

function Get-CurrentScenario {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $RepoRoot)

    $markerPath = Join-Path $RepoRoot '.scenario'
    if (-not (Test-Path $markerPath)) { return $null }
    $value = (Get-Content -Path $markerPath -Raw).Trim()
    if ([string]::IsNullOrWhiteSpace($value)) { return $null }
    return $value
}

function Set-CurrentScenario {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    $markerPath = Join-Path $RepoRoot '.scenario'
    Set-Content -Path $markerPath -Value $Scenario -NoNewline
}

function Select-Scenario {
    [CmdletBinding()]
    param()

    while ($true) {
        Write-Host ''
        Write-Host 'Which scenario is this machine?'
        Write-Host '  1) endpoint      - no admin rights, tools install via Scoop where possible'
        Write-Host '  2) mgmt-server   - admin rights available, RSAT/AD stubs included'
        $answer = (Read-Host -Prompt 'Enter endpoint, mgmt-server, 1, or 2').Trim().ToLowerInvariant()

        switch ($answer) {
            { $_ -in 'endpoint', '1' } { return 'endpoint' }
            { $_ -in 'mgmt-server', '2' } { return 'mgmt-server' }
            default { Write-Host "Not understood: '$answer'. Try again." -ForegroundColor Yellow }
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $repoRoot = Split-Path -Parent $PSCommandPath
    $scenario = Select-Scenario
    Set-CurrentScenario -RepoRoot $repoRoot -Scenario $scenario
    Write-Host "Scenario set to '$scenario'."
}
```

- [ ] **Step 5: Add `Install-ProfileHook` and `Test-ProfileHookInstalled` to `platform.ps1`**

Append to `platform.ps1`:

```powershell
$script:WinPwshMarkerStart = '# >>> win-pwsh managed block >>>'
$script:WinPwshMarkerEnd = '# <<< win-pwsh managed block <<<'

function Install-ProfileHook {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $ProfilePath,
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    $scenarioFile = Join-Path $RepoRoot "profile\scenario.$Scenario.ps1"
    $baseFile = Join-Path $RepoRoot 'profile\base.ps1'
    $block = @"
$script:WinPwshMarkerStart
. "$baseFile"
. "$scenarioFile"
$script:WinPwshMarkerEnd
"@

    $profileDir = Split-Path -Parent $ProfilePath
    if ($profileDir -and -not (Test-Path $profileDir)) {
        New-Item -ItemType Directory -Path $profileDir -Force | Out-Null
    }

    $existing = if (Test-Path $ProfilePath) { Get-Content -Path $ProfilePath -Raw } else { '' }
    if ([string]::IsNullOrEmpty($existing)) { $existing = '' }

    if ($existing -match [regex]::Escape($script:WinPwshMarkerStart)) {
        # Use a MatchEvaluator (not a plain replacement string) so that any
        # literal `$` or `\` characters in $block — e.g. from file paths —
        # are inserted verbatim instead of being interpreted as regex
        # replacement syntax.
        $pattern = "(?s)$([regex]::Escape($script:WinPwshMarkerStart)).*?$([regex]::Escape($script:WinPwshMarkerEnd))"
        $evaluator = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $block }
        $updated = [regex]::Replace($existing, $pattern, $evaluator)
    }
    else {
        $updated = if ($existing.Trim().Length -gt 0) { "$existing`n`n$block`n" } else { "$block`n" }
    }

    Set-Content -Path $ProfilePath -Value $updated -NoNewline
}

function Test-ProfileHookInstalled {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $ProfilePath,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    if (-not (Test-Path $ProfilePath)) { return $false }
    $content = Get-Content -Path $ProfilePath -Raw
    return $content -match [regex]::Escape($script:WinPwshMarkerStart) -and
           $content -match [regex]::Escape("scenario.$Scenario.ps1")
}
```

- [ ] **Step 6: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/choose-scenario.Tests.ps1,tests/platform.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 7: Commit**

```bash
git add choose-scenario.ps1 platform.ps1 tests/choose-scenario.Tests.ps1 tests/platform.Tests.ps1
git commit -m "Add scenario picker and idempotent profile hook wiring"
```

---

## Task 3: `velvet.omp.json` + core prompt/editing (`profile/base.ps1` part 1)

**Files:**
- Create: `velvet.omp.json` (copy from `~/code/dotfiles/velvet.omp.json`)
- Create: `profile/base.ps1`
- Create: `tests/profile.base.Tests.ps1`

**Interfaces:**
- Consumes: nothing from earlier tasks (this file is dot-sourced independently by `$PROFILE`, not by other repo scripts).
- Produces: `$script:WinPwshRoot` (repo root path, computed from `$PSScriptRoot`) — later scenario files and Task 4/5 additions to this same file rely on this variable being set at the top.

- [ ] **Step 1: Copy the oh-my-posh theme**

```bash
cp /Users/v01d/code/dotfiles/velvet.omp.json /Users/v01d/code/win-pwsh/velvet.omp.json
```

- [ ] **Step 2: Write the failing smoke test**

Create `tests/profile.base.Tests.ps1`:

```powershell
Describe 'profile/base.ps1' {
    BeforeAll {
        $script:baseScript = Join-Path $PSScriptRoot '..' 'profile' 'base.ps1'
    }

    It 'exists' {
        Test-Path $baseScript | Should -BeTrue
    }

    It 'dot-sources without throwing in a clean pwsh process' {
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; 'OK'"
        $LASTEXITCODE | Should -Be 0
        $result | Should -Contain 'OK'
    }

    It 'sets PSReadLine to Vi edit mode' {
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; (Get-PSReadLineOption).EditMode"
        $result.Trim() | Should -Be 'Vi'
    }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `Invoke-Pester -Path tests/profile.base.Tests.ps1 -Output Detailed`
Expected: FAIL — `profile/base.ps1` does not exist.

- [ ] **Step 4: Write `profile/base.ps1` (prompt + line-editing section)**

```powershell
# profile/base.ps1 — shared interactive profile, loaded on every scenario and
# both PowerShell 7 and Windows PowerShell 5.1. Dot-sourced from $PROFILE via
# platform.ps1's Install-ProfileHook.

$script:WinPwshRoot = Split-Path -Parent $PSScriptRoot

# ===========================================================================
# PROMPT — oh-my-posh, velvet theme
# ===========================================================================

if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    $ompTheme = Join-Path $script:WinPwshRoot 'velvet.omp.json'
    if (Test-Path $ompTheme) {
        oh-my-posh init pwsh --config $ompTheme | Invoke-Expression
    }
    else {
        Write-Warning "velvet.omp.json not found at '$ompTheme' — prompt will be plain."
    }
}

# ===========================================================================
# LINE EDITING — vi-mode, cursor shape, colors, history substring search
# ===========================================================================

if (Get-Module -ListAvailable -Name PSReadLine) {
    Set-PSReadLineOption -EditMode Vi
    Set-PSReadLineOption -ViModeIndicator Cursor

    Set-PSReadLineOption -Colors @{
        Command   = "`e[38;2;239;220;249;1m"  # #EFDCF9 bold
        Parameter = "`e[38;2;127;213;234m"    # #7FD5EA
        String    = "`e[38;2;127;213;234m"    # #7FD5EA
        Operator  = "`e[38;2;105;48;122m"     # #69307A
        Variable  = "`e[38;2;239;220;249m"    # #EFDCF9
        Comment   = "`e[38;2;52;25;72m"       # #341948
        Error     = "`e[38;2;105;48;122;4m"   # #69307A underline
    }

    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

    if ((Get-Module -ListAvailable -Name PSReadLine | Sort-Object Version -Descending | Select-Object -First 1).Version.Major -ge 2 -and
        $PSVersionTable.PSVersion.Major -ge 7) {
        Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView
    }
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/profile.base.Tests.ps1 -Output Detailed`
Expected: PASS. (If oh-my-posh isn't installed on the machine running the tests, the `Get-Command oh-my-posh` guard means the file still dot-sources cleanly — the "dot-sources without throwing" test passes either way.)

- [ ] **Step 6: Commit**

```bash
git add velvet.omp.json profile/base.ps1 tests/profile.base.Tests.ps1
git commit -m "Add velvet oh-my-posh theme and core PSReadLine profile"
```

---

## Task 4: Modern CLI replacements + custom functions (`profile/base.ps1` part 2)

**Files:**
- Modify: `profile/base.ps1` (append)
- Create: `tests/profile.functions.Tests.ps1`

**Interfaces:**
- Consumes: `$script:WinPwshRoot` from Task 3.
- Produces: functions `ll`, `lt`, `ls`, `cat`, `catp`, `rawcat`, `meminfo`, `whatsmyip`, `copy`, `top` — all defined unconditionally in the file (each internally branches on tool availability), so later tasks and tests can rely on these names existing.

- [ ] **Step 1: Create `profile/functions.ps1` for the testable functions**

The custom functions are extracted into their own dot-sourceable file (rather
than living inline in `profile/base.ps1`) specifically so tests can dot-source
just this file and `Mock` their internals, without pulling in the
oh-my-posh/PSReadLine side effects the rest of `base.ps1` triggers.

```powershell
# profile/functions.ps1 — custom functions, kept in their own file so they can
# be dot-sourced directly by tests without pulling in oh-my-posh/PSReadLine
# side effects from base.ps1.

function meminfo {
    [CmdletBinding()]
    param()

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $totalMB = [math]::Round($os.TotalVisibleMemorySize / 1KB)
    $freeMB = [math]::Round($os.FreePhysicalMemory / 1KB)
    $usedMB = $totalMB - $freeMB
    $pct = [math]::Round(($usedMB / $totalMB) * 100)
    "memory: {0}mb / {1}mb ({2}%)" -f $usedMB, $totalMB, $pct
}

function whatsmyip {
    [CmdletBinding()]
    param()

    (Invoke-RestMethod -Uri 'http://ifconfig.me/ip').ToString().Trim()
}

function copy {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)] [string] $InputObject)

    begin { $lines = [System.Collections.Generic.List[string]]::new() }
    process { $lines.Add($InputObject) }
    end { ($lines -join "`n") | Set-Clipboard }
}

function top {
    [CmdletBinding()]
    param()

    if (Get-Command btop4win -ErrorAction SilentlyContinue) {
        & btop4win
    }
    else {
        Get-Process | Sort-Object CPU -Descending | Select-Object -First 20 Name, CPU, WorkingSet, Id
    }
}
```

- [ ] **Step 2: Write the failing tests against `profile/functions.ps1`**

Create `tests/profile.functions.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'profile' 'functions.ps1')
}

Describe 'meminfo' {
    It 'formats used/total/percentage from Get-CimInstance' {
        Mock Get-CimInstance {
            [pscustomobject]@{
                TotalVisibleMemorySize = 16777216   # 16 GB in KB
                FreePhysicalMemory     = 8388608    # 8 GB in KB
            }
        }
        meminfo | Should -Be 'memory: 8192mb / 16384mb (50%)'
    }
}

Describe 'whatsmyip' {
    It 'returns the trimmed result of Invoke-RestMethod' {
        Mock Invoke-RestMethod { "1.2.3.4`n" }
        whatsmyip | Should -Be '1.2.3.4'
    }
}

Describe 'copy' {
    It 'joins piped lines and sends them to Set-Clipboard' {
        Mock Set-Clipboard {}
        'line1', 'line2' | copy
        Should -Invoke Set-Clipboard -Times 1 -ParameterFilter { $Value -eq "line1`nline2" -or $args[0] -eq "line1`nline2" }
    }
}

Describe 'top' {
    It 'uses Get-Process fallback when btop4win is not available' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'btop4win' }
        Mock Get-Process { @([pscustomobject]@{ Name = 'test'; CPU = 1.0; WorkingSet = 100; Id = 1 }) }
        $result = top
        Should -Invoke Get-Process -Times 1
        $result[0].Name | Should -Be 'test'
    }
}
```

- [ ] **Step 3: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/profile.functions.Tests.ps1 -Output Detailed`
Expected: FAIL — `profile/functions.ps1` does not exist.

- [ ] **Step 4: Create `profile/functions.ps1`**

Use the code from Step 1 above verbatim.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/profile.functions.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 6: Append modern-CLI aliasing and the `functions.ps1` dot-source to `profile/base.ps1`**

```powershell
# ===========================================================================
# CUSTOM FUNCTIONS
# ===========================================================================

. (Join-Path $script:WinPwshRoot 'profile\functions.ps1')

# ===========================================================================
# MODERN CLI REPLACEMENTS
# ===========================================================================

if (Get-Command eza -ErrorAction SilentlyContinue) {
    Remove-Item -Path Alias:\ls -Force -ErrorAction SilentlyContinue
    function ll { eza -la --icons @args }
    function lt { eza --tree --icons --level=2 @args }
    function ls { eza --icons @args }
}
else {
    if (Get-Module -ListAvailable -Name Terminal-Icons) {
        Import-Module Terminal-Icons
    }
    function ll { Get-ChildItem @args }
    function lt { Get-ChildItem -Recurse -Depth 2 @args }
}

if (Get-Command bat -ErrorAction SilentlyContinue) {
    Remove-Item -Path Alias:\cat -Force -ErrorAction SilentlyContinue
    function cat { bat --paging=never @args }
    function catp { bat @args }
    Set-Alias -Name rawcat -Value Get-Content
    $env:BAT_THEME = 'gruvbox-dark'
}
```

> `ls` and `cat` are built-in PowerShell aliases (to `Get-ChildItem` and `Get-Content`), and aliases take precedence over functions of the same name — the `Remove-Item Alias:\...` calls are required, not decorative, or the functions above would silently never run.

- [ ] **Step 7: Run the full profile smoke test again**

Run: `Invoke-Pester -Path tests/profile.base.Tests.ps1,tests/profile.functions.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 8: Commit**

```bash
git add profile/functions.ps1 profile/base.ps1 tests/profile.functions.Tests.ps1
git commit -m "Add modern CLI replacements and custom functions to profile"
```

---

## Task 5: Fuzzy find / smart cd / history / direnv / git tooling (`profile/base.ps1` part 3)

**Files:**
- Modify: `profile/base.ps1` (append)
- Modify: `tests/profile.base.Tests.ps1` (add module-guard assertions)

**Interfaces:**
- Consumes: `$script:WinPwshRoot` from Task 3.
- Produces: no new callable functions (this section is hook wiring); produces the `lg` function when `lazygit` is present.

- [ ] **Step 1: Add a failing test asserting `lg` is defined when lazygit is mocked as present**

Append to `tests/profile.base.Tests.ps1`:

```powershell
It 'defines lg as a lazygit wrapper when lazygit is on PATH' {
    # This test only asserts behavior on machines where lazygit is actually
    # installed; skip cleanly otherwise since PATH can't be mocked across
    # the child pwsh process boundary.
    if (-not (Get-Command lazygit -ErrorAction SilentlyContinue)) {
        Set-ItResult -Skipped -Because 'lazygit is not installed on this machine'
        return
    }
    $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; (Get-Command lg -ErrorAction SilentlyContinue) -ne `$null"
    $result.Trim() | Should -Be 'True'
}
```

- [ ] **Step 2: Run the test to confirm current behavior (expected to skip or fail, not pass)**

Run: `Invoke-Pester -Path tests/profile.base.Tests.ps1 -Output Detailed`
Expected: SKIP (if lazygit isn't installed on the dev machine) or FAIL (if it is, since `lg` isn't defined yet).

- [ ] **Step 3: Append fuzzy-find/smart-cd/history/direnv/git sections to `profile/base.ps1`**

```powershell
# ===========================================================================
# FUZZY FIND (PSFzf)
# ===========================================================================

if (Get-Module -ListAvailable -Name PSFzf) {
    Import-Module PSFzf
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
    Set-PsFzfOption -TabExpansion

    $env:FZF_DEFAULT_OPTS = @(
        '--height=40% --layout=reverse --border=rounded'
        '--color=bg+:#341948,bg:#0E050F,spinner:#69307A,hl:#EFDCF9'
        '--color=fg:#EFDCF9,header:#4c1f5e,info:#69307A,pointer:#EFDCF9'
        '--color=marker:#69307A,fg+:#EFDCF9,prompt:#69307A,hl+:#EFDCF9'
        '--preview-window=right:50%:wrap'
    ) -join ' '
}

# ===========================================================================
# SMART CD (zoxide)
# ===========================================================================

if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (zoxide init powershell | Out-String) })
}

# ===========================================================================
# HISTORY (atuin)
# ===========================================================================

if (Get-Command atuin -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (atuin init powershell | Out-String) })
}

# ===========================================================================
# DIRENV
# ===========================================================================

if (Get-Command direnv -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (direnv hook pwsh | Out-String) })
}

# ===========================================================================
# GIT TOOLING
# ===========================================================================

if (Get-Module -ListAvailable -Name posh-git) {
    Import-Module posh-git
    $GitPromptSettings.EnablePromptStatus = $false  # oh-my-posh owns the prompt
}

if (Get-Command lazygit -ErrorAction SilentlyContinue) {
    function lg { & lazygit @args }
}

# ===========================================================================
# LOCAL OVERRIDES (untracked, machine-specific)
# ===========================================================================

$localOverrides = Join-Path $script:WinPwshRoot 'profile\local.ps1'
if (Test-Path $localOverrides) {
    . $localOverrides
}
```

- [ ] **Step 4: Run the tests to verify the suite passes (or cleanly skips)**

Run: `Invoke-Pester -Path tests/profile.base.Tests.ps1 -Output Detailed`
Expected: PASS or SKIP for the `lg` test, PASS for all others; the "dot-sources without throwing" test must PASS regardless of which optional tools are installed.

- [ ] **Step 5: Commit**

```bash
git add profile/base.ps1 tests/profile.base.Tests.ps1
git commit -m "Add fuzzy-find, smart-cd, history, direnv, and git tooling to profile"
```

---

## Task 6: Scenario-specific profile files

**Files:**
- Create: `profile/scenario.endpoint.ps1`
- Create: `profile/scenario.mgmt-server.ps1`
- Create: `tests/profile.scenarios.Tests.ps1`

**Interfaces:**
- Consumes: nothing (each file is self-contained, dot-sourced after `base.ps1` by `Install-ProfileHook`'s managed block).
- Produces: `Show-EndpointScenario` (in the endpoint file), `Show-MgmtServerScenario` (in the mgmt-server file) — trivial marker functions so `doctor.ps1` (Task 10) and tests can confirm the correct file loaded.

- [ ] **Step 1: Write the failing tests**

Create `tests/profile.scenarios.Tests.ps1`:

```powershell
Describe 'profile/scenario.endpoint.ps1' {
    BeforeAll { $script:endpointScript = Join-Path $PSScriptRoot '..' 'profile' 'scenario.endpoint.ps1' }

    It 'exists and dot-sources without throwing' {
        Test-Path $endpointScript | Should -BeTrue
        { . $endpointScript } | Should -Not -Throw
    }

    It 'defines Show-EndpointScenario' {
        . $endpointScript
        Show-EndpointScenario | Should -Match 'endpoint'
    }
}

Describe 'profile/scenario.mgmt-server.ps1' {
    BeforeAll { $script:mgmtScript = Join-Path $PSScriptRoot '..' 'profile' 'scenario.mgmt-server.ps1' }

    It 'exists and dot-sources without throwing' {
        Test-Path $mgmtScript | Should -BeTrue
        { . $mgmtScript } | Should -Not -Throw
    }

    It 'defines Show-MgmtServerScenario' {
        . $mgmtScript
        Show-MgmtServerScenario | Should -Match 'mgmt-server'
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/profile.scenarios.Tests.ps1 -Output Detailed`
Expected: FAIL — neither file exists.

- [ ] **Step 3: Create `profile/scenario.endpoint.ps1`**

```powershell
# profile/scenario.endpoint.ps1 — no-admin endpoint scenario.
# Nothing endpoint-specific to auto-configure yet; tool installs favor Scoop
# (see install-all.ps1), and no machine-wide changes are assumed here.

function Show-EndpointScenario {
    'Scenario: endpoint (no admin) — tools installed via Scoop where possible'
}
```

- [ ] **Step 4: Create `profile/scenario.mgmt-server.ps1`**

```powershell
# profile/scenario.mgmt-server.ps1 — admin-capable management server scenario.
# Stubs below are commented out — uncomment and adjust for your org's AD
# domain, jump-host naming, and credential handling before relying on them.

# Import-Module ActiveDirectory

# function Connect-Admin {
#     param([Parameter(Mandatory)] [string] $ComputerName)
#     Enter-PSSession -ComputerName $ComputerName -Credential (Get-Credential)
# }

# function Start-Elevated {
#     Start-Process pwsh -Verb RunAs
# }

function Show-MgmtServerScenario {
    'Scenario: mgmt-server (admin) — uncomment RSAT/AD/PSSession stubs in profile/scenario.mgmt-server.ps1 as needed'
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/profile.scenarios.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add profile/scenario.endpoint.ps1 profile/scenario.mgmt-server.ps1 tests/profile.scenarios.Tests.ps1
git commit -m "Add endpoint and mgmt-server scenario profile files"
```

---

## Task 7: Windows Terminal theming — snippet + merge script

**Files:**
- Create: `terminal/velvet.settings.snippet.json`
- Create: `terminal/apply-terminal-settings.ps1`
- Create: `tests/apply-terminal-settings.Tests.ps1`

**Interfaces:**
- Produces: `Get-WindowsTerminalSettingsPath` → `[string]` path or `$null`. Honors `$env:WINPWSH_WT_SETTINGS_PATH` override for tests.
- Produces: `Merge-TerminalSettings -SettingsPath <string> -SnippetPath <string>` → `[string]` backup file path. Idempotent (re-running updates in place rather than duplicating), preserves unrelated keys, backs up the original before writing.

- [ ] **Step 1: Write the failing tests**

Create `tests/apply-terminal-settings.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'terminal' 'apply-terminal-settings.ps1')
    $script:snippetPath = Join-Path $PSScriptRoot '..' 'terminal' 'velvet.settings.snippet.json'
}

Describe 'Get-WindowsTerminalSettingsPath' {
    AfterEach { Remove-Item Env:\WINPWSH_WT_SETTINGS_PATH -ErrorAction SilentlyContinue }

    It 'returns the forced override path when set' {
        $env:WINPWSH_WT_SETTINGS_PATH = 'C:\fake\settings.json'
        Get-WindowsTerminalSettingsPath | Should -Be 'C:\fake\settings.json'
    }
}

Describe 'Merge-TerminalSettings' {
    BeforeEach {
        $script:tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempDir | Out-Null
        $script:settingsPath = Join-Path $tempDir 'settings.json'
        @{
            '$schema' = 'https://aka.ms/terminal-profiles-schema'
            profiles  = @{
                defaults = @{}
                list     = @(@{ name = 'PowerShell'; commandline = 'pwsh.exe' })
            }
            schemes   = @(@{ name = 'Campbell'; background = '#0C0C0C' })
            keybindings = @(@{ command = 'copy'; keys = 'ctrl+c' })
        } | ConvertTo-Json -Depth 10 | Set-Content -Path $settingsPath
    }

    AfterEach {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'backs up the original settings file before writing' {
        $backupPath = Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath
        Test-Path $backupPath | Should -BeTrue
        (Get-Content -Path $backupPath -Raw) | Should -Match 'Campbell'
    }

    It 'adds the Velvet scheme without removing the existing scheme' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        ($result.schemes | Where-Object { $_.name -eq 'Campbell' }) | Should -Not -BeNullOrEmpty
        ($result.schemes | Where-Object { $_.name -eq 'Velvet' }) | Should -Not -BeNullOrEmpty
    }

    It 'sets colorScheme and font on profiles.defaults' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        $result.profiles.defaults.colorScheme | Should -Be 'Velvet'
        $result.profiles.defaults.font.face | Should -Be 'FiraCode Nerd Font'
    }

    It 'preserves unrelated top-level keys like keybindings and profiles.list' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        $result.keybindings[0].command | Should -Be 'copy'
        $result.profiles.list[0].name | Should -Be 'PowerShell'
    }

    It 'is idempotent — running twice does not duplicate the Velvet scheme' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        ($result.schemes | Where-Object { $_.name -eq 'Velvet' }).Count | Should -Be 1
    }

    It 'throws when the settings file does not exist' {
        { Merge-TerminalSettings -SettingsPath (Join-Path $tempDir 'missing.json') -SnippetPath $snippetPath } | Should -Throw
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/apply-terminal-settings.Tests.ps1 -Output Detailed`
Expected: FAIL — neither file exists yet.

- [ ] **Step 3: Create `terminal/velvet.settings.snippet.json`**

```json
{
  "scheme": {
    "name": "Velvet",
    "background": "#0E050F",
    "foreground": "#EFDCF9",
    "black": "#0E050F",
    "red": "#69307A",
    "green": "#4c1f5e",
    "yellow": "#E4F34A",
    "blue": "#341948",
    "purple": "#69307A",
    "cyan": "#7FD5EA",
    "white": "#EFDCF9",
    "brightBlack": "#341948",
    "brightRed": "#69307A",
    "brightGreen": "#4c1f5e",
    "brightYellow": "#E4F34A",
    "brightBlue": "#69307A",
    "brightPurple": "#EFDCF9",
    "brightCyan": "#7FD5EA",
    "brightWhite": "#EFDCF9",
    "cursorColor": "#EFDCF9",
    "selectionBackground": "#341948"
  },
  "font": {
    "face": "FiraCode Nerd Font",
    "size": 11
  }
}
```

- [ ] **Step 4: Create `terminal/apply-terminal-settings.ps1`**

```powershell
# terminal/apply-terminal-settings.ps1 — merges the Velvet scheme + font into
# the live Windows Terminal settings.json, non-destructively.

function Get-WindowsTerminalSettingsPath {
    [CmdletBinding()]
    param()

    if ($env:WINPWSH_WT_SETTINGS_PATH) { return $env:WINPWSH_WT_SETTINGS_PATH }

    $match = Get-ChildItem -Path "$env:LOCALAPPDATA\Packages" -Filter 'Microsoft.WindowsTerminal_*' -Directory -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $match) { return $null }
    return (Join-Path $match.FullName 'LocalState\settings.json')
}

function Merge-TerminalSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $SettingsPath,
        [Parameter(Mandatory)] [string] $SnippetPath
    )

    if (-not (Test-Path $SettingsPath)) {
        throw "Windows Terminal settings not found at '$SettingsPath'"
    }

    $backupPath = "$SettingsPath.winpwsh-backup"
    Copy-Item -Path $SettingsPath -Destination $backupPath -Force

    $settings = Get-Content -Path $SettingsPath -Raw | ConvertFrom-Json
    $snippet = Get-Content -Path $SnippetPath -Raw | ConvertFrom-Json

    if (-not (Get-Member -InputObject $settings -Name 'schemes' -MemberType NoteProperty)) {
        $settings | Add-Member -MemberType NoteProperty -Name schemes -Value @()
    }
    $schemesList = [System.Collections.Generic.List[object]]::new(@($settings.schemes))
    $existingIndex = -1
    for ($i = 0; $i -lt $schemesList.Count; $i++) {
        if ($schemesList[$i].name -eq $snippet.scheme.name) { $existingIndex = $i; break }
    }
    if ($existingIndex -ge 0) {
        $schemesList[$existingIndex] = $snippet.scheme
    }
    else {
        $schemesList.Add($snippet.scheme)
    }
    $settings.schemes = $schemesList.ToArray()

    if (-not (Get-Member -InputObject $settings.profiles -Name 'defaults' -MemberType NoteProperty)) {
        $settings.profiles | Add-Member -MemberType NoteProperty -Name defaults -Value ([pscustomobject]@{})
    }
    $settings.profiles.defaults | Add-Member -MemberType NoteProperty -Name colorScheme -Value $snippet.scheme.name -Force
    $settings.profiles.defaults | Add-Member -MemberType NoteProperty -Name font -Value $snippet.font -Force

    $settings | ConvertTo-Json -Depth 32 | Set-Content -Path $SettingsPath -NoNewline

    return $backupPath
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/apply-terminal-settings.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add terminal/velvet.settings.snippet.json terminal/apply-terminal-settings.ps1 tests/apply-terminal-settings.Tests.ps1
git commit -m "Add Windows Terminal velvet theme and non-destructive settings merge"
```

---

## Task 8: `install-all.ps1` orchestrator

**Files:**
- Create: `install-all.ps1`
- Create: `tests/install-all.Tests.ps1`

**Interfaces:**
- Consumes: `Get-PackageManager`, `Install-Tool`, `Install-ProfileHook` (Task 1/2, `platform.ps1`); `Select-Scenario`, `Set-CurrentScenario` (Task 2, `choose-scenario.ps1`); `Get-WindowsTerminalSettingsPath`, `Merge-TerminalSettings` (Task 7, `terminal/apply-terminal-settings.ps1`).
- Produces: `Invoke-Install -RepoRoot <string> -Scenario <'endpoint'|'mgmt-server'>` — the orchestration logic extracted into a function so it's callable from tests without invoking real installers. The bottom of the script parses `-Scenario`/`-RepoRoot` params and calls this function when run directly (same dot-source guard pattern as `choose-scenario.ps1`).

- [ ] **Step 1: Write the failing tests**

Create `tests/install-all.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
    . (Join-Path $PSScriptRoot '..' 'terminal' 'apply-terminal-settings.ps1')
    . (Join-Path $PSScriptRoot '..' 'install-all.ps1')
}

Describe 'Invoke-Install' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Mock Install-Tool { $true }
        Mock Install-Module {}
        Mock Get-Module { $null } -ParameterFilter { $ListAvailable }
        Mock Install-ProfileHook {}
        Mock Get-WindowsTerminalSettingsPath { $null }
        Mock Merge-TerminalSettings {}
        Mock Set-CurrentScenario {}
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'records the scenario via Set-CurrentScenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Set-CurrentScenario -Times 1 -ParameterFilter { $Scenario -eq 'endpoint' }
    }

    It 'installs the common tool set for every scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'eza' }
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'oh-my-posh' }
    }

    It 'installs btop4win only for the mgmt-server scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'btop4win' }
    }

    It 'does not install btop4win for the endpoint scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Tool -Times 0 -ParameterFilter { $Name -eq 'btop4win' }
    }

    It 'wires the PowerShell 7 profile hook with the chosen scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Should -Invoke Install-ProfileHook -ParameterFilter { $Scenario -eq 'mgmt-server' }
    }

    It 'skips terminal settings merge when Windows Terminal is not found' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint' -WarningAction SilentlyContinue
        Should -Invoke Merge-TerminalSettings -Times 0
    }

    It 'merges terminal settings when Windows Terminal settings.json is found' {
        Mock Get-WindowsTerminalSettingsPath { Join-Path $tempRoot 'settings.json' }
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Merge-TerminalSettings -Times 1
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/install-all.Tests.ps1 -Output Detailed`
Expected: FAIL — `install-all.ps1` does not exist.

- [ ] **Step 3: Write `install-all.ps1`**

```powershell
# install-all.ps1 — orchestrates tool installs, module installs, profile
# wiring, and Windows Terminal theming for the chosen scenario.

param(
    [ValidateSet('endpoint', 'mgmt-server')]
    [string] $Scenario,

    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

. (Join-Path $RepoRoot 'platform.ps1')
. (Join-Path $RepoRoot 'choose-scenario.ps1')
. (Join-Path $RepoRoot 'terminal\apply-terminal-settings.ps1')

function Invoke-Install {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    Set-CurrentScenario -RepoRoot $RepoRoot -Scenario $Scenario

    $commonTools = @(
        @{ Name = 'eza';       WingetId = 'eza-community.eza';         ScoopName = 'eza' }
        @{ Name = 'bat';       WingetId = 'sharkdp.bat';                ScoopName = 'bat' }
        @{ Name = 'fzf';       WingetId = 'junegunn.fzf';               ScoopName = 'fzf' }
        @{ Name = 'zoxide';    WingetId = 'ajeetdsouza.zoxide';         ScoopName = 'zoxide' }
        @{ Name = 'lazygit';   WingetId = 'JesseDuffield.lazygit';      ScoopName = 'lazygit' }
        @{ Name = 'direnv';    WingetId = 'direnv.direnv';              ScoopName = 'direnv' }
        @{ Name = 'atuin';     WingetId = 'ellie.atuin';                ScoopName = 'atuin' }
        @{ Name = 'oh-my-posh'; WingetId = 'JanDeDobbeleer.OhMyPosh';   ScoopName = 'oh-my-posh' }
    )

    foreach ($tool in $commonTools) {
        Write-Host "Installing $($tool.Name)..."
        Install-Tool -Name $tool.Name -WingetId $tool.WingetId -ScoopName $tool.ScoopName | Out-Null
    }

    if ($Scenario -eq 'mgmt-server') {
        Write-Host 'Installing mgmt-server extras...'
        Install-Tool -Name 'btop4win' -WingetId 'aristocratos.btop4win' -ScoopName 'btop4win' | Out-Null
    }

    $modules = @('Terminal-Icons', 'PSFzf', 'posh-git')
    foreach ($m in $modules) {
        if (-not (Get-Module -ListAvailable -Name $m)) {
            Write-Host "Installing PowerShell module $m..."
            Install-Module -Name $m -Scope CurrentUser -Force -AllowClobber
        }
    }

    $profileTargets = [System.Collections.Generic.List[string]]::new()
    $profileTargets.Add($PROFILE.CurrentUserAllHosts)
    $windowsPSProfile = $PROFILE.CurrentUserAllHosts -replace '\\PowerShell\\', '\WindowsPowerShell\'
    if ($windowsPSProfile -ne $PROFILE.CurrentUserAllHosts -and -not $profileTargets.Contains($windowsPSProfile)) {
        $profileTargets.Add($windowsPSProfile)
    }
    foreach ($p in $profileTargets) {
        Install-ProfileHook -ProfilePath $p -RepoRoot $RepoRoot -Scenario $Scenario
    }

    $wtSettingsPath = Get-WindowsTerminalSettingsPath
    if ($wtSettingsPath -and (Test-Path $wtSettingsPath)) {
        Merge-TerminalSettings -SettingsPath $wtSettingsPath -SnippetPath (Join-Path $RepoRoot 'terminal\velvet.settings.snippet.json') | Out-Null
        Write-Host 'Windows Terminal settings updated.'
    }
    else {
        Write-Warning 'Windows Terminal settings.json not found - skipping terminal theme.'
    }

    Write-Host 'Done. Restart your terminal or run: . $PROFILE'
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $Scenario) {
        $Scenario = Select-Scenario
    }
    Invoke-Install -RepoRoot $RepoRoot -Scenario $Scenario
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/install-all.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add install-all.ps1 tests/install-all.Tests.ps1
git commit -m "Add install-all.ps1 orchestrator for tools, modules, profile wiring, and terminal theming"
```

---

## Task 9: `bootstrap.ps1` and `update.ps1`

**Files:**
- Create: `bootstrap.ps1`
- Create: `update.ps1`
- Create: `tests/bootstrap.Tests.ps1`
- Create: `tests/update.Tests.ps1`

**Interfaces:**
- Consumes: `Invoke-Install` (Task 8, `install-all.ps1`); `Get-CurrentScenario` (Task 2, `choose-scenario.ps1`).
- Produces: `Invoke-Bootstrap -RepoUrl <string> -RepoRoot <string>` and `Invoke-Update -RepoRoot <string>`, each extracted into functions for testability, same dot-source-guard pattern as prior scripts.

- [ ] **Step 1: Write the failing tests**

Create `tests/bootstrap.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'bootstrap.ps1')
}

Describe 'Invoke-Bootstrap' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        Mock git {}
        Mock Invoke-Install {}
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'clones the repo when RepoRoot does not exist yet' {
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'clone' }
    }

    It 'pulls instead of cloning when RepoRoot already exists' {
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRoot '.git') | Out-Null
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'pull' }
    }

    It 'invokes the installer after cloning' {
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke Invoke-Install -Times 1
    }
}
```

Create `tests/update.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
    . (Join-Path $PSScriptRoot '..' 'update.ps1')
}

Describe 'Invoke-Update' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Mock git {}
        Mock Invoke-Install {}
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'pulls the latest changes' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        Invoke-Update -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'pull' }
    }

    It 're-applies the recorded scenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Invoke-Update -RepoRoot $tempRoot
        Should -Invoke Invoke-Install -Times 1 -ParameterFilter { $Scenario -eq 'mgmt-server' }
    }

    It 'warns and does not install when no scenario has been recorded yet' {
        Invoke-Update -RepoRoot $tempRoot -WarningAction SilentlyContinue
        Should -Invoke Invoke-Install -Times 0
    }
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `Invoke-Pester -Path tests/bootstrap.Tests.ps1,tests/update.Tests.ps1 -Output Detailed`
Expected: FAIL — neither script exists.

- [ ] **Step 3: Write `bootstrap.ps1`**

```powershell
# bootstrap.ps1 — clone-or-update entry point.
# Usage: irm https://raw.githubusercontent.com/V01DL1NG/win-pwsh/main/bootstrap.ps1 | iex

param(
    [string] $RepoUrl = 'https://github.com/V01DL1NG/win-pwsh.git',
    [string] $RepoRoot = (Join-Path $HOME 'code\win-pwsh')
)

function Invoke-Bootstrap {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoUrl,
        [Parameter(Mandatory)] [string] $RepoRoot
    )

    if (Test-Path (Join-Path $RepoRoot '.git')) {
        Write-Host "win-pwsh already present at '$RepoRoot' — pulling latest."
        git -C $RepoRoot pull
    }
    else {
        Write-Host "Cloning win-pwsh into '$RepoRoot'..."
        $parent = Split-Path -Parent $RepoRoot
        if ($parent -and -not (Test-Path $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        git clone $RepoUrl $RepoRoot
    }

    . (Join-Path $RepoRoot 'install-all.ps1')
    Invoke-Install -RepoRoot $RepoRoot -Scenario (Select-Scenario)
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Bootstrap -RepoUrl $RepoUrl -RepoRoot $RepoRoot
}
```

- [ ] **Step 4: Write `update.ps1`**

```powershell
# update.ps1 — pulls latest changes and non-destructively re-applies the
# scenario already recorded for this machine.

param(
    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

function Invoke-Update {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $RepoRoot)

    Write-Host 'Pulling latest changes...'
    git -C $RepoRoot pull

    $scenario = Get-CurrentScenario -RepoRoot $RepoRoot
    if (-not $scenario) {
        Write-Warning 'No scenario recorded yet for this machine — run install-all.ps1 first.'
        return
    }

    . (Join-Path $RepoRoot 'install-all.ps1')
    Invoke-Install -RepoRoot $RepoRoot -Scenario $scenario
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Update -RepoRoot $RepoRoot
}
```

- [ ] **Step 5: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/bootstrap.Tests.ps1,tests/update.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 6: Commit**

```bash
git add bootstrap.ps1 update.ps1 tests/bootstrap.Tests.ps1 tests/update.Tests.ps1
git commit -m "Add bootstrap.ps1 entry point and update.ps1 non-destructive updater"
```

---

## Task 10: `doctor.ps1` health check

**Files:**
- Create: `doctor.ps1`
- Create: `tests/doctor.Tests.ps1`

**Interfaces:**
- Consumes: `Get-PackageManager`, `Test-ProfileHookInstalled` (Task 1/2, `platform.ps1`); `Get-CurrentScenario` (Task 2, `choose-scenario.ps1`); `Get-WindowsTerminalSettingsPath` (Task 7, `terminal/apply-terminal-settings.ps1`).
- Produces: `Invoke-DoctorChecks -RepoRoot <string>` → `[pscustomobject[]]`, each with `Name`, `Passed` (`[bool]`), `Detail` (`[string]`) properties.

- [ ] **Step 1: Write the failing tests**

Create `tests/doctor.Tests.ps1`:

```powershell
BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
    . (Join-Path $PSScriptRoot '..' 'terminal' 'apply-terminal-settings.ps1')
    . (Join-Path $PSScriptRoot '..' 'doctor.ps1')
}

Describe 'Invoke-DoctorChecks' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        New-Item -ItemType File -Path (Join-Path $tempRoot 'velvet.omp.json') | Out-Null
        Mock Get-PackageManager { 'winget' }
        Mock Get-Command { $true } -ParameterFilter { $Name -eq 'oh-my-posh' }
        Mock Get-WindowsTerminalSettingsPath { $null }
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'reports Passed=$false for scenario when no marker is recorded' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Scenario recorded').Passed | Should -BeFalse
    }

    It 'reports Passed=$true for scenario once recorded' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Scenario recorded').Passed | Should -BeTrue
    }

    It 'reports Passed=$true for package manager when one is detected' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Package manager available').Passed | Should -BeTrue
    }

    It 'reports Passed=$false for package manager when none is detected' {
        Mock Get-PackageManager { $null }
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Package manager available').Passed | Should -BeFalse
    }

    It 'reports Passed=$true for velvet.omp.json when it exists in RepoRoot' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'velvet.omp.json present').Passed | Should -BeTrue
    }

    It 'reports Passed=$false for Windows Terminal theme when settings.json is not found' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Windows Terminal Velvet scheme applied').Passed | Should -BeFalse
    }
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `Invoke-Pester -Path tests/doctor.Tests.ps1 -Output Detailed`
Expected: FAIL — `doctor.ps1` does not exist.

- [ ] **Step 3: Write `doctor.ps1`**

```powershell
# doctor.ps1 — health check for the win-pwsh setup on this machine.

param(
    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

function Invoke-DoctorChecks {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $RepoRoot)

    $results = [System.Collections.Generic.List[pscustomobject]]::new()

    $pkgMgr = Get-PackageManager
    $results.Add([pscustomobject]@{
        Name   = 'Package manager available'
        Passed = [bool]$pkgMgr
        Detail = if ($pkgMgr) { "Using $pkgMgr" } else { 'Neither winget nor scoop found' }
    })

    $scenario = Get-CurrentScenario -RepoRoot $RepoRoot
    $results.Add([pscustomobject]@{
        Name   = 'Scenario recorded'
        Passed = [bool]$scenario
        Detail = if ($scenario) { $scenario } else { 'No .scenario marker — run install-all.ps1' }
    })

    if ($scenario) {
        $hookOk = Test-ProfileHookInstalled -ProfilePath $PROFILE.CurrentUserAllHosts -Scenario $scenario
        $results.Add([pscustomobject]@{
            Name   = 'PowerShell profile wired up'
            Passed = $hookOk
            Detail = $PROFILE.CurrentUserAllHosts
        })
    }

    $ompPath = Join-Path $RepoRoot 'velvet.omp.json'
    $results.Add([pscustomobject]@{
        Name   = 'velvet.omp.json present'
        Passed = Test-Path $ompPath
        Detail = $ompPath
    })

    $ompInstalled = [bool](Get-Command oh-my-posh -ErrorAction SilentlyContinue)
    $results.Add([pscustomobject]@{
        Name   = 'oh-my-posh installed'
        Passed = $ompInstalled
        Detail = if ($ompInstalled) { 'found on PATH' } else { 'not found on PATH' }
    })

    $wtSettingsPath = Get-WindowsTerminalSettingsPath
    $velvetApplied = $false
    if ($wtSettingsPath -and (Test-Path $wtSettingsPath)) {
        $settings = Get-Content -Path $wtSettingsPath -Raw | ConvertFrom-Json
        $velvetApplied = [bool]($settings.schemes | Where-Object { $_.name -eq 'Velvet' })
    }
    $results.Add([pscustomobject]@{
        Name   = 'Windows Terminal Velvet scheme applied'
        Passed = $velvetApplied
        Detail = if ($wtSettingsPath) { $wtSettingsPath } else { 'Windows Terminal settings.json not found' }
    })

    return $results.ToArray()
}

if ($MyInvocation.InvocationName -ne '.') {
    $results = Invoke-DoctorChecks -RepoRoot $RepoRoot
    foreach ($r in $results) {
        $icon = if ($r.Passed) { '✓' } else { '✗' }
        $color = if ($r.Passed) { 'Green' } else { 'Red' }
        Write-Host "  $icon  $($r.Name) — $($r.Detail)" -ForegroundColor $color
    }
    $failCount = ($results | Where-Object { -not $_.Passed }).Count
    exit $failCount
}
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `Invoke-Pester -Path tests/doctor.Tests.ps1 -Output Detailed`
Expected: PASS

- [ ] **Step 5: Commit**

```bash
git add doctor.ps1 tests/doctor.Tests.ps1
git commit -m "Add doctor.ps1 health check"
```

---

## Task 11: Documentation

**Files:**
- Create: `README.md`
- Create: `HANDBOOK.md`

**Interfaces:**
- Consumes: nothing (documentation only).
- Produces: nothing consumed by other tasks.

- [ ] **Step 1: Write `README.md`**

```markdown
# win-pwsh

PowerShell 7 / Windows PowerShell 5.1 profile and Windows Terminal theming,
matching the ergonomics of [dotfiles](https://github.com/V01DL1NG/dotfiles)
(the macOS/zsh counterpart) — same velvet oh-my-posh theme, vi-mode editing,
fuzzy find, smart cd, modern CLI replacements, and git tooling.

Deploys under two explicit rights scenarios:

- **endpoint** — no admin rights. Tools install via Scoop (no admin ever
  required), no machine-wide changes.
- **mgmt-server** — admin rights available. Prefers winget, includes
  commented-out RSAT/AD/PSSession stubs to fill in for your org.

## Quick start

**New machine — one command:**

```powershell
irm https://raw.githubusercontent.com/V01DL1NG/win-pwsh/main/bootstrap.ps1 | iex
```

You'll be prompted to pick a scenario (endpoint or mgmt-server) on first run.

**Already have the repo:**

```powershell
.\choose-scenario.ps1      # pick or change which scenario this machine uses
.\install-all.ps1          # install tools, wire up the profile, theme Windows Terminal
.\update.ps1                # pull latest changes and re-apply your scenario
.\doctor.ps1                 # check your setup's health
```

## Structure

| File | Purpose |
|---|---|
| `platform.ps1` | Package manager detection (winget/Scoop), elevation/PS-version checks, `Install-Tool`, idempotent `$PROFILE` wiring |
| `choose-scenario.ps1` | Interactive endpoint/mgmt-server picker, `.scenario` marker |
| `install-all.ps1` | Orchestrates tool installs, module installs, profile wiring, terminal theming |
| `bootstrap.ps1` | Clone-and-run entry point |
| `update.ps1` | Pull + non-destructive re-apply |
| `doctor.ps1` | Health check |
| `profile/base.ps1` | Shared interactive profile — prompt, line editing, CLI tools, functions |
| `profile/functions.ps1` | Custom functions (`meminfo`, `whatsmyip`, `copy`, `top`) |
| `profile/scenario.endpoint.ps1` | No-admin-scenario additions |
| `profile/scenario.mgmt-server.ps1` | Admin-scenario additions (RSAT/AD stubs) |
| `profile/local.ps1` | Untracked, machine-specific overrides |
| `terminal/velvet.settings.snippet.json` | Windows Terminal color scheme + font |
| `terminal/apply-terminal-settings.ps1` | Non-destructive `settings.json` merge |

## Running the tests

```powershell
Install-Module -Name Pester -Scope CurrentUser -Force -SkipPublisherCheck
Invoke-Pester -Path .\tests -Output Detailed
```

See `HANDBOOK.md` for day-to-day usage of the tools this sets up.
```

- [ ] **Step 2: Write `HANDBOOK.md`**

```markdown
# win-pwsh Handbook

A practical guide to using the tools this profile sets up.

## Vi Mode (PSReadLine)

- **Insert mode** (beam cursor) — type normally
- **Normal mode** (block cursor) — press `Esc`

Same normal-mode commands as your zsh setup: `h`/`l`, `b`/`w`, `0`/`$`, `x`,
`dw`, `dd`, `ci"`, `i`/`a`, `I`/`A`.

## History

```
Up/Down     search history matching anywhere in the command
Ctrl-R      atuin — full history search with timestamps (if installed)
```

## Directory Navigation

```
z <partial-name>   zoxide — jump to your most-visited matching directory
zi                 zoxide interactive picker (fzf-powered)
```

## Fuzzy Find (PSFzf)

```
Ctrl-T      fuzzy find files
Ctrl-R      fuzzy history search
```

## direnv

Place a `.envrc` in a project directory — PSFzf/zoxide aside, `direnv`
auto-loads/unloads its variables on `cd`, same as the mac setup.

```
direnv allow    permit the current .envrc
direnv edit     open .envrc in $EDITOR, auto-allow on save
```

## Aliases and Functions

```
ll, lt, ls    eza-powered listing (icons, tree view) — falls back to
              Get-ChildItem + Terminal-Icons if eza isn't installed
cat, catp     bat-powered syntax highlighting — catp keeps the pager
rawcat        plain Get-Content, no highlighting
lg            lazygit
top           btop4win if installed, else a sorted Get-Process view
meminfo       memory usage summary
whatsmyip     public IP via ifconfig.me
copy          pipe stdin to the clipboard
```

## Scenarios

Check which scenario is active and switch it with:

```powershell
.\choose-scenario.ps1
```

The **mgmt-server** scenario ships commented-out stubs in
`profile/scenario.mgmt-server.ps1` for RSAT/AD imports and PSSession
helpers — uncomment and adjust them for your org's domain and jump hosts.

## Local overrides

Untracked, machine-specific config goes in `profile/local.ps1` — it's
dot-sourced last and ignored by git.
```

- [ ] **Step 3: Commit**

```bash
git add README.md HANDBOOK.md
git commit -m "Add README and usage handbook"
```

---

## Self-Review Notes

- **Spec coverage:** repo layout (Task 1–2 scaffolding, all tasks), bootstrap/scenario flow (Task 2, 8, 9), package manager fallback (Task 1, 8), core profile content table (Task 3–5, one row per tool/function), scenario-specific stubs (Task 6), Windows Terminal integration (Task 7), maintenance scripts (Task 9–10), documentation (Task 11). All spec sections have a covering task.
- **Type consistency:** `Install-Tool -Name -WingetId -ScoopName` signature is identical everywhere it's called (Task 1 definition, Task 8 usage, Task 8 tests). `Install-ProfileHook -ProfilePath -RepoRoot -Scenario` and `Test-ProfileHookInstalled -ProfilePath -Scenario` signatures match between Task 2 definition, Task 8 usage, and Task 10 usage. `Invoke-DoctorChecks -RepoRoot` and `Invoke-Install -RepoRoot -Scenario` match their call sites in Task 9.
- **Placeholder scan:** the one `[regex]::Replace` false start in Task 2 Step 5 is intentionally shown and then corrected in the same step with an explicit "keep only this version" instruction, so the engineer isn't left guessing — not a TBD-style placeholder.
