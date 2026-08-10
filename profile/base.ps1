# profile/base.ps1 — shared interactive profile, loaded on every scenario and
# both PowerShell 7 and Windows PowerShell 5.1. Dot-sourced from $PROFILE via
# platform.ps1's Install-ProfileHook.

$script:WinPwshRoot = Split-Path -Parent $PSScriptRoot

# ===========================================================================
# PROMPT — oh-my-posh, velvet theme
# ===========================================================================

if (Get-Command oh-my-posh -ErrorAction SilentlyContinue) {
    $ompTheme = Join-Path $script:WinPwshRoot 'velvet.omp.json'
    if (Test-Path $ompTheme) {
        oh-my-posh init pwsh --config $ompTheme | Invoke-Expression
    }
    else {
        Write-Warning "velvet.omp.json not found at '$ompTheme' — prompt will be plain."
    }
}

# ===========================================================================
# LINE EDITING — vi-mode, cursor shape, colors, history substring search
# ===========================================================================

if (Get-Module -ListAvailable -Name PSReadLine) {
    Set-PSReadLineOption -EditMode Vi
    Set-PSReadLineOption -ViModeIndicator Cursor

    Set-PSReadLineOption -Colors @{
        Command   = "`e[38;2;239;220;249;1m"  # #EFDCF9 bold
        Parameter = "`e[38;2;127;213;234m"    # #7FD5EA
        String    = "`e[38;2;127;213;234m"    # #7FD5EA
        Operator  = "`e[38;2;105;48;122m"     # #69307A
        Variable  = "`e[38;2;239;220;249m"    # #EFDCF9
        Comment   = "`e[38;2;52;25;72m"       # #341948
        Error     = "`e[38;2;105;48;122;4m"   # #69307A underline
    }

    Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
    Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

    $psReadLineModule = Get-Module -ListAvailable -Name PSReadLine | Sort-Object Version -Descending | Select-Object -First 1
    if ($psReadLineModule -and $psReadLineModule.Version -ge [version]'2.2.2' -and
        $PSVersionTable.PSVersion.Major -ge 7) {
        Set-PSReadLineOption -PredictionSource HistoryAndPlugin -PredictionViewStyle ListView
    }
}

# ===========================================================================
# CUSTOM FUNCTIONS
# ===========================================================================

. (Join-Path $script:WinPwshRoot 'profile\functions.ps1')

# ===========================================================================
# MODERN CLI REPLACEMENTS
# ===========================================================================

if (Get-Command eza -ErrorAction SilentlyContinue) {
    Remove-Item -Path Alias:\ls -Force -ErrorAction SilentlyContinue
    function ll { eza -la --icons @args }
    function lt { eza --tree --icons --level=2 @args }
    function ls { eza --icons @args }
}
else {
    if (Get-Module -ListAvailable -Name Terminal-Icons) {
        Import-Module Terminal-Icons
    }
    function ll { Get-ChildItem @args }
    function lt { Get-ChildItem -Recurse -Depth 2 @args }
}

if (Get-Command bat -ErrorAction SilentlyContinue) {
    Remove-Item -Path Alias:\cat -Force -ErrorAction SilentlyContinue
    function cat { bat --paging=never @args }
    function catp { bat @args }
    Set-Alias -Name rawcat -Value Get-Content
    $env:BAT_THEME = 'gruvbox-dark'
}
else {
    Set-Alias -Name catp -Value Get-Content
    Set-Alias -Name rawcat -Value Get-Content
}
