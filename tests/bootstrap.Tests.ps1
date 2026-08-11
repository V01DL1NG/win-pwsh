BeforeAll {
    # install-all.ps1 (and the files it dot-sources) define Invoke-Install
    # and Select-Scenario as real commands so that Mock below has something
    # to shadow, without requiring a real checkout on disk during tests.
    . (Join-Path $PSScriptRoot '..' 'platform.ps1')
    . (Join-Path $PSScriptRoot '..' 'choose-scenario.ps1')
    . (Join-Path $PSScriptRoot '..' 'terminal' 'apply-terminal-settings.ps1')
    . (Join-Path $PSScriptRoot '..' 'install-all.ps1')
    . (Join-Path $PSScriptRoot '..' 'bootstrap.ps1')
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

    It 'loads install-all.ps1 from disk (primary branch) when it exists at RepoRoot after cloning' {
        # git is mocked as a no-op, so nothing is ever really cloned. Simulate
        # a successful real clone by dropping a stub install-all.ps1 at
        # RepoRoot ourselves — this exercises the primary `Test-Path
        # $installAllPath` dot-source branch (not just the Get-Command
        # fallback that the other tests above exercise implicitly, since
        # RepoRoot never actually contains install-all.ps1 in those cases).
        New-Item -ItemType Directory -Path $tempRoot | Out-Null
        Set-Content -Path (Join-Path $tempRoot 'install-all.ps1') -Value '# stub install-all.ps1 fixture; intentionally defines nothing so the outer Mock Invoke-Install stays in effect'

        Invoke-Bootstrap -RepoUrl 'https://example.invalid/win-pwsh.git' -RepoRoot $tempRoot

        Should -Invoke Invoke-Install -Times 1
    }
}
