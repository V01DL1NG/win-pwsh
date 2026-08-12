BeforeAll {
    $script:repoRoot = Join-Path $PSScriptRoot '..'
    . (Join-Path $repoRoot 'platform.ps1')
    . (Join-Path $repoRoot 'choose-scenario.ps1')
    . (Join-Path $repoRoot (Join-Path 'terminal' 'apply-terminal-settings.ps1'))
    . (Join-Path $repoRoot 'doctor.ps1')
}

Describe 'Invoke-DoctorChecks' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        New-Item -ItemType File -Path (Join-Path $tempRoot 'velvet.omp.json') | Out-Null
        Mock Get-PackageManager { 'winget' }
        Mock Get-Command { $true } -ParameterFilter { $Name -eq 'oh-my-posh' }
        Mock Get-WindowsTerminalSettingsPath { $null }
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'reports Passed=$false for scenario when no marker is recorded' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Scenario recorded').Passed | Should -BeFalse
    }

    It 'reports Passed=$true for scenario once recorded' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Scenario recorded').Passed | Should -BeTrue
    }

    It 'reports Passed=$true for package manager when one is detected' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Package manager available').Passed | Should -BeTrue
    }

    It 'reports Passed=$false for package manager when none is detected' {
        Mock Get-PackageManager { $null }
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Package manager available').Passed | Should -BeFalse
    }

    It 'reports Passed=$true for velvet.omp.json when it exists in RepoRoot' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'velvet.omp.json present').Passed | Should -BeTrue
    }

    It 'reports Passed=$false for Windows Terminal theme when settings.json is not found' {
        $results = Invoke-DoctorChecks -RepoRoot $tempRoot
        ($results | Where-Object Name -eq 'Windows Terminal Velvet scheme applied').Passed | Should -BeFalse
    }
}
