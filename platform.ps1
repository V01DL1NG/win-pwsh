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

function Invoke-ScoopBootstrap {
    <#
        .SYNOPSIS
        Runs Scoop's real, official bootstrap installer.

        .DESCRIPTION
        Isolated in its own thin function — exactly like Invoke-WingetInstall
        and Invoke-ScoopInstall isolate their real winget/scoop calls — so
        that tests can Mock it out entirely. This performs a real network
        request and must never run for real inside a test.
    #>
    [CmdletBinding()]
    param()

    Invoke-RestMethod get.scoop.sh | Invoke-Expression
}

function Install-Scoop {
    <#
        .SYNOPSIS
        Ensures Scoop is available, bootstrapping it if it is not already
        installed. Scoop's official installer requires no admin rights and
        installs entirely under %USERPROFILE%\scoop, which is what makes it
        viable on a locked-down, no-admin endpoint.
    #>
    [CmdletBinding()]
    param()

    if (Get-Command scoop -ErrorAction SilentlyContinue) {
        return $true
    }

    Invoke-ScoopBootstrap
    return [bool](Get-Command scoop -ErrorAction SilentlyContinue)
}

function Install-ViaPackageManager {
    <#
        .SYNOPSIS
        Shared winget-then-Scoop dispatch used by both Install-Tool and
        Install-Font.

        .DESCRIPTION
        Prefers winget when it is the detected package manager; if the
        winget install fails, or no package manager was detected at all,
        falls back to Scoop — bootstrapping Scoop first if it isn't already
        installed. Callers are responsible for their own "already installed"
        idempotency guard before calling this (a command-on-PATH check for
        tools, a font-file check for fonts) since that check differs by
        install kind.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $WingetId,
        [Parameter(Mandatory)] [string] $ScoopName
    )

    $pkgMgr = Get-PackageManager

    if ($pkgMgr -eq 'winget') {
        if (Invoke-WingetInstall -WingetId $WingetId) { return $true }
        Write-Warning "winget install of '$Name' failed — falling back to Scoop."
    }
    elseif ($pkgMgr -eq 'scoop') {
        return Invoke-ScoopInstall -ScoopName $ScoopName
    }

    # Either the winget install failed above, or no package manager was
    # detected at all (e.g. winget absent and Scoop not yet installed) — try
    # Scoop as a fallback, bootstrapping it first if needed.
    if (Install-Scoop) {
        return Invoke-ScoopInstall -ScoopName $ScoopName
    }

    Write-Warning "No package manager available (winget or scoop) — cannot install '$Name'."
    return $false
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

    return Install-ViaPackageManager -Name $Name -WingetId $WingetId -ScoopName $ScoopName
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

function Get-ProfileTargetPath {
    <#
        .SYNOPSIS
        Returns every CurrentUserAllHosts profile path that should be wired up,
        independent of which shell is currently running.

        .DESCRIPTION
        PowerShell 7 keeps its per-user profile in
        <Documents>\PowerShell\profile.ps1 while Windows PowerShell 5.1 uses
        <Documents>\WindowsPowerShell\profile.ps1. Deriving one from the other
        by string-replacing '\PowerShell\' only works when running FROM
        PowerShell 7 — from 5.1 the pattern never matches, so the dedup guard
        skips it and the PowerShell 7 profile is never wired. Instead, split
        the given path into <parent><sep><shell folder><sep><leaf> and rebuild
        BOTH variants explicitly, so the result is identical no matter which
        shell invoked the installer.
    #>
    [CmdletBinding()]
    param([string] $AllHostsProfile = $PROFILE.CurrentUserAllHosts)

    $targets = [System.Collections.Generic.List[string]]::new()
    if ([string]::IsNullOrWhiteSpace($AllHostsProfile)) { return $targets.ToArray() }
    $targets.Add($AllHostsProfile)

    # Plain string parsing (no Split-Path/Join-Path) so the separators of the
    # incoming path are preserved verbatim — that keeps the rebuilt PowerShell
    # variant byte-identical to $PROFILE.CurrentUserAllHosts when it is the
    # one we started from, which is what the dedup below relies on.
    $pattern = '^(?<parent>.*)(?<sep1>[\\/])(?:WindowsPowerShell|PowerShell)(?<sep2>[\\/])(?<leaf>[^\\/]+)$'
    if ($AllHostsProfile -notmatch $pattern) { return $targets.ToArray() }

    $parent = $Matches['parent']
    $sep1 = $Matches['sep1']
    $sep2 = $Matches['sep2']
    $leaf = $Matches['leaf']

    foreach ($folder in @('PowerShell', 'WindowsPowerShell')) {
        $candidate = "$parent$sep1$folder$sep2$leaf"
        # -eq on strings is case-insensitive, which is what Windows paths want.
        if (-not ($targets | Where-Object { $_ -eq $candidate })) {
            $targets.Add($candidate)
        }
    }

    return $targets.ToArray()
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

function Test-FontInstalled {
    <#
        .SYNOPSIS
        Checks whether a font is already installed by looking for a matching
        font file under the user's per-user font directory.

        .DESCRIPTION
        Get-Command doesn't work as a presence check for fonts — fonts
        aren't commands on PATH. Windows 10+ allows per-user font installs
        under %LOCALAPPDATA%\Microsoft\Windows\Fonts without admin rights,
        which is exactly what matters for the no-admin endpoint scenario, so
        that's the default directory checked here. FontDirectory is a
        parameter (rather than baked in) so tests can point it at a temp
        directory instead of depending on a real Windows font folder layout.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $FileNamePattern,
        [string] $FontDirectory = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' })
    )

    if ([string]::IsNullOrWhiteSpace($FontDirectory) -or -not (Test-Path $FontDirectory)) {
        return $false
    }

    return [bool](Get-ChildItem -Path $FontDirectory -Filter $FileNamePattern -ErrorAction SilentlyContinue)
}

function Install-Font {
    <#
        .SYNOPSIS
        Installs a font via winget (falling back to Scoop) unless a
        matching font file is already present.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $WingetId,
        [Parameter(Mandatory)] [string] $ScoopName,
        [Parameter(Mandatory)] [string] $FileNamePattern,
        [string] $FontDirectory = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' })
    )

    # Idempotency guard: if a matching font file already exists, skip installation
    if (Test-FontInstalled -FileNamePattern $FileNamePattern -FontDirectory $FontDirectory) {
        return $true
    }

    return Install-ViaPackageManager -Name $Name -WingetId $WingetId -ScoopName $ScoopName
}
