# doctor.ps1 — health check for the win-pwsh setup on this machine.

param(
    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

. (Join-Path $RepoRoot 'platform.ps1')
. (Join-Path $RepoRoot 'choose-scenario.ps1')
# NOTE: nested two-argument Join-Path calls only — the 3+ argument form
# (-AdditionalChildPath) is PowerShell 6+ and throws on Windows PowerShell 5.1.
. (Join-Path $RepoRoot (Join-Path 'terminal' 'apply-terminal-settings.ps1'))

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
