BeforeAll {
    . (Join-Path (Join-Path $PSScriptRoot '..') 'platform.ps1')

    # Fail-fast guard: Invoke-ScoopBootstrap performs a real network call
    # (Invoke-RestMethod get.scoop.sh | Invoke-Expression) and must NEVER run
    # for real inside a test. This file-scope mock means any test path that
    # reaches it without its own local override fails loudly and immediately
    # instead of silently hitting the network — turning "every test author
    # must remember to mock this" into "a leak fails the test suite". Pester
    # scopes Describe/It-level `Mock Invoke-ScoopBootstrap { ... }` calls more
    # narrowly than this file-scope one, so they still take precedence where
    # a test needs specific bootstrap behavior.
    Mock Invoke-ScoopBootstrap { throw 'REAL BOOTSTRAP REACHED IN A TEST' }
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
        Mock Install-Scoop { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 1 -ParameterFilter { $WingetId -eq 'sharkdp.bat' }
        Should -Invoke Invoke-ScoopInstall -Times 0
        Should -Invoke Install-Scoop -Times 0
    }

    It 'falls back to Invoke-ScoopInstall when package manager is scoop' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'scoop' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }
        Mock Install-Scoop { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'bat' }
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Install-Scoop -Times 0
    }

    It 'warns and returns $false when no package manager is available and Scoop cannot be bootstrapped' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { $null }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }
        Mock Install-Scoop { $false }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeFalse
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
        Should -Invoke Install-Scoop -Times 1
    }

    It 'skips installation and returns $true when tool is already on PATH' {
        Mock Get-Command { $true }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }
        Mock Install-Scoop { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
        Should -Invoke Install-Scoop -Times 0
    }

    It 'falls back to Scoop when winget install fails' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $false }
        Mock Install-Scoop { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 1 -ParameterFilter { $WingetId -eq 'sharkdp.bat' }
        Should -Invoke Install-Scoop -Times 1
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'bat' }
    }

    It 'returns $false when winget install fails and Scoop cannot be bootstrapped' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $false }
        Mock Install-Scoop { $false }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeFalse
        Should -Invoke Invoke-ScoopInstall -Times 0
    }

    It 'warns distinctly when winget failed vs. when no package manager was ever available' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $false }
        Mock Install-Scoop { $false }
        Mock Invoke-ScoopInstall { $true }

        Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningVariable warnings -WarningAction SilentlyContinue | Out-Null

        ($warnings | Out-String) | Should -Match 'winget install of ''bat'' failed and Scoop is unavailable'
        ($warnings | Out-String) | Should -Not -Match 'No package manager available'
    }

    It 'returns $false and warns when scoop is the detected manager but the install fails, without retrying Scoop bootstrap' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { 'scoop' }
        Mock Invoke-ScoopInstall { $false }
        Mock Install-Scoop { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat' -WarningAction SilentlyContinue

        $result | Should -BeFalse
        Should -Invoke Install-Scoop -Times 0
    }

    It 'bootstraps and uses Scoop when no package manager was initially detected' {
        Mock Get-Command { $null }
        Mock Get-PackageManager { $null }
        Mock Install-Scoop { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Tool -Name 'bat' -WingetId 'sharkdp.bat' -ScoopName 'bat'

        $result | Should -BeTrue
        Should -Invoke Install-Scoop -Times 1
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'bat' }
    }
}

