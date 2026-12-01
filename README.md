# Active Directory Bulk User Creation

## Project Overview

This project documents building a PowerShell script that creates Active Directory users in bulk from a CSV file. Each user gets a consistent username and UPN, is checked against existing accounts to avoid duplicates, and is placed in an Organizational Unit that matches their department. The final script was tested with 200 users across five department OUs. Revisiting the project later, I found the original run had silently skipped four people, fixed the script, and traced the account creation in the domain controller's Security log.

I started from a well-known lab script that creates users from a plain list of names, then built my own version step by step to handle the things a real help desk or sysadmin would care about: naming standards, duplicates, departments, and forcing a password change at first logon.

## Goals

* Generate realistic test user data
* Build a username and UPN standard (first initial + last name)
* Check for existing accounts before creating new ones
* Place users in department OUs automatically
* Validate results in PowerShell and Active Directory Users and Computers (ADUC)
* Document the troubleshooting along the way
* Trace account creation in the Security event log

## Lab Environment

* Windows Server 2019 Domain Controller (`mydomain.com`)
* Active Directory Domain Services
* PowerShell ISE with the ActiveDirectory module
* Online test data generator for the CSV
* Part of a wider home lab with Pi-hole and OPNsense

## Skills Demonstrated

* Active Directory administration
* Organizational Unit design
* PowerShell scripting and automation
* CSV data handling
* Identity and account lifecycle basics
* Troubleshooting and validation
* Windows Security event log analysis (Event ID 4720)

---

## Final Result

200 users created from a CSV and sorted into IT, Human Resources, Accounting, Sales, and Operations OUs.

<img src="screenshots/12-200-users-it.png" width="500"> <img src="screenshots/13-200-users-accounting.png" width="500">

---

## Starting Point

The domain already had `_ADMINS` and `_USERS` OUs from an earlier lab run that created users from a list of names.

<img src="screenshots/01-starting-ous.png" width="700">

---

## Building the Test Data

I generated fake employee records with department, job title, and company columns, then trimmed them into a clean 10 user test set before scaling up.

<img src="screenshots/02-generating-test-data.png" width="800">

<img src="screenshots/03-finalized-csv.png" width="800">

---

## Building the Script Step by Step

### Usernames

The first pass produced mixed case usernames, so I added `.ToLower()` for a consistent standard.

<img src="screenshots/04-building-usernames.png" width="600">

### Usernames and UPNs

<img src="screenshots/05-username-and-upn.png" width="650">

### Checking for Existing Accounts

Before automating account creation I tested how `Get-ADUser` responds when an account does and does not exist. No output means the username is free.

<img src="screenshots/06-existing-user-check.png" width="650">

### First Run on a Single User

I tested account creation on only the first CSV row (`$ADUsers[0]`) before running the full list.

<img src="screenshots/07-first-single-user-run.png" width="750">

<img src="screenshots/08-verify-created-user.png" width="750">

---

## Problems Encountered

### 1. A typo that hid duplicates

The duplicate check used `SameAccountName` instead of `SamAccountName`. Instead of failing loudly, the check returned nothing, so the script reported an existing user as "available" and `New-ADUser` then failed.

<img src="screenshots/troubleshooting/01-samaccountname-typo.png" width="700">

<img src="screenshots/troubleshooting/02-typo-says-available-then-fails.png" width="800">

After fixing the attribute name, the script correctly skipped the existing account and created the rest.

<img src="screenshots/09-duplicate-check-working.png" width="650">

### 2. Property name typo during verification

`UserPricipalName` caused `Get-ADUser` to reject the query. Correcting it to `UserPrincipalName` returned the expected properties.

<img src="screenshots/troubleshooting/03-upn-property-typo.png" width="800">

### 3. Users not landing in their department OU

I created the department OUs and added a `switch` statement to pick the OU, but placed it above the loop, where `$Department` had no value yet, and `$OU` was reset afterward. Every user went to the parent `_USERS` OU. Moving the `switch` inside the loop fixed it.

<img src="screenshots/troubleshooting/04-switch-outside-loop.png" width="800">

<img src="screenshots/troubleshooting/05-users-landed-in-parent-ou.png" width="550">

### 4. Four people silently never created

When reviewing the project later, I found that the 200 user CSV contained four pairs of people who produce the same username:

| First person (created) | Second person (skipped) | Username |
|---|---|---|
| Lucile Garner | Landon Garner | `lgarner` |
| Ricardo Sims | Rachel Sims | `rsims` |
| Micheal Ortega | Myrtie Ortega | `mortega` |
| Lola Underwood | Luke Underwood | `lunderwood` |

My duplicate check could not tell "this person already exists" apart from "a different person already has this username", so it printed `already exists` and moved on. The run created 196 users, not 200, with no error. In a real company, that would be four new hires with no account on their first day.

<img src="screenshots/troubleshooting/06-four-users-never-created.png" width="800">

The final script now skips a person only if that same person already exists, and gives a different person a numbered username (`lgarner2`). This also makes it safe to re-run the same CSV.

---

## Resolution

With the `switch` inside the loop, each user was routed to the correct OU and existing accounts were skipped.

