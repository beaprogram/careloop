# CareLoop

A Salesforce equipment-lending app that turns live Canadian recall data into reviewed, trackable safety actions.

> **Demo project.** CareLoop is a personal learning and portfolio project. It runs a fictional community lending program and uses synthetic data only. It is not a source of safety advice. For any product recall, always read the official notice from the Government of Canada.
>
> CareLoop is not affiliated with, endorsed by or sponsored by Salesforce, the Canadian Red Cross or any government.

## What it will do

CareLoop will help staff of a fictional program lend home-recovery equipment such as wheelchairs, walkers and bath seats. Staff will reserve items, hand them out, take them back, inspect them and follow up on overdue loans.

Its main feature will be a safety loop:

1. Read public Government of Canada recall data for medical devices.
2. Find loaned equipment that might be affected and show why it might match.
3. Ask a staff member to review each possible match against the official notice.
4. Only after a person confirms, place the item on safety hold and create a follow-up task for each borrower.

By design, CareLoop will never place a hold automatically from a text match.

## Project status

Only finished work with passing tests is marked Done. Everything else says what is missing.

| Step | Work                                                             | Status                                                               |
| ---- | ---------------------------------------------------------------- | -------------------------------------------------------------------- |
| 0a   | Salesforce DX project and Git repository                         | Done                                                                 |
| 0b   | First scratch org                                                | Done                                                                 |
| 1    | Data model, permission sets, synthetic seed data                 | Done                                                                 |
| 2    | Intake screen flow and reservation service with row locking      | Done                                                                 |
| 3    | Visualforce checkout page                                        | Done                                                                 |
| 4    | Lightning Web Component item search and reserve                  | Done                                                                 |
| 5    | Recall callout through the relay contract                        | Done                                                                 |
| 6    | GitHub Actions pipeline with scratch org tests                   | Built and run locally; not yet run on GitHub (docs/blocked.md B-003) |
| 7    | Recall matching, human review, safety hold, borrower tasks       | Done                                                                 |
| 8    | Relay failure handling, retries, inbound inspection API          | Done                                                                 |
| 9    | Overdue and inspection flows, Visualforce to LWC migration       | Planned                                                              |
| 10   | Bulk API 2.0 load and query tuning                               | Planned                                                              |
| 11   | Support drills and runbook                                       | Planned                                                              |
| 12   | Architecture diagram, screenshots, measured results, demo script | Planned                                                              |

## Planned architecture

- **Salesforce:** custom objects, Apex services and selectors, Flow, Lightning Web Components, a Visualforce page and a printable PDF.
- **recall-relay:** a small Spring Boot service that downloads the recall feed, keeps medical device notices and returns small pages of changes to Salesforce. See [docs/relay-why.md](docs/relay-why.md) and [docs/relay-contract.md](docs/relay-contract.md).
- **CI:** GitHub Actions with Salesforce DX scratch orgs, static analysis, Jest and Apex tests.

## Data source

Recall data comes from the Government of Canada "Recalls and Safety Alerts" open dataset, published by Health Canada:
https://open.canada.ca/data/en/dataset/d38de914-c94c-429b-8ab1-8776c31643e3

