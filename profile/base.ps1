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

    # $esc is built with [char]27 rather than the `e escape sequence: `e is
    # only recognised by PowerShell 6+, and on Windows PowerShell 5.1 it
    # degrades to a literal 'e', producing invalid colour strings that make
    # Set-PSReadLineOption throw on every shell start. [char]27 behaves
    # identically on both, so 5.1 gets the colours too.
    $esc = [char]27
    Set-PSReadLineOption -Colors @{
        Command   = "$esc[38;2;239;220;249;1m"  # #EFDCF9 bold
        Parameter = "$esc[38;2;127;213;234m"    # #7FD5EA
        String    = "$esc[38;2;127;213;234m"    # #7FD5EA
        Operator  = "$esc[38;2;105;48;122m"     # #69307A
        Variable  = "$esc[38;2;239;220;249m"    # #EFDCF9
        Comment   = "$esc[38;2;52;25;72m"       # #341948
        Error     = "$esc[38;2;105;48;122;4m"   # #69307A underline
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

# ===========================================================================
# FUZZY FIND (PSFzf)
# ===========================================================================

if (Get-Module -ListAvailable -Name PSFzf) {
    Import-Module PSFzf
    Set-PsFzfOption -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordReverseHistory 'Ctrl+r'
    Set-PsFzfOption -TabExpansion

    $env:FZF_DEFAULT_OPTS = @(
        '--height=40% --layout=reverse --border=rounded'
        '--color=bg+:#341948,bg:#0E050F,spinner:#69307A,hl:#EFDCF9'
        '--color=fg:#EFDCF9,header:#4c1f5e,info:#69307A,pointer:#EFDCF9'
        '--color=marker:#69307A,fg+:#EFDCF9,prompt:#69307A,hl+:#EFDCF9'
        '--preview-window=right:50%:wrap'
    ) -join ' '
}

# ===========================================================================
# SMART CD (zoxide)
# ===========================================================================

if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (zoxide init powershell | Out-String) })
}

# ===========================================================================
# HISTORY (atuin)
# ===========================================================================

if (Get-Command atuin -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (atuin init powershell | Out-String) })
}

# ===========================================================================
# DIRENV
# ===========================================================================

if (Get-Command direnv -ErrorAction SilentlyContinue) {
    Invoke-Expression (& { (direnv hook pwsh | Out-String) })
}

# ===========================================================================
# GIT TOOLING
# ===========================================================================

if (Get-Module -ListAvailable -Name posh-git) {
    Import-Module posh-git
    $GitPromptSettings.EnablePromptStatus = $false  # oh-my-posh owns the prompt
}

if (Get-Command lazygit -ErrorAction SilentlyContinue) {
    function lg { & lazygit @args }
}

# ===========================================================================
# LOCAL OVERRIDES (untracked, machine-specific)
# ===========================================================================

$localOverrides = Join-Path $script:WinPwshRoot 'profile\local.ps1'
if (Test-Path $localOverrides) {
    . $localOverrides
}
