Describe 'profile/scenario.endpoint.ps1' {
    BeforeAll { $script:endpointScript = Join-Path $PSScriptRoot (Join-Path '..' (Join-Path 'profile' 'scenario.endpoint.ps1')) }

    It 'exists and dot-sources without throwing' {
        Test-Path $endpointScript | Should -BeTrue
        { . $endpointScript } | Should -Not -Throw
    }

    It 'defines Show-EndpointScenario' {
        . $endpointScript
        Show-EndpointScenario | Should -Match 'endpoint'
    }
}

Describe 'profile/scenario.mgmt-server.ps1' {
    BeforeAll { $script:mgmtScript = Join-Path $PSScriptRoot (Join-Path '..' (Join-Path 'profile' 'scenario.mgmt-server.ps1')) }

    It 'exists and dot-sources without throwing' {
        Test-Path $mgmtScript | Should -BeTrue
        { . $mgmtScript } | Should -Not -Throw
    }

    It 'defines Show-MgmtServerScenario' {
        . $mgmtScript
        Show-MgmtServerScenario | Should -Match 'mgmt-server'
    }
}
