# terminal/apply-terminal-settings.ps1 — merges the Velvet scheme + font into
# the live Windows Terminal settings.json, non-destructively.

function Get-WindowsTerminalSettingsPath {
    [CmdletBinding()]
    param()

    if ($env:WINPWSH_WT_SETTINGS_PATH) { return $env:WINPWSH_WT_SETTINGS_PATH }

    $match = Get-ChildItem -Path "$env:LOCALAPPDATA\Packages" -Filter 'Microsoft.WindowsTerminal_*' -Directory -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $match) { return $null }
    return (Join-Path $match.FullName 'LocalState\settings.json')
}

function Merge-TerminalSettings {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)] [string] $SettingsPath,
        [Parameter(Mandatory)] [string] $SnippetPath
    )

    if (-not (Test-Path $SettingsPath)) {
        throw "Windows Terminal settings not found at '$SettingsPath'"
    }

    # Back up ONCE: install-all.ps1/update.ps1 re-run this on every update, so
    # overwriting the backup each time would replace the user's true original
    # settings.json with an already-themed copy after the second run, making
    # the original unrecoverable.
    $backupPath = "$SettingsPath.winpwsh-backup"
    if (-not (Test-Path $backupPath)) {
        Copy-Item -Path $SettingsPath -Destination $backupPath
    }

    $settings = Get-Content -Path $SettingsPath -Raw | ConvertFrom-Json
    $snippet = Get-Content -Path $SnippetPath -Raw | ConvertFrom-Json

    if (-not (Get-Member -InputObject $settings -Name 'schemes' -MemberType NoteProperty)) {
        $settings | Add-Member -MemberType NoteProperty -Name schemes -Value @()
    }
    $schemesList = [System.Collections.Generic.List[object]]::new(@($settings.schemes))
    $existingIndex = -1
    for ($i = 0; $i -lt $schemesList.Count; $i++) {
        if ($schemesList[$i].name -eq $snippet.scheme.name) { $existingIndex = $i; break }
    }
    if ($existingIndex -ge 0) {
        $schemesList[$existingIndex] = $snippet.scheme
    }
    else {
        $schemesList.Add($snippet.scheme)
    }
    $settings.schemes = $schemesList.ToArray()

    if (-not (Get-Member -InputObject $settings.profiles -Name 'defaults' -MemberType NoteProperty)) {
        $settings.profiles | Add-Member -MemberType NoteProperty -Name defaults -Value ([pscustomobject]@{})
    }
    $settings.profiles.defaults | Add-Member -MemberType NoteProperty -Name colorScheme -Value $snippet.scheme.name -Force
    $settings.profiles.defaults | Add-Member -MemberType NoteProperty -Name font -Value $snippet.font -Force

    $settings | ConvertTo-Json -Depth 32 | Set-Content -Path $SettingsPath -NoNewline

    return $backupPath
}
