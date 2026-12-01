<#
.SYNOPSIS
    Creates a set number of AD users with random made-up names.

.DESCRIPTION
    LAB USE ONLY. Fills a lab domain with test accounts (for example, to have
    "noise" to search through in Wazuh or Splunk later).

    Fixes from the original version:
      - $fisrtName typo meant GivenName was always empty
      - Get-Random -Maximum is exclusive, so "Count - 1" skipped the last letter
      - Loop started at 1 with -lt, so it made one account fewer than asked
      - The target OU was never created
      - Duplicate usernames were not handled
      - The password was hardcoded in plain text

.EXAMPLE
    .\Generate-RandomUsers.ps1 -Count 100 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [int]$Count = 100,
    [string]$OUName = "_EMPLOYEES"
)

Import-Module ActiveDirectory

$Domain    = Get-ADDomain
$OUPath    = "OU=$OUName,$($Domain.DistinguishedName)"
$UPNSuffix = $Domain.DNSRoot

# Create the OU only if it is missing
if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$OUPath'")) {
    if ($PSCmdlet.ShouldProcess($OUPath, "Create OU")) {
        New-ADOrganizationalUnit -Name $OUName -Path $Domain.DistinguishedName
    }
}

$Password = Read-Host "Temporary password for new users" -AsSecureString

function New-RandomName {
    $consonants = @('b','c','d','f','g','h','j','k','l','m','n','p','q','r','s','t','v','w','x','z')
    $vowels     = @('a','e','i','o','u','y')
    $nameLength = Get-Random -Minimum 3 -Maximum 7   # 3 to 6 letters
    $name = ""

    for ($i = 0; $i -lt $nameLength; $i++) {
        if ($i % 2 -eq 0) {
            $name += $consonants[(Get-Random -Maximum $consonants.Count)]
        }
        else {
            $name += $vowels[(Get-Random -Maximum $vowels.Count)]
        }
    }
    return $name
}

$Created = 0
while ($Created -lt $Count) {
    $FirstName = New-RandomName
    $LastName  = New-RandomName
    $Username  = "$FirstName.$LastName"

    # Random names can repeat, so pick a new one if this is already taken
    if (Get-ADUser -Filter "SamAccountName -eq '$Username'") {
        continue
    }

    if ($PSCmdlet.ShouldProcess($Username, "Create user")) {
        Write-Host "Creating user: $Username" -BackgroundColor Black -ForegroundColor Cyan
        New-ADUser -Name $Username `
                   -GivenName $FirstName `
                   -Surname $LastName `
                   -DisplayName $Username `
                   -SamAccountName $Username `
                   -UserPrincipalName "$Username@$UPNSuffix" `
                   -EmployeeID $Username `
                   -AccountPassword $Password `
                   -ChangePasswordAtLogon $true `
                   -Path $OUPath `
                   -Enabled $true
    }
    $Created++
}

Write-Host "Done. Created $Created users in $OUPath"
