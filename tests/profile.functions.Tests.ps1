BeforeAll {
    . (Join-Path $PSScriptRoot (Join-Path '..' (Join-Path 'profile' 'functions.ps1')))
    # Ensure copy alias is removed in test scope (Pester may restore it)
    Remove-Item -Path Alias:\copy -Force -ErrorAction SilentlyContinue
}

Describe 'meminfo' {
    It 'formats used/total/percentage from Get-CimInstance' {
        if (-not (Get-Command Get-CimInstance -ErrorAction SilentlyContinue)) {
            Set-ItResult -Skipped -Because 'Get-CimInstance requires the Windows-only CimCmdlets module'
            return
        }
        Mock Get-CimInstance {
            [pscustomobject]@{
                TotalVisibleMemorySize = 16777216   # 16 GB in KB
                FreePhysicalMemory     = 8388608    # 8 GB in KB
            }
        }
        meminfo | Should -Be 'memory: 8192mb / 16384mb (50%)'
    }
}

Describe 'whatsmyip' {
    It 'returns the trimmed result of Invoke-RestMethod' {
        Mock Invoke-RestMethod { "1.2.3.4`n" }
        whatsmyip | Should -Be '1.2.3.4'
    }
}

Describe 'copy' {
    It 'joins piped lines and sends them to Set-Clipboard' {
        Mock Set-Clipboard {}
        # Remove copy alias to ensure function is called (not Copy-Item alias)
        Remove-Item -Path Alias:\copy -Force -ErrorAction SilentlyContinue
        'line1', 'line2' | copy
        Should -Invoke Set-Clipboard -Times 1 -ParameterFilter { $Value -eq "line1`nline2" -or $args[0] -eq "line1`nline2" }
    }
}

Describe 'top' {
    It 'uses Get-Process fallback when btop4win is not available' {
        Mock Get-Command { $null } -ParameterFilter { $Name -eq 'btop4win' }
        Mock Get-Process { @([pscustomobject]@{ Name = 'test'; CPU = 1.0; WorkingSet = 100; Id = 1 }) }
        $result = top
        Should -Invoke Get-Process -Times 1
        $result[0].Name | Should -Be 'test'
    }
}
