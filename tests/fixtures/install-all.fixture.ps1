# Test fixture standing in for a freshly cloned/pulled install-all.ps1.
#
# It deliberately mirrors the SHAPE of the real install-all.ps1 — above all its
# param() block. A comment-only stub would make the tests that use it
# meaningless: dot-sourcing a script runs its param block in the CALLER's scope,
# so a stub without one cannot reproduce the class of bug where update.ps1's
# local $scenario is silently overwritten by install-all.ps1's own unbound
# $Scenario. Any fixture used to exercise the "load the real file from disk"
# path must therefore carry a real param block.
#
# Instead of installing anything it appends "<scenario>|<repoRoot>" to
# install-all-receipt.txt inside $RepoRoot, one line per invocation, so tests
# can assert both WHAT it received and HOW MANY times it ran. The receipt is
# written by a uniquely named helper rather than by the Invoke-Install stub
# below, because Pester's Mock installs an *alias* for Invoke-Install that
# takes precedence over any function of the same name defined in here.

param(
    [ValidateSet('endpoint', 'mgmt-server')]
    [string] $Scenario,

    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

function Write-InstallAllFixtureReceipt {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [AllowEmptyString()] [string] $Scenario
    )

    Add-Content -Path (Join-Path $RepoRoot 'install-all-receipt.txt') -Value "$Scenario|$RepoRoot"
}

function Select-Scenario {
    [CmdletBinding()]
    param()
    return 'endpoint'
}

function Invoke-Install {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $Scenario) {
        $Scenario = Select-Scenario
    }
    Write-InstallAllFixtureReceipt -RepoRoot $RepoRoot -Scenario $Scenario
    Invoke-Install -RepoRoot $RepoRoot -Scenario $Scenario
}
