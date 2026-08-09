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
