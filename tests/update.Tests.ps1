BeforeAll {
    # install-all.ps1 (and the files it dot-sources) define Invoke-Install
    # as a real command so that Mock below has something to shadow, without
    # requiring a real checkout on disk during tests.
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
    . (Join-Path $PSScriptRoot '..' 'terminal' 'apply-terminal-settings.ps1')
    . (Join-Path $PSScriptRoot '..' 'install-all.ps1')
    . (Join-Path $PSScriptRoot '..' 'update.ps1')
}

Describe 'Invoke-Update' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Mock git {}
        Mock Invoke-Install {}
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'pulls the latest changes' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        Invoke-Update -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'pull' }
    }

    It 're-applies the recorded scenario' {
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Invoke-Update -RepoRoot $tempRoot
        Should -Invoke Invoke-Install -Times 1 -ParameterFilter { $Scenario -eq 'mgmt-server' }
    }

    It 'warns and does not install when no scenario has been recorded yet' {
        Invoke-Update -RepoRoot $tempRoot -WarningAction SilentlyContinue
        Should -Invoke Invoke-Install -Times 0
    }
}
