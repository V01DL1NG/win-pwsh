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

    # Idempotency guard: if tool is already on PATH, skip installation
    if (Get-Command -Name $Name -ErrorAction SilentlyContinue) {
        return $true
    }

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
