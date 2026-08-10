# profile/functions.ps1 — custom functions, kept in their own file so they can
# be dot-sourced directly by tests without pulling in oh-my-posh/PSReadLine
# side effects from base.ps1.

# Remove the 'copy' alias (Copy-Item) so our custom copy function can be used
Remove-Item -Path Alias:\copy -Force -ErrorAction SilentlyContinue

function meminfo {
    [CmdletBinding()]
    param()

    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $totalMB = [math]::Round($os.TotalVisibleMemorySize / 1KB)
    $freeMB = [math]::Round($os.FreePhysicalMemory / 1KB)
    $usedMB = $totalMB - $freeMB
    $pct = [math]::Round(($usedMB / $totalMB) * 100)
    "memory: {0}mb / {1}mb ({2}%)" -f $usedMB, $totalMB, $pct
}

function whatsmyip {
    [CmdletBinding()]
    param()

    (Invoke-RestMethod -Uri 'http://ifconfig.me/ip').ToString().Trim()
}

function copy {
    [CmdletBinding()]
    param([Parameter(ValueFromPipeline)] [string] $InputObject)

    begin { $lines = [System.Collections.Generic.List[string]]::new() }
    process { $lines.Add($InputObject) }
    end { ($lines -join "`n") | Set-Clipboard }
}

function top {
    [CmdletBinding()]
    param()

    if (Get-Command btop4win -ErrorAction SilentlyContinue) {
        & btop4win
    }
    else {
        Get-Process | Sort-Object CPU -Descending | Select-Object -First 20 Name, CPU, WorkingSet, Id
    }
}
