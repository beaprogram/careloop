# CareLoop

A Salesforce equipment-lending app that turns live Canadian recall data into reviewed, trackable safety actions.

> **Demo project.** CareLoop is a personal learning and portfolio project. It runs a fictional community lending program and uses synthetic data only. It is not a source of safety advice. For any product recall, always read the official notice from the Government of Canada.
>
> CareLoop is not affiliated with, endorsed by or sponsored by Salesforce, the Canadian Red Cross or any government.

## What it does

CareLoop helps staff of a fictional program lend home-recovery equipment such as wheelchairs, walkers and bath seats. Staff reserve items, hand them out, take them back, inspect them and follow up on overdue loans.

Its main feature is a safety loop:

1. Read public Government of Canada recall data for medical devices, through a small relay service.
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
- **recall-relay:** a small Spring Boot service that downloads the recall feed, keeps medical device notices and returns small pages of changes to Salesforce. Apex cannot download and parse the 16 MB feed itself (measured below). See [docs/relay-why.md](docs/relay-why.md) and [docs/relay-contract.md](docs/relay-contract.md).
- **CI:** a GitHub Actions workflow with static analysis, Jest, the relay tests and a scratch org job on pull requests. It has been run locally only so far ([docs/ci.md](docs/ci.md), docs/blocked.md B-003).

Design decisions are in [docs/decisions.md](docs/decisions.md).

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

## Highlights from the results

