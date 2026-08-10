# profile/scenario.mgmt-server.ps1 — admin-capable management server scenario.
# Stubs below are commented out — uncomment and adjust for your org's AD
# domain, jump-host naming, and credential handling before relying on them.

# Import-Module ActiveDirectory

# function Connect-Admin {
#     param([Parameter(Mandatory)] [string] $ComputerName)
#     Enter-PSSession -ComputerName $ComputerName -Credential (Get-Credential)
# }

# function Start-Elevated {
#     Start-Process pwsh -Verb RunAs
# }

function Show-MgmtServerScenario {
    'Scenario: mgmt-server (admin) — uncomment RSAT/AD/PSSession stubs in profile/scenario.mgmt-server.ps1 as needed'
}
