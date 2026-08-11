BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot '..') 'choose-scenario.ps1')
}

Describe 'Get-CurrentScenario / Set-CurrentScenario' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns $null when no marker file exists' {
        Get-CurrentScenario -RepoRoot $tempRoot | Should -BeNullOrEmpty
    }

    It 'round-trips a scenario through Set-CurrentScenario and Get-CurrentScenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Get-CurrentScenario -RepoRoot $tempRoot | Should -Be 'mgmt-server'
    }

    It 'overwrites a previously recorded scenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Get-CurrentScenario -RepoRoot $tempRoot | Should -Be 'mgmt-server'
    }
}

Describe 'Select-Scenario' {
    It 'returns endpoint when the user types endpoint' {
        Mock Read-Host { 'endpoint' }
        Select-Scenario | Should -Be 'endpoint'
    }

    It 'returns mgmt-server when the user types mgmt-server' {
        Mock Read-Host { 'mgmt-server' }
        Select-Scenario | Should -Be 'mgmt-server'
    }

    It 're-prompts on invalid input then accepts a valid value' {
        $script:callCount = 0
        Mock Read-Host {
            $script:callCount++
            if ($script:callCount -eq 1) { 'nonsense' } else { 'endpoint' }
        }
        Select-Scenario | Should -Be 'endpoint'
        Should -Invoke Read-Host -Times 2
    }
}
