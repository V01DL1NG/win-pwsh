BeforeAll {
    $script:repoRoot = Join-Path $PSScriptRoot '..'
    . (Join-Path $repoRoot 'platform.ps1')
    . (Join-Path $repoRoot 'choose-scenario.ps1')
    . (Join-Path $repoRoot (Join-Path 'terminal' 'apply-terminal-settings.ps1'))
    . (Join-Path $repoRoot 'install-all.ps1')
}

Describe 'Invoke-Install' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Mock Install-Tool { $true }
        Mock Install-Font { $true }
        Mock Install-Module {}
        Mock Get-Module { $null } -ParameterFilter { $ListAvailable }
        Mock Install-ProfileHook {}
        Mock Get-WindowsTerminalSettingsPath { $null }
        Mock Merge-TerminalSettings {}
        Mock Set-CurrentScenario {}
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'records the scenario via Set-CurrentScenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Set-CurrentScenario -Times 1 -ParameterFilter { $Scenario -eq 'endpoint' }
    }

    It 'installs the common tool set for every scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'eza' }
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'oh-my-posh' }
    }

    It 'installs git as part of the common tool set (needed by bootstrap.ps1/update.ps1 and posh-git/lazygit)' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'git' -and $WingetId -eq 'Git.Git' -and $ScoopName -eq 'git' }
    }

    It 'installs the FiraCode Nerd Font used by velvet.settings.snippet.json and velvet.omp.json, from the nerd-fonts Scoop bucket' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Font -Times 1 -ParameterFilter {
            $WingetId -eq 'DEVCOM.FiraCodeNerdFont' -and $ScoopName -eq 'firacode-nf' -and $ScoopBucket -eq 'nerd-fonts'
        }
    }

    It 'installs btop4win only for the mgmt-server scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Should -Invoke Install-Tool -Times 1 -ParameterFilter { $Name -eq 'btop4win' }
    }

    It 'does not install btop4win for the endpoint scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-Tool -Times 0 -ParameterFilter { $Name -eq 'btop4win' }
    }

    It 'wires the PowerShell 7 profile hook with the chosen scenario' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'mgmt-server'
        Should -Invoke Install-ProfileHook -ParameterFilter { $Scenario -eq 'mgmt-server' }
    }

    It 'wires both the PowerShell 7 and Windows PowerShell 5.1 profiles' {
        Mock Get-ProfileTargetPath {
            @('C:\Users\jo\Documents\PowerShell\profile.ps1',
              'C:\Users\jo\Documents\WindowsPowerShell\profile.ps1')
        }
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Install-ProfileHook -Times 1 -ParameterFilter { $ProfilePath -eq 'C:\Users\jo\Documents\PowerShell\profile.ps1' }
        Should -Invoke Install-ProfileHook -Times 1 -ParameterFilter { $ProfilePath -eq 'C:\Users\jo\Documents\WindowsPowerShell\profile.ps1' }
    }

    It 'skips terminal settings merge when Windows Terminal is not found' {
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint' -WarningAction SilentlyContinue
        Should -Invoke Merge-TerminalSettings -Times 0
    }

    It 'merges terminal settings when Windows Terminal settings.json is found' {
        $fakeSettingsPath = Join-Path $tempRoot 'settings.json'
        Set-Content -Path $fakeSettingsPath -Value '{}'
        Mock Get-WindowsTerminalSettingsPath { $fakeSettingsPath }
        Invoke-Install -RepoRoot $tempRoot -Scenario 'endpoint'
        Should -Invoke Merge-TerminalSettings -Times 1
    }
}