Describe 'Install-Scoop' {
    AfterEach { Remove-Item Env:\WINPWSH_FORCE_PKG_MGR -ErrorAction SilentlyContinue }

    It 'returns $true without bootstrapping when scoop is already on PATH' {
        Mock Get-Command { $true } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap {}

        $result = Install-Scoop

        $result | Should -BeTrue
        Should -Invoke Invoke-ScoopBootstrap -Times 0
    }

    It 'bootstraps scoop when missing and returns $true if scoop is present afterward' {
        $script:installScoopCallCount = 0
        Mock Get-Command {
            $script:installScoopCallCount++
            if ($script:installScoopCallCount -eq 1) { $null } else { $true }
        } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap {}

        $result = Install-Scoop

        $result | Should -BeTrue
        Should -Invoke Invoke-ScoopBootstrap -Times 1
    }

    It 'returns $false when scoop is still missing after bootstrapping' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap {}

        $result = Install-Scoop

        $result | Should -BeFalse
        Should -Invoke Invoke-ScoopBootstrap -Times 1
    }

    It 'does not let output emitted by Invoke-ScoopBootstrap pollute the return value' {
        # Regression guard: a bare (un-Out-Null'd) call to Invoke-ScoopBootstrap
        # would let anything the real remote installer script emits become
        # part of Install-Scoop's own return value. A multi-element array is
        # truthy in PowerShell, so `if (Install-Scoop)` would then pass even
        # though scoop never actually became available — Get-Command is
        # mocked to always return $null here to model exactly that failure.
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap { 'some installer output'; 'more output'; 42 }

        $result = Install-Scoop

        $result | Should -BeOfType ([bool])
        $result | Should -BeFalse
    }

    It 'returns $false and does not throw when the bootstrap itself throws' {
        # A real Invoke-RestMethod get.scoop.sh | Invoke-Expression can throw
        # for reasons outside our control (e.g. a corporate proxy returning
        # an HTML block page instead of the script) — that must degrade to
        # "Scoop isn't available", not crash the entire install run.
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap { throw 'boom' }

        $result = $null
        { $result = Install-Scoop -WarningAction SilentlyContinue } | Should -Not -Throw
        $result | Should -BeFalse
    }

    It 'returns $false immediately without bootstrapping when WINPWSH_FORCE_PKG_MGR is none' {
        # Regression guard: forcing 'none' documents "no package manager,
        # give up" and is used by tests/contributors to force that state
        # safely — it must not silently fall through into a real bootstrap
        # attempt (a live network call) just because scoop isn't actually on
        # PATH in the environment where it's forced.
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'scoop' }
        Mock Invoke-ScoopBootstrap {}
        $env:WINPWSH_FORCE_PKG_MGR = 'none'

        $result = Install-Scoop

        $result | Should -BeFalse
        Should -Invoke Invoke-ScoopBootstrap -Times 0
    }
}

Describe 'Get-ProfileTargetPath' {
    It 'derives both profile paths when running FROM PowerShell 7' {
        $targets = @(Get-ProfileTargetPath -AllHostsProfile 'C:\Users\jo\Documents\PowerShell\profile.ps1')
        $targets | Should -HaveCount 2
        $targets | Should -Contain 'C:\Users\jo\Documents\PowerShell\profile.ps1'
        $targets | Should -Contain 'C:\Users\jo\Documents\WindowsPowerShell\profile.ps1'
    }

    It 'derives both profile paths when running FROM Windows PowerShell 5.1' {
        # Regression guard: the old `-replace '\\PowerShell\\', ...` derivation
        # silently produced only the 5.1 path here (the pattern never matched
        # a path that already said WindowsPowerShell), so PowerShell 7's
        # profile was never wired when installing from 5.1.
        $targets = @(Get-ProfileTargetPath -AllHostsProfile 'C:\Users\jo\Documents\WindowsPowerShell\profile.ps1')
        $targets | Should -HaveCount 2
        $targets | Should -Contain 'C:\Users\jo\Documents\WindowsPowerShell\profile.ps1'
        $targets | Should -Contain 'C:\Users\jo\Documents\PowerShell\profile.ps1'
    }

    It 'does not duplicate the path it was given' {
        $targets = @(Get-ProfileTargetPath -AllHostsProfile 'C:\Users\jo\Documents\PowerShell\profile.ps1')
        ($targets | Where-Object { $_ -eq 'C:\Users\jo\Documents\PowerShell\profile.ps1' }) | Should -HaveCount 1
    }

    It 'keeps the OneDrive-redirected Documents folder of the given path' {
        $targets = @(Get-ProfileTargetPath -AllHostsProfile 'C:\Users\jo\OneDrive\Documents\PowerShell\profile.ps1')
        $targets | Should -Contain 'C:\Users\jo\OneDrive\Documents\WindowsPowerShell\profile.ps1'
    }

    It 'falls back to just the given path when it has no PowerShell folder to swap' {
        $targets = @(Get-ProfileTargetPath -AllHostsProfile '/home/jo/.config/somewhere/profile.ps1')
        $targets | Should -HaveCount 1
        $targets[0] | Should -Be '/home/jo/.config/somewhere/profile.ps1'
    }
}

