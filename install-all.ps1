# install-all.ps1 — orchestrates tool installs, module installs, profile
# wiring, and Windows Terminal theming for the chosen scenario.

param(
    [ValidateSet('endpoint', 'mgmt-server')]
    [string] $Scenario,

    [string] $RepoRoot = (Split-Path -Parent $PSCommandPath)
)

. (Join-Path $RepoRoot 'platform.ps1')
. (Join-Path $RepoRoot 'choose-scenario.ps1')
. (Join-Path $RepoRoot 'terminal' 'apply-terminal-settings.ps1')

function Invoke-Install {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $RepoRoot,
        [Parameter(Mandatory)] [ValidateSet('endpoint', 'mgmt-server')] [string] $Scenario
    )

    Set-CurrentScenario -RepoRoot $RepoRoot -Scenario $Scenario

    $commonTools = @(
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

    $profileTargets = [System.Collections.Generic.List[string]]::new()
    $profileTargets.Add($PROFILE.CurrentUserAllHosts)
    $windowsPSProfile = $PROFILE.CurrentUserAllHosts -replace '\\PowerShell\\', '\WindowsPowerShell\'
    if ($windowsPSProfile -ne $PROFILE.CurrentUserAllHosts -and -not $profileTargets.Contains($windowsPSProfile)) {
        $profileTargets.Add($windowsPSProfile)
    }
    foreach ($p in $profileTargets) {
        Install-ProfileHook -ProfilePath $p -RepoRoot $RepoRoot -Scenario $Scenario
    }

    $wtSettingsPath = Get-WindowsTerminalSettingsPath
    if ($wtSettingsPath -and (Test-Path $wtSettingsPath)) {
        Merge-TerminalSettings -SettingsPath $wtSettingsPath -SnippetPath (Join-Path $RepoRoot 'terminal' 'velvet.settings.snippet.json') | Out-Null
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
