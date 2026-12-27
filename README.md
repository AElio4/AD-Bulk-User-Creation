# Active Directory Bulk User Creation

This PowerShell script reads a list of 200 new employees and gives each one an Active Directory account, with a consistent username, the right department, and a temporary password they have to change at first logon. It's built in my home lab, and all the people are made up.

<img src="screenshots/01-users-by-department.png" alt="Active Directory users sorted into department OUs" width="500">

## How It Started

I began with Josh Madakor's lab script, which creates users from a plain list of names. It works, but a real help desk gets more than a name. New hires come with a department and a job title, and somebody has to decide what their username is and what happens when it's taken.

So I built my own version around a CSV, learning the PowerShell as I went. I added one piece at a time and ran it before moving on: read the file, build the username, check whether it exists, create one user, then ten, then sort them into departments.

<img src="screenshots/02-building-usernames.png" alt="Early PowerShell code that builds usernames from first and last names" width="600">

Then I ran all 200. The script finished without an error, and I thought I was done.

## The Four Missing People

The count was four short. My usernames are first initial plus last name, and the file had four pairs of people who end up with the same one:

| Got the username | Skipped by the first version | Username |
|---|---|---|
| Lucile Garner | Landon Garner | `lgarner` |
| Ricardo Sims | Rachel Sims | `rsims` |
| Micheal Ortega | Myrtie Ortega | `mortega` |
| Lola Underwood | Luke Underwood | `lunderwood` |

<img src="screenshots/03-usernames-already-taken.png" alt="Script output showing usernames that already exist" width="800">

My duplicate check asked "is this username taken?" when the real question was "does this person already have an account?" When Landon Garner's turn came, the script saw `lgarner`, printed `already exists`, and moved on. It created 196 users and reported no errors. The gap turned up when the project was reviewed and the accounts were compared to the file.

The fixed script checks for the person first. If someone else has the username, the new person gets a number, so Landon became `lgarner2`. In a real company, those four would have been new hires who couldn't log in on their first day.

Here is the finished script run against the same file again. "Skipped" now means the person already has an account, so all 200 are accounted for:

<img src="screenshots/04-all-200-exist.png" alt="Final run: every person in the file already has an account" width="500">

## Making the Script Fail Loudly

Fixing the usernames turned up a second problem. I ran the new version without opening PowerShell as Administrator, so Windows refused with `Access is denied`. That was the right answer from Windows, but right under the error, my script printed `Created`.

<img src="screenshots/05-denied-but-created.png" alt="Access is denied error followed by a false Created message" width="800">

By default, PowerShell can show an error and carry on to the next line, and my next line said it had worked. Now a failure stops that user, prints `FAILED`, and is counted separately. The last line of every run shows created, skipped and failed, so I can compare it to the number of people in the file.

## What It Looks Like to a Security Team

Every new account writes Event ID 4720 to the domain controller's Security log. My import and an attacker creating backdoor accounts leave the same event behind, so I sent those logs to my Wazuh SIEM and [added a rule](detections/wazuh-account-bursts.xml) for it: 10 or more accounts created by the same admin within two minutes.

Then I set it off on purpose by creating 25 test accounts. The first nine came in as low-level records, the tenth raised **a level 10 alert**, and the rest didn't raise another. An analyst gets one alert to look at instead of a pile of them.

<img src="screenshots/06-burst-alert.png" alt="Wazuh level 10 alert for a burst of new accounts" width="800">

A burst that matches an onboarding ticket is a normal Monday. One without a ticket is worth a phone call.

An attacker may only need one account, so I also played the attacker and made one from the command prompt with `net user`. The Windows event told me an account was created. Sysmon told me how, including the exact command.

<img src="screenshots/07-sysmon-net-user.png" alt="Sysmon event showing the exact net user command" width="550">

Wazuh's built-in rule flagged that at level 12, but it labeled the account as a local one (MITRE T1136.001). The command used `/domain`, so it was really a domain account (T1136.002). Vendor rules are a good starting point, and they still need checking.

## What I Learned

* **"No errors" doesn't mean it worked.** Count the results and compare them to what you started with.
* **Make scripts fail loudly.** A clear failure gets fixed the same day. A quiet one waits for someone to notice.
* **Test a check against something you know is there.** An early version had a typo in the attribute name, so it reported existing users as available.
* **Start small.** I tested on one record, then ten, before running all 200. That's how I caught users landing in the wrong OU while it was still easy to fix.
* **A new account in the log isn't always a working account.** When a password fails the domain policy, Windows can still leave a disabled account and a 4720 event behind. On the next run, that person would have counted as "already exists", so the script now removes the account and stops.

## What's Next

* Test the new account cleanup on my domain controller, using a password that breaks the policy. So far it has only been tested in a simulation.
* Match people on an employee ID. The script tells people apart by full name, which works for this file, but a bigger company will have two John Smiths.
* Add department security groups and an offboarding script.
* Alert when someone is added to a privileged group like Domain Admins.

## Under the Hood

Windows Server 2019 domain controller, PowerShell, Sysmon and Wazuh 4.14, in a lab-only domain. All the people are fake.

| File | What it does |
|---|---|
| [`scripts/Import-BulkADUsers.ps1`](scripts/Import-BulkADUsers.ps1) | The final script: CSV import, usernames, department OUs |
| [`scripts/Generate-RandomUsers.ps1`](scripts/Generate-RandomUsers.ps1) | Makes random accounts for testing detections |
| [`scripts/Create-UsersFromNameList.ps1`](scripts/Create-UsersFromNameList.ps1) | A cleaned-up version of the script I started from |
| [`detections/wazuh-account-bursts.xml`](detections/wazuh-account-bursts.xml) | The Wazuh rules |

Every script supports `-WhatIf`, which previews the changes without making them. The temporary password is typed in at run time and never saved, and users have to change it at first logon.

```powershell
.\scripts\Import-BulkADUsers.ps1 -CsvPath .\sample-data\test10.csv -WhatIf
```

To see the four shared usernames for yourself, run [`sample-data/duplicate-names.csv`](sample-data/duplicate-names.csv) in a lab domain without `-WhatIf`. It has the eight names from the table above, with made-up departments and job titles.

---

<sub>I wrote the bulk user script myself with some help from ChatGPT. Claude later added fixes, helped with the Wazuh rules and edited this write-up.<br/>I started from Josh Madakor's <a href="https://github.com/joshmadakor1/AD_PS">AD_PS</a> lab, and the name list and random user scripts are based on it.</sub>
