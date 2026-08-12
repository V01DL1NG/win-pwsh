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

        .DESCRIPTION
        Three safety properties, each corresponding to a real failure mode:

        1. Invoke-ScoopBootstrap's pipeline output is discarded (`| Out-Null`).
           Otherwise anything the remote installer script emits (informational
           `Write-Output`, bare strings, etc.) would become part of this
           function's own return value — a non-empty array is truthy, so
           `if (Install-Scoop)` would pass even when scoop never actually
           became available, and the caller would go on to run `scoop install`
           against a still-nonexistent command.
        2. The bootstrap runs inside try/catch. `Invoke-RestMethod | Invoke-Expression`
           executes arbitrary remote content and can throw for reasons entirely
           outside our control (e.g. a corporate proxy returning an HTML block
           page instead of the installer script — exactly the kind of
           managed/locked-down endpoint this fallback exists to serve). An
           unhandled throw here would kill the entire install run — modules,
           profile wiring, terminal theming, everything — before any of that
           had a chance to happen. A failed bootstrap should degrade to
           "Scoop isn't available", not "the whole installer crashed".
        3. $env:WINPWSH_FORCE_PKG_MGR -eq 'none' short-circuits before the
           bootstrap attempt. That override's documented meaning is "no
           package manager, give up" — it exists specifically so contributors
           and tests can force that state safely. Without this guard, forcing
           'none' makes Get-PackageManager return $null, which sends
           Install-Tool/Install-Font down this exact path and — on a machine
           where scoop genuinely isn't installed yet — triggers a real,
           live network call to get.scoop.sh.
    #>
    [CmdletBinding()]
    param()

    if (Get-Command scoop -ErrorAction SilentlyContinue) {
        return $true
    }

    if ($env:WINPWSH_FORCE_PKG_MGR -eq 'none') {
        return $false
    }

    try {
        Invoke-ScoopBootstrap | Out-Null
    }
    catch {
        Write-Warning "Scoop bootstrap failed: $_"
        return $false
    }

    return [bool](Get-Command scoop -ErrorAction SilentlyContinue)
}

function Add-ScoopBucket {
    <#
        .SYNOPSIS
        Ensures a Scoop bucket has been added.

        .DESCRIPTION
        Isolated in its own thin function — exactly like Invoke-WingetInstall,
        Invoke-ScoopInstall, and Invoke-ScoopBootstrap isolate their real
        winget/scoop calls — so that tests can Mock it out entirely.
        `scoop bucket add` is idempotent on its own (a no-op, not an error,
        when the bucket is already present), so no extra presence check is
        layered on top here.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $Name)

    scoop bucket add $Name | Out-Null
    return $LASTEXITCODE -eq 0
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

        ScoopBucket is optional: some Scoop packages (e.g. Nerd Fonts) live
        outside the default 'main' bucket and need `scoop bucket add`
        run first. Tools installed from 'main' should leave it unset.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [string] $WingetId,
        [Parameter(Mandatory)] [string] $ScoopName,
        [string] $ScoopBucket
    )

    $pkgMgr = Get-PackageManager
    $wingetAttempted = $false

    if ($pkgMgr -eq 'winget') {
        $wingetAttempted = $true
        if (Invoke-WingetInstall -WingetId $WingetId) { return $true }
        Write-Warning "winget install of '$Name' failed — falling back to Scoop."
    }
    elseif ($pkgMgr -eq 'scoop') {
        if ($ScoopBucket) { Add-ScoopBucket -Name $ScoopBucket | Out-Null }
        if (Invoke-ScoopInstall -ScoopName $ScoopName) { return $true }
        Write-Warning "scoop install of '$Name' failed."
        return $false
    }

    # Either the winget install failed above, or no package manager was
    # detected at all (e.g. winget absent and Scoop not yet installed) — try
    # Scoop as a fallback, bootstrapping it first if needed.
    if (Install-Scoop) {
        if ($ScoopBucket) { Add-ScoopBucket -Name $ScoopBucket | Out-Null }
        return Invoke-ScoopInstall -ScoopName $ScoopName
    }

    if ($wingetAttempted) {
        Write-Warning "winget install of '$Name' failed and Scoop is unavailable — cannot install '$Name'."
    }
    else {
        Write-Warning "No package manager available (winget or scoop) — cannot install '$Name'."
    }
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
        font file under the user's per-user font directory OR the machine-
        wide font directory.

        .DESCRIPTION
        Get-Command doesn't work as a presence check for fonts — fonts
        aren't commands on PATH. Windows 10+ allows per-user font installs
        under %LOCALAPPDATA%\Microsoft\Windows\Fonts without admin rights,
        which is exactly what matters for the no-admin endpoint scenario, so
        that's the default for FontDirectory. But an elevated install (e.g.
        winget run with admin rights, which is normal on the mgmt-server
        scenario) lands in the machine-wide %WINDIR%\Fonts instead — checking
        only the per-user directory would miss that and re-attempt the
        install on every subsequent run. Both FontDirectory and
        SystemFontDirectory are parameters (rather than baked in) so tests
        can point them at temp directories instead of depending on a real
        Windows font folder layout.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $FileNamePattern,
        [string] $FontDirectory = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }),
        [string] $SystemFontDirectory = $(if ($env:WINDIR) { Join-Path $env:WINDIR 'Fonts' })
    )

    foreach ($dir in @($FontDirectory, $SystemFontDirectory)) {
        if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path $dir)) { continue }
        if (Get-ChildItem -Path $dir -Filter $FileNamePattern -ErrorAction SilentlyContinue) {
            return $true
        }
    }

    return $false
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
        [string] $ScoopBucket,
        [string] $FontDirectory = $(if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Fonts' }),
        [string] $SystemFontDirectory = $(if ($env:WINDIR) { Join-Path $env:WINDIR 'Fonts' })
    )

    # Idempotency guard: if a matching font file already exists (per-user or
    # machine-wide), skip installation
    if (Test-FontInstalled -FileNamePattern $FileNamePattern -FontDirectory $FontDirectory -SystemFontDirectory $SystemFontDirectory) {
        return $true
    }

    return Install-ViaPackageManager -Name $Name -WingetId $WingetId -ScoopName $ScoopName -ScoopBucket $ScoopBucket
}
