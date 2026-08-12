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