Describe 'Install-ProfileHook / Test-ProfileHookInstalled' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        $script:profilePath = Join-Path $tempRoot 'profile.ps1'
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'creates the profile file and directory if missing' {
        $nested = Join-Path $tempRoot 'nested\deep\profile.ps1'
        Install-ProfileHook -ProfilePath $nested -RepoRoot $tempRoot -Scenario 'endpoint'
        Test-Path $nested | Should -BeTrue
    }

    It 'writes a managed block referencing base.ps1 and the correct scenario file' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'mgmt-server'
        $content = Get-Content -Path $profilePath -Raw
        $content | Should -Match 'profile[/\\]base\.ps1'
        $content | Should -Match 'profile[/\\]scenario\.mgmt-server\.ps1'
    }

    It 'preserves existing unrelated content in the profile' {
        Set-Content -Path $profilePath -Value "Write-Host 'my custom line'"
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        (Get-Content -Path $profilePath -Raw) | Should -Match ([regex]::Escape("Write-Host 'my custom line'"))
    }

    It 'is idempotent — running twice does not duplicate the managed block' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        $content = Get-Content -Path $profilePath -Raw
        ([regex]::Matches($content, [regex]::Escape('win-pwsh managed block'))).Count | Should -Be 2
    }

    It 'switching scenario updates the referenced scenario file in place' {
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'mgmt-server'
        $content = Get-Content -Path $profilePath -Raw
        $content | Should -Match ([regex]::Escape('scenario.mgmt-server.ps1'))
        $content | Should -Not -Match ([regex]::Escape('scenario.endpoint.ps1'))
    }

    It 'Test-ProfileHookInstalled returns $false before install and $true after' {
        Test-ProfileHookInstalled -ProfilePath $profilePath -Scenario 'endpoint' | Should -BeFalse
        Install-ProfileHook -ProfilePath $profilePath -RepoRoot $tempRoot -Scenario 'endpoint'
        Test-ProfileHookInstalled -ProfilePath $profilePath -Scenario 'endpoint' | Should -BeTrue
    }
}

