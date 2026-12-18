# CareLoop demo script (3 minutes)

A walkthrough of the scratch org `careloop-dev` with synthetic data. Before starting, run the setup in the README ("Run it yourself") and open the CareLoop app. Times are a guide.

Say first: "CareLoop is a demo with a fictional lending program and synthetic people. It is not safety advice. Every recall links to the official Government of Canada notice."

## 0:00 to 0:30: the problem

- Open **Item Search**. Search for "rollator".
- Say: "Staff lend wheelchairs, walkers and bath seats. When one of those products is recalled, the program needs to know which items are out with borrowers, and someone needs to call them."
- Reserve one Available item for a borrower. Point out that two staff members reserving the same item at once cannot both win: the service locks the row, and a script proved it with 250 parallel requests.

## 0:30 to 1:45: the safety loop

- Open **Recall Review**. Say: "These notices are real Health Canada data. A small relay service, run on my machine, turned the 16 MB feed into small pages, because Apex cannot download and parse it. The relay is not hosted yet, so the demo loads a saved copy of its output."
- Click **Review** on the Medline Bariatric Rollator match. Read the "Why it was suggested" list: each line is a point of the score.
- Click **Open the official notice** to show the source.
- Paste a serial number from the seed data into **Serial numbers from the official notice** and click **Check serial numbers**.
- Point out that **Confirm** stays disabled until there are review notes and the "I opened the official notice" box is ticked. Say: "Nothing is put on hold from a text match alone."
- Optional, if the org can be changed: confirm, then open **Equipment Items** to show the items on Safety Hold and the follow-up task for the borrower. Otherwise, reject one of the score 40 matches instead.

## 1:45 to 2:30: checkout migration

- Open **Checkout**. With the pilot permission set assigned, this is the Lightning Web Component.
- Say: "The old Visualforce page and the new component call the same Apex service. Rollout is a permission set; rollback is removing one assignment, with no deployment."
- Click **Agreement (PDF)** on a loan to show the printable agreement, which deliberately stays Visualforce.

## 2:30 to 3:00: when things go wrong

- Open **Integration Logs**, list view **Needs Attention**.
- Point at the Recall sync rows: "The first real run retried a missing credential three times. That should never be retried, so it now stops after one attempt with category Configuration. That fix and its test are in runbook entry RB-007."
- Point at the drill row (labelled DRILL): a deliberate flow fault, logged in the same list.
- Close with: "Tests: Apex, Jest and relay tests run in GitHub Actions on every pull request, with the Apex tests in a new scratch org; the README lists every number with the command that produced it."
