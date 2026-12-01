<#
.SYNOPSIS
    Creates Active Directory users in bulk from a CSV file and places each user
    in an OU that matches their department.

.DESCRIPTION
    LAB USE ONLY. Built for a home lab domain, not for production.

    For each row in the CSV the script:
      1. Builds a username (first initial + last name, lowercase)
      2. Skips people who already exist, and adds a number to the username
         when a different person already has it (lgarner -> lgarner2)
      3. Picks the department OU (IT, Human Resources, Accounting, Sales, Operations)
      4. Creates the user with a temporary password they must change at first logon

    Expected CSV columns: first, last, department, job title, company

.EXAMPLE
    .\Import-BulkADUsers.ps1 -CsvPath C:\ad_data\test200.csv -WhatIf
    Shows what would be created without changing anything.

.EXAMPLE
    .\Import-BulkADUsers.ps1 -CsvPath C:\ad_data\test200.csv
    Prompts for the temporary password, then creates the users.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$CsvPath,

    # Parent OU that holds the department OUs
    [string]$ParentOU = "_USERS"
)

Import-Module ActiveDirectory

# Read domain info from AD instead of hardcoding "mydomain.com"
$Domain    = Get-ADDomain
$DomainDN  = $Domain.DistinguishedName      # e.g. DC=mydomain,DC=com
$UPNSuffix = $Domain.DNSRoot                # e.g. mydomain.com
$ParentDN  = "OU=$ParentOU,$DomainDN"

# Ask for the temporary password at run time so it never lives in the script
$Password = Read-Host "Temporary password for new users" -AsSecureString

# Department name in the CSV -> OU name in AD
$DepartmentOUs = @{
    "IT"              = "IT"
    "Human Resources" = "Human Resources"
    "Accounting"      = "Accounting"
    "Sales"           = "Sales"
    "Operations"      = "Operations"
}

# --- Make sure the parent OU and department OUs exist before creating users ---
$OUsToCheck = @(@{ Name = $ParentOU; Path = $DomainDN })
foreach ($OUName in $DepartmentOUs.Values) {
    $OUsToCheck += @{ Name = $OUName; Path = $ParentDN }
}

foreach ($Item in $OUsToCheck) {
    $DN = "OU=$($Item.Name),$($Item.Path)"
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$DN'")) {
        if ($PSCmdlet.ShouldProcess($DN, "Create OU")) {
            New-ADOrganizationalUnit -Name $Item.Name -Path $Item.Path
            Write-Host "Created OU: $DN" -ForegroundColor Yellow
        }
    }
}

$ADUsers = Import-Csv $CsvPath
$Created = 0
$Skipped = 0
$Failed  = 0

foreach ($User in $ADUsers) {
    $Firstname  = "$($User.first)".Trim()
    $Lastname   = "$($User.last)".Trim()
    $Department = "$($User.department)".Trim()
    $JobTitle   = $User.'job title'
    $Company    = $User.company

    if (-not $Firstname -or -not $Lastname) {
        Write-Warning "Skipping a row with a missing first or last name"
        $Skipped++
        continue
    }

    # Pick the OU for this user's department (unknown departments go to the parent OU)
    if ($DepartmentOUs.ContainsKey($Department)) {
        $OU = "OU=$($DepartmentOUs[$Department]),$ParentDN"
    }
    else {
        $OU = $ParentDN
    }

    # Skip people who were already created (for example, on an earlier run).
    # This matches on the full name, so re-running the same CSV is safe.
    $DisplayName = "$Firstname $Lastname"
    $SafeName    = $DisplayName -replace "'", "''"
    if (Get-ADUser -Filter "Name -eq '$SafeName'") {
        Write-Host "$DisplayName already exists, skipping" -ForegroundColor DarkGray
        $Skipped++
        continue
    }

    # Build the username: first initial + last name, letters only, lowercase.
    # sAMAccountName has a 20 character limit, so leave room for a number.
    $BaseName = ($Firstname.Substring(0,1) + $Lastname).ToLower() -replace '[^a-z]', ''
    if ($BaseName.Length -gt 18) { $BaseName = $BaseName.Substring(0,18) }

    # A different person may already have this username
    # (Lucile Garner and Landon Garner are both "lgarner"), so add a number.
    $Username = $BaseName
    $Number   = 2
    while (Get-ADUser -Filter "SamAccountName -eq '$Username'") {
        $Username = "$BaseName$Number"
        $Number++
    }
    if ($Username -ne $BaseName) {
        Write-Host "$BaseName is taken by someone else, using $Username for $DisplayName" -ForegroundColor Yellow
    }

    $UPN = "$Username@$UPNSuffix"

    if ($PSCmdlet.ShouldProcess("$UPN in $OU", "Create user")) {
        # -ErrorAction Stop makes a failure jump to "catch" instead of
        # printing red text and carrying on as if it worked
        try {
            New-ADUser -Name $DisplayName `
                       -GivenName $Firstname `
                       -Surname $Lastname `
                       -DisplayName $DisplayName `
                       -SamAccountName $Username `
                       -UserPrincipalName $UPN `
                       -Path $OU `
                       -AccountPassword $Password `
                       -ChangePasswordAtLogon $true `
                       -Enabled $true `
                       -Department $Department `
                       -Title $JobTitle `
                       -Company $Company `
                       -ErrorAction Stop

            Write-Host "Created $DisplayName -> $UPN -> $OU" -ForegroundColor Cyan
            $Created++
        }
        catch {
            Write-Host "FAILED  $DisplayName ($UPN): $($_.Exception.Message)" -ForegroundColor Red
            $Failed++
        }
    }
}

Write-Host "------------------------------------------------"
Write-Host "Done. Created: $Created  Skipped: $Skipped  Failed: $Failed"
