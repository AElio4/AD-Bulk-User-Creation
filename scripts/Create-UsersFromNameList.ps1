<#
.SYNOPSIS
    Creates AD users from a plain text list of "First Last" names.

.DESCRIPTION
    LAB USE ONLY.

    Changes from the AD_PS lab script this is based on (see Credits in the README):
      - New-ADOrganizationalUnit ran every time and errored if _USERS existed
      - Duplicate usernames (e.g. two "J Smith"s) were not handled
      - Blank lines or single names in names.txt caused errors
      - The password was hardcoded in plain text
      - SamAccountName and UPN were never set explicitly

.EXAMPLE
    .\Create-UsersFromNameList.ps1 -NamesFile .\names.txt -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$NamesFile = ".\names.txt",
    [string]$OUName = "_USERS"
)

Import-Module ActiveDirectory

$Domain    = Get-ADDomain
$OUPath    = "OU=$OUName,$($Domain.DistinguishedName)"
$UPNSuffix = $Domain.DNSRoot

# Create the OU only if it is missing
if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$OUPath'")) {
    if ($PSCmdlet.ShouldProcess($OUPath, "Create OU")) {
        New-ADOrganizationalUnit -Name $OUName -Path $Domain.DistinguishedName -ProtectedFromAccidentalDeletion $false
    }
}

$Password = Read-Host "Temporary password for new users" -AsSecureString

foreach ($Line in Get-Content $NamesFile) {
    $Parts = $Line.Trim() -split '\s+'
    if ($Parts.Count -lt 2) {
        if ($Line.Trim()) { Write-Warning "Skipping '$Line' (needs a first and last name)" }
        continue
    }

    $First = $Parts[0].ToLower()
    $Last  = $Parts[-1].ToLower()

    # first initial + last name, with a number added if already taken
    $BaseName = ($First.Substring(0,1) + $Last) -replace '[^a-z]', ''
    if ($BaseName.Length -gt 18) { $BaseName = $BaseName.Substring(0,18) }
    $Username = $BaseName
    $Number   = 2
    while (Get-ADUser -Filter "SamAccountName -eq '$Username'") {
        $Username = "$BaseName$Number"
        $Number++
    }

    if ($PSCmdlet.ShouldProcess($Username, "Create user")) {
        Write-Host "Creating user: $Username" -BackgroundColor Black -ForegroundColor Cyan
        New-ADUser -Name $Username `
                   -GivenName $First `
                   -Surname $Last `
                   -DisplayName $Username `
                   -SamAccountName $Username `
                   -UserPrincipalName "$Username@$UPNSuffix" `
                   -EmployeeID $Username `
                   -AccountPassword $Password `
                   -ChangePasswordAtLogon $true `
                   -Path $OUPath `
                   -Enabled $true
    }
}
