# install-all.ps1 — orchestrates tool installs, module installs, profile
# wiring, and Windows Terminal theming for the chosen scenario.

param(
    [ValidateSet('endpoint', 'mgmt-server')]
    [string] $Scenario,

    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

. (Join-Path $RepoRoot 'platform.ps1')
. (Join-Path $RepoRoot 'choose-scenario.ps1')
# NOTE: nested two-argument Join-Path calls only — the 3+ argument form
# (-AdditionalChildPath) is PowerShell 6+ and throws on Windows PowerShell 5.1.
. (Join-Path $RepoRoot (Join-Path 'terminal' 'apply-terminal-settings.ps1'))

function Invoke-Install {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    Set-CurrentScenario -RepoRoot $RepoRoot -Scenario $Scenario

    $commonTools = @(
        @{ Name = 'git';        WingetId = 'Git.Git';                 ScoopName = 'git' }
        @{ Name = 'eza';        WingetId = 'eza-community.eza';       ScoopName = 'eza' }
        @{ Name = 'bat';        WingetId = 'sharkdp.bat';             ScoopName = 'bat' }
        @{ Name = 'fzf';        WingetId = 'junegunn.fzf';            ScoopName = 'fzf' }
        @{ Name = 'zoxide';     WingetId = 'ajeetdsouza.zoxide';      ScoopName = 'zoxide' }
        @{ Name = 'lazygit';    WingetId = 'JesseDuffield.lazygit';   ScoopName = 'lazygit' }
        @{ Name = 'direnv';     WingetId = 'direnv.direnv';           ScoopName = 'direnv' }
        @{ Name = 'atuin';      WingetId = 'ellie.atuin';             ScoopName = 'atuin' }
        @{ Name = 'oh-my-posh'; WingetId = 'JanDeDobbeleer.OhMyPosh'; ScoopName = 'oh-my-posh' }
    )

    foreach ($tool in $commonTools) {
        Write-Host "Installing $($tool.Name)..."
        Install-Tool -Name $tool.Name -WingetId $tool.WingetId -ScoopName $tool.ScoopName | Out-Null
    }

    # FiraCode Nerd Font — required for velvet.settings.snippet.json's "face"
    # and for the powerline/glyph icons baked into velvet.omp.json. Without
    # it, Windows Terminal falls back to a default font and every glyph
    # renders as a tofu box.
    Write-Host 'Installing FiraCode Nerd Font...'
    # firacode-nf lives in Scoop's 'nerd-fonts' bucket, not the default
    # 'main' bucket — ScoopBucket makes Install-Font add it first if the
    # Scoop fallback path is taken.
    Install-Font -Name 'FiraCode Nerd Font' -WingetId 'DEVCOM.FiraCodeNerdFont' -ScoopName 'firacode-nf' `
        -FileNamePattern 'FiraCodeNerdFont*.ttf' -ScoopBucket 'nerd-fonts' | Out-Null

    if ($Scenario -eq 'mgmt-server') {
        Write-Host 'Installing mgmt-server extras...'
        Install-Tool -Name 'btop4win' -WingetId 'aristocratos.btop4win' -ScoopName 'btop4win' | Out-Null
    }

    $modules = @('Terminal-Icons', 'PSFzf', 'posh-git')
    foreach ($m in $modules) {
        if (-not (Get-Module -ListAvailable -Name $m)) {
            Write-Host "Installing PowerShell module $m..."
            Install-Module -Name $m -Scope CurrentUser -Force -AllowClobber
        }
    }

    # Wire BOTH the PowerShell 7 and Windows PowerShell 5.1 profiles, derived
    # independently of which shell is running this installer (see
    # Get-ProfileTargetPath in platform.ps1).
    $profileTargets = @(Get-ProfileTargetPath)
    foreach ($p in $profileTargets) {
        Install-ProfileHook -ProfilePath $p -RepoRoot $RepoRoot -Scenario $Scenario
    }

    $wtSettingsPath = Get-WindowsTerminalSettingsPath
    if ($wtSettingsPath -and (Test-Path $wtSettingsPath)) {
        $snippetPath = Join-Path $RepoRoot (Join-Path 'terminal' 'velvet.settings.snippet.json')
        Merge-TerminalSettings -SettingsPath $wtSettingsPath -SnippetPath $snippetPath | Out-Null
        Write-Host 'Windows Terminal settings updated.'
    }
    else {
        Write-Warning 'Windows Terminal settings.json not found - skipping terminal theme.'
    }

    Write-Host 'Done. Restart your terminal or run: . $PROFILE'
}

if ($MyInvocation.InvocationName -ne '.') {
    if (-not $Scenario) {
        $Scenario = Select-Scenario
    }
    Invoke-Install -RepoRoot $RepoRoot -Scenario $Scenario
}
