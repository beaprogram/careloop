# CareLoop

[![CI](https://github.com/beaprogram/careloop/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/beaprogram/careloop/actions/workflows/ci.yml)

A Salesforce equipment-lending app that turns Government of Canada recall data into reviewed, trackable safety actions.

> **Demo project.** CareLoop is a personal learning and portfolio project. It runs a fictional community lending program and uses synthetic data only. It is not a source of safety advice. For any product recall, always read the official notice from the Government of Canada.
>
> CareLoop is not affiliated with, endorsed by or sponsored by Salesforce, the Canadian Red Cross or any government.

## Results at a glance

The latest numbers. Every number, with the command behind it, is in [docs/results.md](docs/results.md), including the CI runs that failed or passed falsely.

| What                   | Latest result                                                                                         | Where it was measured                                                                                                 |
| ---------------------- | ----------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| Apex tests             | 112 of 112 expected test methods ran and passed, plus 12 setup methods                                | CI run 10 on GitHub, 2026-12-18, in a new scratch org                                                                 |
| Apex org-wide coverage | 95%                                                                                                   | CI run 10                                                                                                             |
| LWC Jest tests         | 48 passed, 98.84% line coverage                                                                       | CI run 10                                                                                                             |
| recall-relay tests     | 15 passed                                                                                             | CI run 10                                                                                                             |
| Parallel reservations  | 10 rounds of 25 parallel requests for the same item: exactly one winner each round                    | `node scripts/concurrency/reserve-race.mjs --rounds 10 --concurrency 25` in careloop-dev, 2026-12-17 (not part of CI) |
| Records loaded         | 170,000 synthetic records with Bulk API 2.0 (20,000 borrowers, 50,000 items, 100,000 loans), 0 failed | `sf data upsert bulk` into careloop-dev, checked again on 2026-12-18 (not part of CI; docs/bulk-load.md)              |

CI run 10 is [GitHub Actions run 50414792889](https://github.com/beaprogram/careloop/actions/runs/50414792889). The last two rows were measured in the development scratch org, not in CI.

## What it does

CareLoop helps staff of a fictional program lend home-recovery equipment such as wheelchairs, walkers and bath seats. Staff reserve items, hand them out, take them back, inspect them and follow up on overdue loans.

Its main feature is a safety loop:

1. Read public Government of Canada recall data for medical devices, through a small relay service. The relay is not hosted yet, so in this demo Salesforce loads saved relay output instead of calling it (see [Limitations](#limitations)).
2. Find equipment that might be affected and show why it might match.
3. Ask a staff member to review each possible match against the official notice.
4. Only after a person confirms, place the items on safety hold, cancel open reservations and create a follow-up task for each borrower.

By design, CareLoop never places a hold automatically from a text match.

Other parts:

- **Reservations that cannot double-book.** `ReservationService` locks the item row (`FOR UPDATE`) before it creates a loan. A script sent 250 parallel requests in 10 rounds; every round had exactly one winner.
- **Retries and a Needs Attention state.** The recall sync runs as a Queueable job, retries only failures that retrying can fix (timeout, rate limit, server error) and otherwise stops and writes an Integration Log for a person.
- **Inbound inspections API.** An Apex REST endpoint that is safe for repeated and out-of-order messages, built for a least-privilege integration permission set.
- **Visualforce to LWC migration.** The Checkout tab shows the new Lightning Web Component to users with a custom permission and the old Visualforce page to everyone else. Rollback is removing one permission set assignment. See [docs/migration](docs/migration).
- **Flows with fault paths.** Daily overdue reminders and inspection results, with every fault logged to the same Needs Attention list.
- **Data volume.** 170,000 synthetic records loaded with Bulk API 2.0, plus a measured index fix for serial number lookups.
- **Support drills.** Deliberate failures with runbook entries and regression tests ([docs/runbook.md](docs/runbook.md)).

## Screenshots

All screenshots are from the scratch org `careloop-dev` with synthetic data, captured with `node scripts/screenshots/capture.mjs`.

**Recall review.** Possible matches ranked by score. The panel explains each point of the score, links to the official notice and will not confirm until the reviewer writes notes and ticks that they read the notice.

![Recall review panel](docs/screenshots/02-recall-review-panel.png)

**Item search and reserve** (Lightning Web Component).

![Item search](docs/screenshots/03-item-search.png)

**Checkout, new and classic.** The same tab with the pilot permission set assigned (left) and after removing it (right).

| LWC checkout (pilot)                                  | Classic checkout after rollback                               |
| ----------------------------------------------------- | ------------------------------------------------------------- |
| ![LWC checkout](docs/screenshots/04-checkout-lwc.png) | ![Classic checkout](docs/screenshots/04-checkout-classic.png) |

**Needs Attention list.** Relay failures and flow faults in one place, including the real first-run failure that led to runbook entry RB-007 and one labelled drill.

![Integration logs](docs/screenshots/05-integration-logs.png)

A three-minute walkthrough is in [docs/demo-script.md](docs/demo-script.md).

## Architecture

```mermaid
flowchart LR
  subgraph External
    HC[Government of Canada recall feed]
    TOOL[Inspection tool]
  end
  subgraph Relay[recall-relay, Spring Boot]
    RL[Download, filter medical devices, page changes]
  end
  subgraph SF[Salesforce]
    NC[Named Credential Recall_Relay]
    JOB[RecallSyncJob, Queueable with retries]
    RN[(Recall_Notice__c)]
    MS[RecallMatchService]
    RM[(Recall_Match__c)]
    RR[Recall Review LWC]
    SH[SafetyHoldService]
    HOLD[Items on Safety Hold, reservations cancelled, borrower tasks]
    API[Inspections REST API]
    INS[(Inspection__c)]
    FLOW[Inspection and reminder flows]
    STAFF[Item Search LWC and Checkout router]
    CS[ReservationService and CheckoutService]
    LOG[(Integration_Log__c)]
  end
  PERSON((Staff reviewer))

  HC --> RL
  RL -->|JSON pages| NC --> JOB --> RN --> MS --> RM --> RR
  PERSON --> RR
  RR -->|confirm| SH --> HOLD
  TOOL --> API --> INS --> FLOW
  STAFF --> CS
  JOB -. failures .-> LOG
  FLOW -. faults .-> LOG
```

- **Salesforce:** custom objects, Apex services and selectors (one trigger per object), Flow, Lightning Web Components, a Visualforce page and a printable PDF. Every class declares its sharing and every query and DML statement declares its access mode.
- **recall-relay:** a small Spring Boot service that downloads the recall feed, keeps medical device notices and returns small pages of changes to Salesforce. Apex cannot download and parse the 16 MB feed itself (measured in [docs/results.md](docs/results.md)). The relay is not hosted anywhere: it has only run on a local machine. See [docs/relay-why.md](docs/relay-why.md) and [docs/relay-contract.md](docs/relay-contract.md).
- **CI:** a GitHub Actions workflow with static analysis, Jest, the relay tests and a scratch org job on pull requests. All three jobs passed on GitHub on 2026-12-18 (runs 7 to 10). The Apex step passes only when a finished result shows every expected test ran and passed, and it retries once only if the test run stalls ([docs/ci.md](docs/ci.md)).

Design decisions are in [docs/decisions.md](docs/decisions.md).

## More results

The full history, oldest first, with the command beside every number and including the failed and false-pass CI runs, is in [docs/results.md](docs/results.md).

- 25 parallel copies of one inspection message: 1 created, 24 reported as duplicates.
- Apex cannot handle the feed directly: a synchronous download failed at the 10,000,000 byte limit and a Queueable parse ran out of heap, so a relay does the heavy lifting.
- 15 real recall notices produced 8 suggested matches: 5 correct at score 100 and 3 weak ones at score 40 for a reviewer to reject.
- 100,000 loans loaded twice with Bulk API 2.0: the second run updated 100,000 and created 0.
- Serial number lookup among 50,032 items went from a TableScan (relative cost 0.677) to an index lookup (relative cost 0.000133).

## Project status

Only finished work with passing tests is marked Done. Everything else says what is missing.

| Step | Work                                                             | Status                                                                                                                         |
| ---- | ---------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| 0a   | Salesforce DX project and Git repository                         | Done                                                                                                                           |
| 0b   | First scratch org                                                | Done                                                                                                                           |
| 1    | Data model, permission sets, synthetic seed data                 | Done                                                                                                                           |
| 2    | Intake screen flow and reservation service with row locking      | Done                                                                                                                           |
| 3    | Visualforce checkout page                                        | Done                                                                                                                           |
| 4    | Lightning Web Component item search and reserve                  | Done                                                                                                                           |
| 5    | Recall callout through the relay contract                        | Done                                                                                                                           |
| 6    | GitHub Actions pipeline with scratch org tests                   | Done. Runs 7 to 10 on GitHub passed all three jobs; all 112 Apex test methods and 12 setup methods ran and passed (docs/ci.md) |
| 7    | Recall matching, human review, safety hold, borrower tasks       | Done                                                                                                                           |
| 8    | Relay failure handling, retries, inbound inspection API          | Done                                                                                                                           |
| 9    | Overdue and inspection flows, Visualforce to LWC migration       | Done                                                                                                                           |
| 10   | Bulk API 2.0 load and query tuning                               | Done                                                                                                                           |
| 11   | Support drills and runbook                                       | Done                                                                                                                           |
| 12   | Architecture diagram, screenshots, measured results, demo script | Done                                                                                                                           |

## Data source

Recall data comes from the Government of Canada "Recalls and Safety Alerts" open dataset, published by Health Canada:
https://open.canada.ca/data/en/dataset/d38de914-c94c-429b-8ab1-8776c31643e3

Contains information licensed under the Open Government Licence – Canada (https://open.canada.ca/en/open-government-licence-canada).

CareLoop is not an official Government of Canada source and is not endorsed by Health Canada. The demo notices in `force-app/main/default/staticresources/RecallDemoNotices.json` are real relay output for 15 notices from the saved sample, loaded with `scripts/apex/load-demo-notices.apex`. Every recall shown in the app links to its official notice. Tests use a small saved sample of the feed, so they never depend on the live feed.

## Privacy

All people in this project are synthetic. CareLoop stores no diagnosis, health card number or other health information.

## Limitations

- **Demo only.** CareLoop is not a source of safety advice. Matches are text guesses, and every notice links to its official page.
- **Matching is text only.** It scores manufacturer, model name and category words. It does not read serial or lot ranges from notices; the reviewer can paste serial numbers to check them.
- **The relay is not hosted, and the live callout was tested only with mocks.** recall-relay has only run on a local machine, where it read the live feed (see [docs/results.md](docs/results.md)). Salesforce cannot call `localhost`, so Salesforce has never made a successful call to the relay. The Apex callout code (`RecallRelayClient`, `RecallSyncJob`) is tested with `RecallRelayMock`, an `HttpCalloutMock`. The real sync runs in careloop-dev, with no relay set up, failed at the missing credential (docs/runbook.md RB-007). The demo notices are real relay output saved as a static resource and loaded without a callout (docs/blocked.md B-001, B-002).
- **Integration user.** The inspections API was tested with the integration permission set in Apex tests and over HTTP as an admin, not yet with a dedicated API-only user (docs/blocked.md B-005).
- **Open loans query.** The daily reminder flow's query is a TableScan over 100,015 loans. Accepted at this volume (docs/decisions.md D-033).
- **CI test stalls.** Twice on 2026-12-18 (runs 3 and 5) the Apex test run in a new CI scratch org stopped making progress. The cause is not known. The CI step records a stall report and retries once, only for a stall, and a second stall fails the job (docs/decisions.md D-037).
- **Classic checkout in an iframe.** Users without the pilot permission see the Visualforce page inside the Lightning tab, with a link to open it in a new tab.

## Run it yourself

You need the Salesforce CLI, a Dev Hub org (an org with Dev Hub enabled), Node.js and (for the relay) Java 21 and Maven.

```sh
npm install
sf org login web --set-default-dev-hub --alias devhub
sf org create scratch --definition-file config/project-scratch-def.json --alias careloop-dev --set-default --duration-days 7
sf project deploy start --source-dir force-app
sf org assign permset --name CareLoop_Admin --name CareLoop_Staff --name CareLoop_Safety_Reviewer
sf apex run --file scripts/apex/seed.apex
sf apex run --file scripts/apex/load-demo-notices.apex
sf apex run test --test-level RunLocalTests --code-coverage --wait 20
npm run test:unit:coverage
sf org open --path lightning/app/c__CareLoop
```

On every pull request, CI runs the permission set, seed and demo notice steps above in a new scratch org and checks the record counts (`scripts/ci/check-readme-setup.sh`). To try the new checkout, also assign `CareLoop_LWC_Checkout_Pilot`. The relay has its own instructions in [recall-relay/README.md](recall-relay/README.md). Support procedures are in [docs/runbook.md](docs/runbook.md).
