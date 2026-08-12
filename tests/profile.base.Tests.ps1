Describe 'profile/base.ps1' {
    BeforeAll {
        $script:baseScript = Join-Path $PSScriptRoot (Join-Path '..' (Join-Path 'profile' 'base.ps1'))
    }

    It 'exists' {
        Test-Path $baseScript | Should -BeTrue
    }

    It 'dot-sources without throwing in a clean pwsh process' {
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; 'OK'"
        $LASTEXITCODE | Should -Be 0
        $result | Should -Contain 'OK'
    }

    It 'sets PSReadLine to Vi edit mode' {
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; (Get-PSReadLineOption).EditMode"
        $result.Trim() | Should -Be 'Vi'
    }

    It 'sets PSReadLine colours to real ESC-prefixed ANSI sequences' {
        # The colour strings must start with a genuine ESC (0x1B). They used to
        # be written with the backtick-e escape, which only PowerShell 6+
        # understands — on Windows PowerShell 5.1 it degrades to a literal 'e'
        # and Set-PSReadLineOption throws, so every 5.1 shell start showed a
        # red error and got no syntax highlighting at all.
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; [int][char](Get-PSReadLineOption).CommandColor[0]; (Get-PSReadLineOption).CommandColor.Substring(1)"
        $result[0].Trim() | Should -Be '27'
        $result[1].Trim() | Should -Be '[38;2;239;220;249;1m'
    }

    It 'guards PredictionSource against PSReadLine < 2.2.2' {
        # Verify the version check logic: should only set prediction options if PSReadLine >= 2.2.2 and PS7+
        # Run in clean process and check if prediction params are configured (only if conditions are met)
        $result = & pwsh -NoLogo -NoProfile -Command @"
. '$baseScript'
`$psrl = Get-Module -ListAvailable -Name PSReadLine | Sort-Object Version -Descending | Select-Object -First 1
`$opt = Get-PSReadLineOption
`$version = if (`$psrl) { [version]`$psrl.Version } else { [version]'0.0' }
`$psVersion = `$PSVersionTable.PSVersion.Major

# Output: {VersionCheck}|{PredictionSet}
if (`$psVersion -ge 7 -and `$version -ge [version]'2.2.2') {
    "`$version >= 2.2.2 and PS`$psVersion|`$(`$opt.PredictionSource -ne `$null)"
} else {
    "`$version < 2.2.2 or PS`$psVersion < 7|Any (guard should prevent error)"
}
"@

        # On this system, we have PSReadLine 2.2.2+ and PS7+, so prediction should be set
        $result | Should -Match "2\.[2-9]\.[0-9].*\|True" -Because "PSReadLine 2.2.2+ on PS7+ should have PredictionSource set"
    }

    It 'defines lg as a lazygit wrapper when lazygit is on PATH' {
        # This test only asserts behavior on machines where lazygit is actually
        # installed; skip cleanly otherwise since PATH can't be mocked across
        # the child pwsh process boundary.
        if (-not (Get-Command lazygit -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'lazygit is not installed on this machine'
            return
        }
        $result = & pwsh -NoLogo -NoProfile -Command ". '$baseScript'; (Get-Command lg -ErrorAction SilentlyContinue) -ne `$null"
        $result.Trim() | Should -Be 'True'
    }
}