Contains information licensed under the Open Government Licence – Canada (https://open.canada.ca/en/open-government-licence-canada).

CareLoop is not an official Government of Canada source and is not endorsed by Health Canada. The demo notices in `force-app/main/default/staticresources/RecallDemoNotices.json` are real relay output for 15 notices from the saved sample, loaded with `scripts/apex/load-demo-notices.apex`. Every recall shown in the app links to its official notice. Tests use a small saved sample of the feed, so they never depend on the live feed.

## Privacy

All people in this project will be synthetic. CareLoop will store no diagnosis, health card number or other health information.

## Results

In rows dated before checkpoint 7, "run" is the CLI's `testsRan` count, which also counts `@TestSetup` methods (see docs/runbook.md RB-006).

Every number here comes from a command that was run. The command is listed beside it. Results are from the scratch org `careloop-dev` unless stated otherwise.

| Date       | Measurement                                               | Result                                                                                                                                                                                                                                                            | Command                                                                                                                                  |
| ---------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| 2026-12-17 | Apex tests after checkpoint 1                             | 11 run, 11 passed, 88% coverage of the test run                                                                                                                                                                                                                   | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                            |
| 2026-12-17 | Recall feed size (English JSON)                           | 15,985,120 bytes, 34,543 notices, 8,766 of them medical devices                                                                                                                                                                                                   | `curl` download, then `wc -c` and `jq` counts                                                                                            |
| 2026-12-17 | Apex tests after checkpoint 2                             | 27 run, 27 passed, 86% coverage of the test run                                                                                                                                                                                                                   | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                            |
| 2026-12-17 | Bulk reservation in one Apex call                         | 200 of 200 reserved with 1 SOQL query and 3 DML statements (savepoint, insert, update)                                                                                                                                                                            | `ReservationServiceTest.reserves200ItemsInOneBulkCall`                                                                                   |
| 2026-12-17 | Concurrent reservations of the same item                  | 10 rounds of 25 parallel requests (250 total): every round had exactly one 201, 24 409s and one Reserved loan                                                                                                                                                     | `node scripts/concurrency/reserve-race.mjs --rounds 10 --concurrency 25` (output in `docs/results/concurrency-2026-12-17.json`)          |
| 2026-12-17 | Apex tests after checkpoint 3                             | 39 run, 39 passed, 88% coverage of the test run                                                                                                                                                                                                                   | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                            |
| 2026-12-17 | Apex tests after checkpoint 4                             | 44 run, 44 passed, 93% coverage of the test run                                                                                                                                                                                                                   | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                            |
| 2026-12-17 | LWC Jest tests after checkpoint 4                         | 16 passed in 2 suites, 98.94% line coverage, axe-core checks pass                                                                                                                                                                                                 | `npx sfdx-lwc-jest -- --coverage`                                                                                                        |
| 2026-12-17 | Apex tests after checkpoint 5                             | 55 run, 55 passed, 94% coverage of the test run                                                                                                                                                                                                                   | `sf apex run test --test-level RunLocalTests --code-coverage`                                                                            |
| 2026-12-17 | recall-relay tests                                        | 15 run, 15 passed (JUnit, MockMvc, real-data fixture)                                                                                                                                                                                                             | `mvn test` in `recall-relay/`                                                                                                            |
| 2026-12-17 | Relay load of the live feed                               | 34,543 records read, 8,766 medical device notices kept, 0 rejected, 1,157 ms                                                                                                                                                                                      | local run of `recall-relay` jar, log line `Feed loaded`                                                                                  |
| 2026-12-17 | Direct feed download from Apex                            | Synchronous: failed at the 10,000,000 byte limit. Queueable: downloaded, but a full parse failed with `Apex heap size too large`                                                                                                                                  | `experiments/run-feed-size-probe.apex`, `experiments/run-feed-parse-probe.apex` (see docs/relay-why.md)                                  |
| 2026-12-17 | Code Analyzer (Recommended rules) on force-app            | 0 Critical or High; 20 Moderate and 91 Low (was 24 Moderate before refactoring)                                                                                                                                                                                   | `sf code-analyzer run --workspace force-app --rule-selector Recommended --severity-threshold 2`                                          |
| 2026-12-17 | CI rehearsal in a fresh scratch org                       | 111 components deployed, 55 of 55 Apex tests passed, 94% org-wide coverage; create 23 s, deploy 30 s, tests 27 s                                                                                                                                                  | `sf org create scratch`, `sf project deploy start --source-dir force-app`, `sf apex run test --test-level RunLocalTests --code-coverage` |
| 2026-12-17 | Apex tests after checkpoint 7                             | 67 test methods passed (64 in force-app, 3 in experiments) plus 8 @TestSetup methods; the CLI reports this as 75 run, 75 passed. 92% org-wide coverage in careloop-dev                                                                                            | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                       |
| 2026-12-17 | LWC Jest tests after checkpoint 7                         | 29 passed in 3 suites, 100% line coverage, axe-core checks pass                                                                                                                                                                                                   | `npx sfdx-lwc-jest -- --coverage`                                                                                                        |
| 2026-12-17 | Recall matching on 15 real medical device notices         | 15 notices imported, 8 pending matches: 5 at score 100 (the real product names in the seed data), 3 at score 40 for a reviewer to reject. Second run: 0 created, 15 updated, still 8 matches                                                                      | `sf apex run --file scripts/apex/load-demo-notices.apex` run twice                                                                       |
| 2026-12-17 | Confirming one match in careloop-dev (rolled back)        | Medline Bariatric Rollator: 4 items held (3 Available, 1 On Loan), 0 reservations cancelled, 1 follow-up task; after rollback the match was Pending Review and 0 items were held                                                                                  | anonymous Apex calling `SafetyHoldService.confirm` between `Database.setSavepoint` and `Database.rollback`                               |
| 2026-12-17 | Code Analyzer after checkpoint 7                          | 0 Critical or High; 23 Moderate and 118 Low. Two new Moderate findings are accepted on purpose: the Boolean "checked the official notice" parameter on confirm                                                                                                    | `sf code-analyzer run --workspace force-app --rule-selector Recommended`                                                                 |
| 2026-12-17 | Apex tests after checkpoint 8                             | 93 test methods passed (90 in force-app, 3 in experiments) plus 10 @TestSetup methods (CLI: 103 run, 103 passed). 93% org-wide coverage in careloop-dev                                                                                                           | `sf apex run test --test-level RunLocalTests --code-coverage --result-format json`                                                       |
| 2026-12-17 | Inspections API over real HTTP                            | New message 201 applied; same message again 200 duplicate; older message sent later 201 stored_not_applied; 25 parallel copies of one new message: 1 created, 24 duplicates, 0 other. Same result in 3 runs (one with 20 copies). Test records deleted afterwards | `node scripts/inspection/send-inspections.mjs --org careloop-dev --copies 25`                                                            |
| 2026-12-17 | Recall sync against a relay that is not set up (real run) | Before the fix: 3 attempts from 03:00:20 to 03:03:21 UTC (waits of 1 and 2 minutes), then Needs Attention. After the fix: Needs Attention after 1 attempt, category Configuration (docs/runbook.md RB-007)                                                        | `RecallSyncJob.start()` in anonymous Apex, then a query on `Integration_Log__c`                                                          |
| 2026-12-17 | Code Analyzer after checkpoint 8                          | 0 Critical or High; 28 Moderate and 165 Low                                                                                                                                                                                                                       | `sf code-analyzer run --workspace force-app --rule-selector Recommended`                                                                 |
