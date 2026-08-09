BeforeAll {
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
}

Describe 'Get-PackageManager' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_PKG_MGR -ErrorAction SilentlyContinue }

    It 'returns winget when forced' {
        $env:WINPWSH_FORCE_PKG_MGR = 'winget'
        Get-PackageManager | Should -Be 'winget'
    }

    It 'returns scoop when forced' {
        $env:WINPWSH_FORCE_PKG_MGR = 'scoop'
        Get-PackageManager | Should -Be 'scoop'
    }

    It 'returns $null when forced to none' {
        $env:WINPWSH_FORCE_PKG_MGR = 'none'
        Get-PackageManager | Should -BeNullOrEmpty
    }
}

Describe 'Test-IsElevated' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_ELEVATED -ErrorAction SilentlyContinue }

    It 'returns $true when forced to 1' {
        $env:WINPWSH_FORCE_ELEVATED = '1'
        Test-IsElevated | Should -BeTrue
    }

    It 'returns $false when forced to 0' {
        $env:WINPWSH_FORCE_ELEVATED = '0'
        Test-IsElevated | Should -BeFalse
    }
}

Describe 'Get-PSMajorVersion' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_PSVERSION -ErrorAction SilentlyContinue }

    It 'returns the forced version as an int' {
        $env:WINPWSH_FORCE_PSVERSION = '5'
        Get-PSMajorVersion | Should -Be 5
    }

    It 'falls back to $PSVersionTable when not forced' {
        Get-PSMajorVersion | Should -Be $PSVersionTable.PSVersion.Major
    }
}

Describe 'Install-Tool' {
    It 'calls Invoke-WingetInstall when winget is the package manager' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 1 -ParameterFilter { $WingetId -eq 'sharkdp.bat' }
        Should -Invoke Invoke-ScoopInstall -Times 0
    }

    It 'falls back to Invoke-ScoopInstall when package manager is scoop' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'scoop' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'bat' }
        Should -Invoke Invoke-WingetInstall -Times 0
    }

    It 'warns and returns $false when no package manager is available' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { $null }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeFalse
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
    }

    It 'skips installation and returns $true when tool is already on PATH' {
        Mock Get-Command { $true }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
    }
}