Describe 'Test-FontInstalled' {
    BeforeEach {
        $script:fontTempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $fontTempRoot | Out-Null
    }

    AfterEach {
        Remove-Item -Path $fontTempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'returns $false when the font directory does not exist' {
        $missing = Join-Path $fontTempRoot 'does-not-exist'
        Test-FontInstalled -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $missing | Should -BeFalse
    }

    It 'returns $false when the font directory exists but has no matching file' {
        Test-FontInstalled -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot | Should -BeFalse
    }

    It 'returns $true when a matching font file is present' {
        New-Item -ItemType File -Path (Join-Path $fontTempRoot 'FiraCodeNerdFont-Regular.ttf') | Out-Null
        Test-FontInstalled -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot | Should -BeTrue
    }

    It 'returns $true when a matching font file is present only in the machine-wide (system) font directory' {
        # Regression guard: an elevated winget install (normal on the
        # mgmt-server scenario, which runs with admin rights) lands fonts in
        # the machine-wide directory instead of the per-user one — the
        # idempotency check must see that too, or every subsequent run would
        # re-attempt an install winget will just reject as already-installed.
        $missingUserDir = Join-Path $fontTempRoot 'no-such-user-dir'
        $systemDir = Join-Path $fontTempRoot 'system-fonts'
        New-Item -ItemType Directory -Path $systemDir | Out-Null
        New-Item -ItemType File -Path (Join-Path $systemDir 'FiraCodeNerdFont-Regular.ttf') | Out-Null

        Test-FontInstalled -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $missingUserDir -SystemFontDirectory $systemDir | Should -BeTrue
    }

    It 'returns $false when neither the user nor the system font directory has a matching file' {
        $systemDir = Join-Path $fontTempRoot 'system-fonts'
        New-Item -ItemType Directory -Path $systemDir | Out-Null

        Test-FontInstalled -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot -SystemFontDirectory $systemDir | Should -BeFalse
    }
}

Describe 'Install-Font' {
    BeforeEach {
        $script:fontTempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $fontTempRoot | Out-Null
    }

    AfterEach {
        Remove-Item -Path $fontTempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'skips installation and returns $true when the font file is already present' {
        New-Item -ItemType File -Path (Join-Path $fontTempRoot 'FiraCodeNerdFont-Regular.ttf') | Out-Null
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }
        Mock Install-Scoop { $true }

        $result = Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
            -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Invoke-ScoopInstall -Times 0
        Should -Invoke Install-Scoop -Times 0
    }

    It 'skips installation and returns $true when the font file is already present machine-wide' {
        $systemDir = Join-Path $fontTempRoot 'system-fonts'
        New-Item -ItemType Directory -Path $systemDir | Out-Null
        New-Item -ItemType File -Path (Join-Path $systemDir 'FiraCodeNerdFont-Regular.ttf') | Out-Null
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }

        $missingUserDir = Join-Path $fontTempRoot 'no-such-user-dir'
        $result = Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
            -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $missingUserDir -SystemFontDirectory $systemDir

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 0
    }

    It 'installs via winget when the font is missing and winget is the package manager' {
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $true }
        Mock Invoke-ScoopInstall { $true }
        Mock Install-Scoop { $true }

        $result = Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
            -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 1 -ParameterFilter { $WingetId -eq 'DEVCOM.FiraCodeNerdFont' }
        Should -Invoke Invoke-ScoopInstall -Times 0
        Should -Invoke Install-Scoop -Times 0
    }

    It 'falls back to Scoop when the winget font install fails, adding the nerd-fonts bucket first' {
        Mock Get-PackageManager { 'winget' }
        Mock Invoke-WingetInstall { $false }
        Mock Install-Scoop { $true }
        Mock Add-ScoopBucket { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
            -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot -ScoopBucket 'nerd-fonts' -WarningAction SilentlyContinue

        $result | Should -BeTrue
        Should -Invoke Add-ScoopBucket -Times 1 -ParameterFilter { $Name -eq 'nerd-fonts' }
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'firacode-nf' }
    }

    It 'installs via Scoop directly when scoop is the package manager, adding the nerd-fonts bucket first' {
        Mock Get-PackageManager { 'scoop' }
        Mock Invoke-WingetInstall { $true }
        Mock Add-ScoopBucket { $true }
        Mock Invoke-ScoopInstall { $true }

        $result = Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
            -FileNamePattern 'FiraCodeNerdFont*.ttf' -FontDirectory $fontTempRoot -ScoopBucket 'nerd-fonts'

        $result | Should -BeTrue
        Should -Invoke Invoke-WingetInstall -Times 0
        Should -Invoke Add-ScoopBucket -Times 1 -ParameterFilter { $Name -eq 'nerd-fonts' }
        Should -Invoke Invoke-ScoopInstall -Times 1 -ParameterFilter { $ScoopName -eq 'firacode-nf' }
    }
}
