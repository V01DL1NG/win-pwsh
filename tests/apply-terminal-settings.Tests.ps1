BeforeAll {
    $script:terminalDir = Join-Path (Join-Path $PSScriptRoot '..') 'terminal'
    . (Join-Path $terminalDir 'apply-terminal-settings.ps1')
    $script:snippetPath = Join-Path $terminalDir 'velvet.settings.snippet.json'
}

Describe 'Get-WindowsTerminalSettingsPath' {
    AfterEach { Remove-Item Env:\WINPWSH_WT_SETTINGS_PATH -ErrorAction SilentlyContinue }

    It 'returns the forced override path when set' {
        $env:WINPWSH_WT_SETTINGS_PATH = 'C:\fake\settings.json'
        Get-WindowsTerminalSettingsPath | Should -Be 'C:\fake\settings.json'
    }
}

Describe 'Merge-TerminalSettings' {
    BeforeEach {
        $script:tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ([guid]::NewGuid())
        New-Item -ItemType Directory -Path $tempDir | Out-Null
        $script:settingsPath = Join-Path $tempDir 'settings.json'
        @{
            '$schema' = 'https://aka.ms/terminal-profiles-schema'
            profiles  = @{
                defaults = @{}
                list     = @(@{ name = 'PowerShell'; commandline = 'pwsh.exe' })
            }
            schemes   = @(@{ name = 'Campbell'; background = '#0C0C0C' })
            keybindings = @(@{ command = 'copy'; keys = 'ctrl+c' })
        } | ConvertTo-Json -Depth 10 | Set-Content -Path $settingsPath
    }

    AfterEach {
        Remove-Item -Path $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'backs up the original settings file before writing' {
        $backupPath = Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath
        Test-Path $backupPath | Should -BeTrue
        (Get-Content -Path $backupPath -Raw) | Should -Match 'Campbell'
    }

    It 'adds the Velvet scheme without removing the existing scheme' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        ($result.schemes | Where-Object { $_.name -eq 'Campbell' }) | Should -Not -BeNullOrEmpty
        ($result.schemes | Where-Object { $_.name -eq 'Velvet' }) | Should -Not -BeNullOrEmpty
    }

    It 'sets colorScheme and font on profiles.defaults' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        $result.profiles.defaults.colorScheme | Should -Be 'Velvet'
        $result.profiles.defaults.font.face | Should -Be 'FiraCode Nerd Font'
    }

    It 'preserves unrelated top-level keys like keybindings and profiles.list' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        $result.keybindings[0].command | Should -Be 'copy'
        $result.profiles.list[0].name | Should -Be 'PowerShell'
    }

    It 'keeps the ORIGINAL settings in the backup when run more than once' {
        # Regression guard: the backup used to be rewritten on every run, so
        # after the second run (install-all.ps1/update.ps1 re-run this every
        # time) the "backup" held the already-themed file and the user's true
        # original settings.json was gone for good.
        $original = Get-Content -Path $settingsPath -Raw

        $backupPath = Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null

        (Get-Content -Path $backupPath -Raw) | Should -Be $original
        (Get-Content -Path $backupPath -Raw) | Should -Not -Match 'Velvet'
    }

    It 'is idempotent — running twice does not duplicate the Velvet scheme' {
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        Merge-TerminalSettings -SettingsPath $settingsPath -SnippetPath $snippetPath | Out-Null
        $result = Get-Content -Path $settingsPath -Raw | ConvertFrom-Json
        ($result.schemes | Where-Object { $_.name -eq 'Velvet' }).Count | Should -Be 1
    }

    It 'throws when the settings file does not exist' {
        { Merge-TerminalSettings -SettingsPath (Join-Path $tempDir 'missing.json') -SnippetPath $snippetPath } | Should -Throw
    }
}
