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
        if ($LASTEXITCODE -ne 0) {
            throw "git pull failed with exit code $LASTEXITCODE"
        }
    }
    else {
        Write-Host "Cloning win-pwsh into '$RepoRoot'..."
        $parent = Split-Path -Parent $RepoRoot
        if ($parent -and -not (Test-Path $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        git clone $RepoUrl $RepoRoot
        if ($LASTEXITCODE -ne 0) {
            throw "git clone failed with exit code $LASTEXITCODE"
        }
    }

    # Prefer the freshly cloned/pulled install-all.ps1 on disk (so bootstrap
    # always installs using the latest code). Fall back to an already-loaded
    # Invoke-Install (e.g. pre-loaded/mocked by a caller or test) only when
    # no on-disk copy exists yet. The $LASTEXITCODE checks above ensure this
    # fallback can only be reached with a genuinely successful clone/pull —
    # never as a silent mask for a failed one.
    #
    # install-all.ps1 is INVOKED (&), never dot-sourced: dot-sourcing would
    # run its param() block in this function's scope and silently clobber
    # any local variable sharing a name with one of its parameters (see the
    # same note in update.ps1). Invoked this way it prompts for the scenario
    # itself when -Scenario is not supplied, so nothing needs to be passed.
    $installAllPath = Join-Path $RepoRoot 'install-all.ps1'
    if (Test-Path $installAllPath) {
        & $installAllPath -RepoRoot $RepoRoot
    }
    elseif ((Get-Command Invoke-Install -ErrorAction SilentlyContinue) -and
            (Get-Command Select-Scenario -ErrorAction SilentlyContinue)) {
        Invoke-Install -RepoRoot $RepoRoot -Scenario (Select-Scenario)
    }
    else {
        throw "Cannot find '$installAllPath' and Invoke-Install/Select-Scenario are not already available."
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Bootstrap -RepoUrl $RepoUrl -RepoRoot $RepoRoot
}
