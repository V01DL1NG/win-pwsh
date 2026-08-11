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
        Mock git {}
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
}
