# update.ps1 — pulls latest changes and non-destructively re-applies the
# scenario already recorded for this machine.

param(
    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

. (Join-Path $RepoRoot 'choose-scenario.ps1')

function Invoke-Update {
    [CmdletBinding()]
    param([Parameter(Mandatory)] [string] $RepoRoot)

    Write-Host 'Pulling latest changes...'
    git -C $RepoRoot pull
    if ($LASTEXITCODE -ne 0) {
        throw "git pull failed with exit code $LASTEXITCODE"
    }

    $scenario = Get-CurrentScenario -RepoRoot $RepoRoot
    if (-not $scenario) {
        Write-Warning 'No scenario recorded yet for this machine — run install-all.ps1 first.'
        return
    }

    # Prefer the freshly pulled install-all.ps1 on disk (so update always
    # re-installs using the latest code). Fall back to an already-loaded
    # Invoke-Install (e.g. pre-loaded/mocked by a caller or test) only when
    # no on-disk copy exists yet. The $LASTEXITCODE check above ensures this
    # fallback can only be reached with a genuinely successful pull — never
    # as a silent mask for a failed one.
    #
    # install-all.ps1 is INVOKED (&), never dot-sourced. It has its own
    # param() block, and dot-sourcing runs a param block in the *caller's*
    # scope: because PowerShell variable names are case-insensitive, that
    # would silently overwrite $scenario above with install-all.ps1's own
    # unbound $Scenario (an empty string) and $RepoRoot with its default.
    # Invoking it as a script keeps its parameters in its own scope, and the
    # scenario is handed over explicitly as an argument evaluated here.
    $installAllPath = Join-Path $RepoRoot 'install-all.ps1'
    if (Test-Path $installAllPath) {
        & $installAllPath -RepoRoot $RepoRoot -Scenario $scenario
    }
    elseif (Get-Command Invoke-Install -ErrorAction SilentlyContinue) {
        Invoke-Install -RepoRoot $RepoRoot -Scenario $scenario
    }
    else {
        throw "Cannot find '$installAllPath' and Invoke-Install is not already available."
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Update -RepoRoot $RepoRoot
}
