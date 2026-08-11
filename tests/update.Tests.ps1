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
        # Explicitly reset $LASTEXITCODE to 0 so the mock represents a
        # successful git invocation — update.ps1 checks $LASTEXITCODE after
        # the git pull call and throws on failure, so a stale nonzero value
        # left over from elsewhere in the process would make every test
        # below fail on that check.
        Mock git { $global:LASTEXITCODE = 0 }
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
        Invoke-Update -RepoRoot $tempRoot -WarningVariable warnings -WarningAction SilentlyContinue
        Should -Invoke Invoke-Install -Times 0
        $warnings | Should -Not -BeNullOrEmpty
        $warnings[0] | Should -Match 'No scenario recorded yet'
    }

    It 'loads install-all.ps1 from disk (primary branch) when it exists at RepoRoot after pulling' {
        # git is mocked as a no-op, so nothing is ever really pulled. Simulate
        # a successful real pull by dropping a stub install-all.ps1 at
        # RepoRoot ourselves — this exercises the primary `Test-Path
        # $installAllPath` dot-source branch (not just the Get-Command
        # fallback that the other tests above exercise implicitly, since
        # RepoRoot never actually contains install-all.ps1 in those cases).
        Set-CurrentScenario -RepoRoot $tempRoot -Scenario 'endpoint'
        Set-Content -Path (Join-Path $tempRoot 'install-all.ps1') -Value '# stub install-all.ps1 fixture; intentionally defines nothing so the outer Mock Invoke-Install stays in effect'

        Invoke-Update -RepoRoot $tempRoot

        Should -Invoke Invoke-Install -Times 1
    }

    It 'does not throw CommandNotFoundException when invoked standalone in a clean process' {
        # This test verifies that update.ps1 properly dot-sources choose-scenario.ps1
        # at startup, so that Get-CurrentScenario is available before Invoke-Install
        # is dot-sourced. Running in a clean pwsh process (no pre-loaded dependencies)
        # would have failed before the fix with:
        #   CommandNotFoundException: The term 'Get-CurrentScenario' is not recognized
        $updateScript = Join-Path $PSScriptRoot '..' 'update.ps1'
        $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempDir | Out-Null

        try {
            # Initialize a git repo so git commands work
            & git -C $tempDir init *>$null

            # Invoke in a clean pwsh process without any pre-loaded dependencies
            $result = & pwsh -NoLogo -NoProfile -Command @"
. '$updateScript'
try {
    Invoke-Update -RepoRoot '$tempDir' -WarningAction SilentlyContinue
} catch {
    # Fail only if Get-CurrentScenario is not recognized (the bug we fixed)
    if (`$_.Exception.Message -match 'Get-CurrentScenario.*not recognized|CommandNotFoundException.*Get-CurrentScenario') {
        throw
    }
    # Other errors (git pull failing, missing files, etc) are OK for this test
}
'Success'
"@
            $result | Should -Contain 'Success'
        } finally {
            Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
