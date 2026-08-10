Describe 'profile/base.ps1' {
    BeforeAll {
        $script:baseScript = Join-Path $PSScriptRoot '..' 'profile' 'base.ps1'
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
}
