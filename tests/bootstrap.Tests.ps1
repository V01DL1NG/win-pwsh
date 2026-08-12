BeforeAll {
    # install-all.ps1 (and the files it dot-sources) define Invoke-Install
    # and Select-Scenario as real commands so that Mock below has something
    # to shadow, without requiring a real checkout on disk during tests.
    $script:repoRoot = Join-Path $PSScriptRoot '..'
    . (Join-Path $repoRoot 'platform.ps1')
    . (Join-Path $repoRoot 'choose-scenario.ps1')
    . (Join-Path $repoRoot (Join-Path 'terminal' 'apply-terminal-settings.ps1'))
    . (Join-Path $repoRoot 'install-all.ps1')
    . (Join-Path $repoRoot 'bootstrap.ps1')
    $script:installAllFixture = Join-Path $PSScriptRoot (Join-Path 'fixtures' 'install-all.fixture.ps1')
}

Describe 'Invoke-Bootstrap' {
    BeforeEach {
        $script:tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        # Explicitly reset $LASTEXITCODE to 0 so the mock represents a
        # successful git invocation — bootstrap.ps1 checks $LASTEXITCODE
        # after every git call and throws on failure, so a stale nonzero
        # value left over from elsewhere in the process would make every
        # test below fail on that check.
        Mock git { $global:LASTEXITCODE = 0 }
        Mock Invoke-Install {}
        Mock Select-Scenario { 'endpoint' }
    }

    AfterEach {
        Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'clones the repo when RepoRoot does not exist yet' {
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'clone' }
    }

    It 'pulls instead of cloning when RepoRoot already exists' {
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        New-Item -ItemType Directory -Path (Join-Path $tempRoot '.git') | Out-Null
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke git -Times 1 -ParameterFilter { $args -contains 'pull' }
    }

    It 'invokes the installer after cloning' {
        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot
        Should -Invoke Invoke-Install -Times 1
    }

    It 'runs install-all.ps1 from disk (primary branch) when it exists at RepoRoot after cloning' {
        # git is mocked as a no-op, so nothing is ever really cloned. Simulate
        # a successful real clone by dropping an install-all.ps1 at RepoRoot
        # ourselves — this exercises the primary `Test-Path $installAllPath`
        # branch (not just the Get-Command fallback that the other tests above
        # exercise implicitly, since RepoRoot never actually contains
        # install-all.ps1 in those cases).
        #
        # The fixture carries a REAL param() block, like the real
        # install-all.ps1, so this test would catch a regression back to
        # dot-sourcing (which runs that param block in Invoke-Bootstrap's own
        # scope and clobbers its locals). A comment-only stub could not.
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Copy-Item -Path $installAllFixture -Destination (Join-Path $tempRoot 'install-all.ps1')

        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot

        $receipt = @(Get-Content -Path (Join-Path $tempRoot 'install-all-receipt.txt'))
        $receipt | Should -HaveCount 1 -Because 'install-all.ps1 must run exactly once, with no double invocation'
        # No -Scenario is passed: install-all.ps1 picks the scenario itself
        # when invoked without one, and it must receive the RepoRoot bootstrap
        # cloned into — unchanged by its own parameter defaults.
        $receipt[0] | Should -Be "endpoint|$tempRoot"
        Should -Invoke Invoke-Install -Times 1 -ParameterFilter { $Scenario -eq 'endpoint' }
    }
}
