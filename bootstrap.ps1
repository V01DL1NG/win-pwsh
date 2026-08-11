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

    # Prefer the freshly cloned/pulled install-all.ps1 on disk (so bootstrap
    # always installs using the latest code). Fall back to an already-loaded
    # Invoke-Install (e.g. pre-loaded/mocked by a caller or test) only when
    # no on-disk copy exists yet.
    $installAllPath = Join-Path $RepoRoot 'install-all.ps1'
    if (Test-Path $installAllPath) {
        . $installAllPath
    }
    elseif (-not (Get-Command Invoke-Install -ErrorAction SilentlyContinue)) {
        throw "Cannot find '$installAllPath' and Invoke-Install is not already available."
    }
    Invoke-Install -RepoRoot $RepoRoot -Scenario (Select-Scenario)
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Bootstrap -RepoUrl $RepoUrl -RepoRoot $RepoRoot
}