Full table with commands in [Results](#results).

- 250 parallel reservation requests in 10 rounds of 25: exactly one success per round, no double booking.
- 25 parallel copies of one inspection message: 1 created, 24 reported as duplicates.
- Apex cannot handle the feed directly: a synchronous download failed at the 10,000,000 byte limit and a Queueable parse ran out of heap, so a relay does the heavy lifting.
- 15 real recall notices produced 8 suggested matches: 5 correct at score 100 and 3 weak ones at score 40 for a reviewer to reject.
- 100,000 loans loaded twice with Bulk API 2.0: the second run updated 100,000 and created 0.
- Serial number lookup among 50,032 items went from a TableScan (relative cost 0.677) to an index lookup (relative cost 0.000133).
- After checkpoint 11: 115 Apex test methods passed with 93% coverage, 48 Jest tests passed, 15 relay tests passed.

## Project status

Only finished work with passing tests is marked Done. Everything else says what is missing.

| Step | Work                                                             | Status                                                                                   |
| ---- | ---------------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| 0a   | Salesforce DX project and Git repository                         | Done                                                                                     |
| 0b   | First scratch org                                                | Done                                                                                     |
| 1    | Data model, permission sets, synthetic seed data                 | Done                                                                                     |
| 2    | Intake screen flow and reservation service with row locking      | Done                                                                                     |
| 3    | Visualforce checkout page                                        | Done                                                                                     |
| 4    | Lightning Web Component item search and reserve                  | Done                                                                                     |
| 5    | Recall callout through the relay contract                        | Done                                                                                     |
| 6    | GitHub Actions pipeline with scratch org tests                   | Built and run locally; on GitHub (private) but not yet run there (docs/blocked.md B-003) |
| 7    | Recall matching, human review, safety hold, borrower tasks       | Done                                                                                     |
| 8    | Relay failure handling, retries, inbound inspection API          | Done                                                                                     |
| 9    | Overdue and inspection flows, Visualforce to LWC migration       | Done                                                                                     |
| 10   | Bulk API 2.0 load and query tuning                               | Done                                                                                     |
| 11   | Support drills and runbook                                       | Done                                                                                     |
| 12   | Architecture diagram, screenshots, measured results, demo script | Done                                                                                     |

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
- **No live relay in Salesforce yet.** The relay runs on this machine, and Salesforce cannot call `localhost`. Salesforce tests use a mock, and the demo notices are real relay output saved as a static resource (docs/blocked.md B-001, B-002).
- **CI has not run on GitHub.** Every step was run locally (docs/blocked.md B-003).
- **Integration user.** The inspections API was tested with the integration permission set in Apex tests and over HTTP as an admin, not yet with a dedicated API-only user (docs/blocked.md B-005).
- **Open loans query.** The daily reminder flow's query is a TableScan over 100,015 loans. Accepted at this volume (docs/decisions.md D-033).
- **Classic checkout in an iframe.** Users without the pilot permission see the Visualforce page inside the Lightning tab, with a link to open it in a new tab.

## Run it yourself

You need the Salesforce CLI, a Dev Hub org, Node.js and (for the relay) Java 21 and Maven.

```sh
npm install
sf org create scratch --definition-file config/project-scratch-def.json --alias careloop-dev --set-default --duration-days 7
sf project deploy start --source-dir force-app
sf org assign permset --name CareLoop_Admin --name CareLoop_Staff --name CareLoop_Safety_Reviewer
sf apex run --file scripts/apex/seed.apex
sf apex run --file scripts/apex/load-demo-notices.apex
sf apex run test --test-level RunLocalTests --code-coverage --wait 20
npm run test:unit:coverage
sf org open --path lightning/app/c__CareLoop
```

To try the new checkout, also assign `CareLoop_LWC_Checkout_Pilot`. The relay has its own instructions in [recall-relay/README.md](recall-relay/README.md). Support procedures are in [docs/runbook.md](docs/runbook.md).

## Results

In rows dated before checkpoint 7, "run" is the CLI's `testsRan` count, which also counts `@TestSetup` methods (see docs/runbook.md RB-006).

Every number here comes from a command that was run. The command is listed beside it. Results are from the scratch org `careloop-dev` unless stated otherwise.

| Date       | Measurement                                                | Result                                                                                                                                                                                                                                                               | Command                                                                                                                                                                      |
| ---------- | ---------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 2026-12-17 | Apex tests after checkpoint 1                              | 11 run, 11 passed, 88% coverage of the test run                                                                                                                                                                                                                      | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                                                                |
| 2026-12-17 | Recall feed size (English JSON)                            | 15,985,120 bytes, 34,543 notices, 8,766 of them medical devices                                                                                                                                                                                                      | `curl` download, then `wc -c` and `jq` counts                                                                                                                                |
| 2026-12-17 | Apex tests after checkpoint 2                              | 27 run, 27 passed, 86% coverage of the test run                                                                                                                                                                                                                      | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                                                                |
| 2026-12-17 | Bulk reservation in one Apex call                          | 200 of 200 reserved with 1 SOQL query and 3 DML statements (savepoint, insert, update)                                                                                                                                                                               | `ReservationServiceTest.reserves200ItemsInOneBulkCall`                                                                                                                       |
| 2026-12-17 | Concurrent reservations of the same item                   | 10 rounds of 25 parallel requests (250 total): every round had exactly one 201, 24 409s and one Reserved loan                                                                                                                                                        | `node scripts/concurrency/reserve-race.mjs --rounds 10 --concurrency 25` (output in `docs/results/concurrency-2026-12-17.json`)                                              |
| 2026-12-17 | Apex tests after checkpoint 3                              | 39 run, 39 passed, 88% coverage of the test run                                                                                                                                                                                                                      | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                                                                |
| 2026-12-17 | Apex tests after checkpoint 4                              | 44 run, 44 passed, 93% coverage of the test run                                                                                                                                                                                                                      | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                                                                |
| 2026-12-17 | LWC Jest tests after checkpoint 4                          | 16 passed in 2 suites, 98.94% line coverage, axe-core checks pass                                                                                                                                                                                                    | `npx sfdx-lwc-jest -- --coverage`                                                                                                                                            |
| 2026-12-17 | Apex tests after checkpoint 5                              | 55 run, 55 passed, 94% coverage of the test run                                                                                                                                                                                                                      | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                                                                |
| 2026-12-17 | recall-relay tests                                         | 15 run, 15 passed (JUnit, MockMvc, real-data fixture)                                                                                                                                                                                                                | `mvn test` in `recall-relay/`                                                                                                                                                |
| 2026-12-17 | Relay load of the live feed                                | 34,543 records read, 8,766 medical device notices kept, 0 rejected, 1,157 ms                                                                                                                                                                                         | local run of `recall-relay` jar, log line `Feed loaded`                                                                                                                      |
| 2026-12-17 | Direct feed download from Apex                             | Synchronous: failed at the 10,000,000 byte limit. Queueable: downloaded, but a full parse failed with `Apex heap size too large`                                                                                                                                     | `experiments/run-feed-size-probe.apex`, `experiments/run-feed-parse-probe.apex` (see docs/relay-why.md)                                                                      |
| 2026-12-17 | Code Analyzer (Recommended rules) on force-app             | 0 Critical or High; 20 Moderate and 91 Low (was 24 Moderate before refactoring)                                                                                                                                                                                      | `sf code-analyzer run --workspace force-app --rule-selector Recommended --severity-threshold 2`                                                                              |
| 2026-12-17 | CI rehearsal in a fresh scratch org                        | 111 components deployed, 55 of 55 Apex tests passed, 94% org-wide coverage; create 23 s, deploy 30 s, tests 27 s                                                                                                                                                     | `sf org create scratch`, `sf project deploy start --source-dir force-app`, `sf apex run test --test-level RunLocalTests --code-coverage`                                     |
| 2026-12-17 | Apex tests after checkpoint 7                              | 67 test methods passed (64 in force-app, 3 in experiments) plus 8 @TestSetup methods; the CLI reports this as 75 run, 75 passed. 92% org-wide coverage in careloop-dev                                                                                               | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | LWC Jest tests after checkpoint 7                          | 29 passed in 3 suites, 100% line coverage, axe-core checks pass                                                                                                                                                                                                      | `npx sfdx-lwc-jest -- --coverage`                                                                                                                                            |
| 2026-12-17 | Recall matching on 15 real medical device notices          | 15 notices imported, 8 pending matches: 5 at score 100 (the real product names in the seed data), 3 at score 40 for a reviewer to reject. Second run: 0 created, 15 updated, still 8 matches                                                                         | `sf apex run --file scripts/apex/load-demo-notices.apex` run twice                                                                                                           |
| 2026-12-17 | Confirming one match in careloop-dev (rolled back)         | Medline Bariatric Rollator: 4 items held (3 Available, 1 On Loan), 0 reservations cancelled, 1 follow-up task; after rollback the match was Pending Review and 0 items were held                                                                                     | anonymous Apex calling `SafetyHoldService.confirm` between `Database.setSavepoint` and `Database.rollback`                                                                   |
| 2026-12-17 | Code Analyzer after checkpoint 7                           | 0 Critical or High; 23 Moderate and 118 Low. Two new Moderate findings are accepted on purpose: the Boolean "checked the official notice" parameter on confirm                                                                                                       | `sf code-analyzer run --workspace force-app --rule-selector Recommended`                                                                                                     |
| 2026-12-17 | Apex tests after checkpoint 8                              | 93 test methods passed (90 in force-app, 3 in experiments) plus 10 @TestSetup methods (CLI: 103 run, 103 passed). 93% org-wide coverage in careloop-dev                                                                                                              | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | Inspections API over real HTTP                             | New message 201 applied; same message again 200 duplicate; older message sent later 201 stored_not_applied; 25 parallel copies of one new message: 1 created, 24 duplicates, 0 other. Same result in 3 runs (one with 20 copies). Test records deleted afterwards    | `node scripts/inspection/send-inspections.mjs --org careloop-dev --copies 25`                                                                                                |
| 2026-12-17 | Recall sync against a relay that is not set up (real run)  | Before the fix: 3 attempts from 03:00:20 to 03:03:21 UTC (waits of 1 and 2 minutes), then Needs Attention. After the fix: Needs Attention after 1 attempt, category Configuration (docs/runbook.md RB-007)                                                           | `RecallSyncJob.start()` in anonymous Apex, then a query on `Integration_Log__c`                                                                                              |
| 2026-12-17 | Code Analyzer after checkpoint 8                           | 0 Critical or High; 28 Moderate and 165 Low                                                                                                                                                                                                                          | `sf code-analyzer run --workspace force-app --rule-selector Recommended`                                                                                                     |
| 2026-12-17 | Apex tests after checkpoint 9                              | 107 test methods passed (104 in force-app, 3 in experiments) plus 12 @TestSetup methods (CLI: 119 run, 119 passed). 93% org-wide coverage in careloop-dev                                                                                                            | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | Reminder subflow over the seed data (rolled back)          | 10 loans On Loan: 2 overdue reminders created, 8 needed none; 0 tasks left after rollback. Scheduled flow queued, next run 2026-12-18 15:00 UTC                                                                                                                      | anonymous Apex calling `Flow.Interview.createInterview('CareLoop_Loan_Reminder', ...)` between a savepoint and a rollback; `CronTrigger` query                               |
| 2026-12-17 | Loan agreement PDF                                         | 2,355 bytes, starts with `%PDF-1`                                                                                                                                                                                                                                    | anonymous Apex: `Page.LoanAgreementPdf` with a loan id, `getContentAsPDF()`                                                                                                  |
| 2026-12-17 | LWC Jest tests after checkpoint 9                          | 45 passed in 5 suites, 100% line coverage, axe-core checks pass                                                                                                                                                                                                      | `npx sfdx-lwc-jest -- --coverage`                                                                                                                                            |
| 2026-12-17 | Code Analyzer after checkpoint 9                           | 0 Critical or High; 31 Moderate, 184 Low, 1 Info                                                                                                                                                                                                                     | `sf code-analyzer run --workspace force-app --rule-selector Recommended`                                                                                                     |
| 2026-12-17 | Bulk API 2.0 load of synthetic history                     | 20,000 borrowers, 50,000 items and 100,000 loans upserted, 0 failed. Job time from creation to completion: 38 s, 16 s and 29 s                                                                                                                                       | `sf data upsert bulk` for each file (docs/bulk-load.md); times from the job's createdDate and systemModstamp                                                                 |
| 2026-12-17 | Loading the same 100,000 loans again                       | 0 created, 100,000 updated, loan count unchanged at 100,015                                                                                                                                                                                                          | the same `sf data upsert bulk` command run again                                                                                                                             |
| 2026-12-17 | Data storage after the load                                | 332 of 500 MB used                                                                                                                                                                                                                                                   | `sf limits api display` (DataStorageMB)                                                                                                                                      |
| 2026-12-17 | Item lookup by serial number among 50,032 items            | Before: TableScan, relative cost 0.677, median 115 ms. After indexing (External ID): Index, relative cost 0.000133, median 57 ms. Median is round-trip time from this machine                                                                                        | `node scripts/perf/query-plan.mjs` before and after (docs/results/query-plan-*-2026-12-17.json)                                                                              |
| 2026-12-17 | Open loans query for the reminder flow among 100,015 loans | TableScan, relative cost 0.677, 10 rows; accepted for a daily job (docs/decisions.md D-033)                                                                                                                                                                          | `node scripts/perf/query-plan.mjs`                                                                                                                                           |
| 2026-12-17 | Reviewer serial check against 50,032 items                 | 4 serial numbers checked, 3 found, 35 ms elapsed and 20 ms CPU inside Apex                                                                                                                                                                                           | anonymous Apex calling `RecallReviewController.checkSerialNumbers`                                                                                                           |
| 2026-12-17 | Apex tests after checkpoint 10                             | 109 test methods passed (106 in force-app, 3 in experiments) plus 12 @TestSetup methods (CLI: 121 run, 121 passed). 93% org-wide coverage                                                                                                                            | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | LWC Jest tests after checkpoint 10                         | 48 passed in 5 suites, 99.09% line coverage                                                                                                                                                                                                                          | `npx sfdx-lwc-jest -- --coverage`                                                                                                                                            |
| 2026-12-17 | Drill RB-008: relay failure modes (deliberate)             | Relay answered 200 in 28 ms; 429 with Retry-After 30; 500; 504 after the 3 s simulated delay (3,025 ms); 401 without a key; connection refused when stopped. Every request appeared in the relay log under its correlation ID                                        | local relay with `RELAY_SIMULATE=true`, `curl` with `X-Relay-Simulate` and `X-Correlation-Id`                                                                                |
| 2026-12-17 | Drill RB-009: flow fault (deliberate)                      | Outcome FAULT; Integration Log Needs Attention, category Automation Fault, message includes `invalid ID field: not-an-id`                                                                                                                                            | anonymous Apex starting `CareLoop_Loan_Reminder` with `recordId = 'not-an-id'` in careloop-dev                                                                               |
| 2026-12-17 | Apex tests after checkpoint 11                             | 115 test methods passed (112 in force-app, 3 in experiments) plus 12 @TestSetup methods (CLI: 127 run, 127 passed). 93% org-wide coverage                                                                                                                            | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | Checkout switch and rollback in careloop-dev (real)        | With CareLoop LWC Checkout Pilot assigned, the Checkout tab showed the LWC checkout. After deleting that one permission set assignment, the next page load showed the classic Visualforce checkout. No deployment either way                                         | `sf org assign permset --name CareLoop_LWC_Checkout_Pilot`, then deleting the `PermissionSetAssignment` record with `sf data delete record`; screenshots in docs/screenshots |
| 2026-12-17 | README screenshots                                         | 5 screenshots captured from careloop-dev in headless Chrome and checked by eye: synthetic names only, no username, org ID or org URL                                                                                                                                 | `node scripts/screenshots/capture.mjs --org careloop-dev --profile <dir> --out <dir>`                                                                                        |
| 2026-12-17 | Apex tests after checkpoint 12                             | 115 test methods passed (112 in force-app, 3 in experiments) plus 12 @TestSetup methods (CLI: 127 run, 127 passed). 93% org-wide coverage                                                                                                                            | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-17 | Local CI after checkpoint 12                               | Passed: Prettier check, ESLint, 48 Jest tests (99.09% line coverage), 15 relay tests, Code Analyzer 0 Critical or High (34 Moderate, 195 Low, 1 Info)                                                                                                                | `bash scripts/ci/local-ci.sh`                                                                                                                                                |
| 2026-12-18 | Bulk load verified again before publishing                 | 4 Bulk API 2.0 jobs, all JobComplete with 0 failed: Contact 20,000, Equipment_Item__c 50,000, Loan__c 100,000 and 100,000 again (updates only). Records now: 20,012 contacts, 50,032 items, 100,015 loans; 170,000 of them from the load. Data storage 332 of 500 MB | `sf api request rest "/services/data/v68.0/jobs/ingest"`, `sf data query` counts, `sf limits api display` (docs/bulk-load.md)                                                |
| 2026-12-18 | Apex tests rerun from main at 04:30 UTC                    | 1 of 115 methods failed: a time zone bug in the test only (docs/runbook.md RB-013). After the fix: 115 test methods passed plus 12 @TestSetup methods (CLI: 127 run, 127 passed), 93% org-wide coverage                                                              | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                                                           |
| 2026-12-18 | Jest and relay tests rerun from main                       | Jest: 48 passed in 5 suites, 99.09% line coverage. recall-relay: 15 passed                                                                                                                                                                                           | `npx sfdx-lwc-jest -- --coverage`, `mvn -q -B test` in `recall-relay/`                                                                                                       |