<img src="screenshots/10-department-ous-created.png" width="650">

<img src="screenshots/11-department-routing-output.png" width="800">

---

## Revisiting the Project: Fixing the Silent Failure

I rewrote the script so it can tell "this person already exists" apart from "someone else has this username", then re-ran it against the same 200 user CSV.

### Preview with -WhatIf

`-WhatIf` shows what would happen without changing anything. 196 existing users were skipped and the four missing people were planned with numbered usernames.

<img src="screenshots/fixed-script/01-whatif-preview.png" width="800">

### 5. "Access is denied" on the real run

The first real run failed with `Access is denied` because PowerShell was not running as Administrator. On a domain controller, User Account Control strips admin rights from a normal window, even for a Domain Admin.

Worse, the script still printed `Created` for each user. `New-ADUser` errors don't stop a script by default, so it carried on as if everything had worked: the same kind of silent failure as Problem 4, this time in the new code. The final script uses `-ErrorAction Stop` with `try/catch`, so a failure prints a red `FAILED` line and is counted separately (`Created / Skipped / Failed`).

<img src="screenshots/troubleshooting/07-access-denied-but-reported-created.png" width="800">

### Successful run as Administrator

Run from an elevated window, all four users were created in their department OUs. (This run used the version before the `try/catch` fix, so its summary line has no `Failed` count.)

<img src="screenshots/fixed-script/02-real-run-as-admin.png" width="800">

<img src="screenshots/fixed-script/03-four-users-verified.png" width="800">

### Final check

A final `-WhatIf` run of the finished script confirms all 200 people from the CSV now exist, and that re-running the same file is safe.

<img src="screenshots/fixed-script/05-final-rerun-all-200-exist.png" width="500">

---

## Security Perspective: What Account Creation Looks Like in the Logs

Every new account writes **Event ID 4720 (A user account was created)** to the domain controller's Security log. This is the event a SOC analyst or SIEM rule watches for, because an attacker creating a backdoor account produces the same event.

<img src="screenshots/fixed-script/04-event-4720-user-created.png" width="700">

Things I noticed in the event:

* **The account starts disabled** (`Account Disabled`, UAC `0x11`). `New-ADUser` creates the object first, then sets the password and enables it, which generates follow-up events (4722 account enabled, 4724 password reset, 4738 account changed). One script command produces a chain of events, not just one.
* **`Password Last Set: <never>`** at creation time, then set immediately after.
* **The event timestamp did not match my local time.** The VM's time zone differs from my host's. When logs are forwarded to a SIEM, mismatched clocks and time zones make it hard to correlate events across systems.

Creating 200 accounts in a few minutes produces a burst of 4720 events from one admin account. In a real environment, that pattern is worth alerting on if it is not tied to an onboarding ticket.

---

## Scripts

| Script | Purpose |
|---|---|
| [`Import-BulkADUsers.ps1`](scripts/Import-BulkADUsers.ps1) | My final script: CSV import, duplicate handling, department OUs |
| [`Create-UsersFromNameList.ps1`](scripts/Create-UsersFromNameList.ps1) | Cleaned up version of the starting script (names.txt) |
| [`Generate-RandomUsers.ps1`](scripts/Generate-RandomUsers.ps1) | Creates random test accounts for lab noise |

All three support `-WhatIf` so you can preview changes before anything is created.

```powershell
.\Import-BulkADUsers.ps1 -CsvPath .\sample-data\test10.csv -WhatIf
```

---

## Security Notes

* **Lab use only.** These scripts are built for an isolated lab domain.
* **No passwords in the scripts.** The temporary password is entered at run time with `Read-Host -AsSecureString`, so it is never saved in the file or in Git history.
* **Users must change the password at first logon** (`-ChangePasswordAtLogon $true`). The earlier name list scripts used `-PasswordNeverExpires`, which I removed.
* **Least privilege.** Run as an account that only has rights to create users in the target OUs, not a Domain Admin, where possible.
* **All data is fake.** The CSV was generated; no real people are in it.

---

## Lessons Learned

* Test on one record before running a whole list.
* "No errors" is not the same as "everything worked". Count the results and compare them to the input.
* A typo in an AD filter can fail silently instead of throwing an error, so verify that checks actually work against a known existing account.
* Variable scope matters: logic that depends on each row has to live inside the loop.
* Verify in both PowerShell and ADUC.
* Run AD admin scripts from an elevated window, and make scripts fail loudly (`-ErrorAction Stop`).
* Every admin action leaves a trail in the Security log. Knowing what normal looks like is what makes abnormal stand out.
* Plan the OU structure before creating users.

## Next Steps

* Add users to department security groups
* Export a log of created accounts to CSV
* Disable and offboard users from a CSV
* Forward the DC's Security log to Wazuh and build an alert for bursts of 4720 events
* Use these accounts as test identities for logon and password spray detection

## Credits

The original name list and random user scripts are based on Josh Madakor's [AD_PS](https://github.com/joshmadakor1/AD_PS) lab. I used AI assistance (ChatGPT, Claude) to learn PowerShell syntax and review the scripts; the lab build, testing, and troubleshooting are my own.
