# Design decisions

Each decision lists what was chosen and why. Newest decisions are added at the end.

## D-001: Explicit access mode on every query and DML statement

From API version 67.0, Apex database operations run in user mode by default (see RB-002). CareLoop targets API 68.0, so every SOQL query declares `WITH USER_MODE` or `WITH SYSTEM_MODE`, and every DML statement uses `as user`, `as system` or an `AccessLevel` argument. Code that serves a person uses user mode. System mode is only used where the comment beside it explains why (for example test setup, or a service that must change records the user cannot edit directly, such as an item status).

## D-002: Equipment status is owned by Apex services

`Equipment_Item__c.Status__c` is required and tracked in field history. Staff can read it but the lifecycle changes (reserve, check out, return, hold) go through Apex services so that row locking and status rechecks always happen in one place.

## D-003: Staff can read all borrower contacts

Contacts with no Account are private to their owner. Two options were considered: put every borrower under one shared Account, or give CareLoop Staff the View All permission on Contact. One shared Account would cause account data skew once thousands of synthetic borrowers are loaded in checkpoint 10 (Salesforce warns about more than 10,000 child records on one Account). CareLoop Staff therefore has View All on Contact, while edit stays limited to records the user can already edit.

## D-004: Four permission sets

- CareLoop Staff: daily lending work.
- CareLoop Safety Reviewer: reviews recall matches and places holds. Assigned together with Staff.
- CareLoop Integration: API only, least privilege, for the external inspection tool.
- CareLoop Admin: setup and data loads only. It is generated from every custom field in the repo so that seed scripts and Bulk API loads can write fields that Staff can only read.

## D-005: Seed data in anonymous Apex, not a tree import

Loan dates must be relative to the day the seed runs, or overdue demos stop working after a few weeks. `scripts/apex/seed.apex` computes dates from today, uses fictional names, `example.com` emails and `555` phone numbers, and stops if the seed asset tags already exist.

## D-006: Some demo models use product names from public recall notices

The recall matching demo needs inventory that can plausibly match real notices. Four of the eight seed models (Medline Bariatric Rollator, Raz Shower Commode Chair, TiLite Manual Wheelchair, PCP Bathtub Transfer Bench) use product names taken from public Government of Canada recall notices. The lending program and its items are fictional. No item is ever treated as affected until a person confirms the match against the official notice.

## D-007: Loan policy values live in custom metadata

`Loan_Policy__mdt.Default` holds loan length, reminder days, the match threshold and the callout attempt limit. All values are invented demo values and the record says so. Custom metadata is deployable, testable and does not use SOQL limits when read with `getInstance`.

## D-008: Row locking with a status recheck for reservations

`ReservationService` locks the requested items with `SELECT ... FOR UPDATE`, then checks the status again after the lock is granted. A second transaction waits for the lock, then reads the committed status and gets `ITEM_NOT_AVAILABLE` (HTTP 409 from the REST endpoint). The service is bulk safe: one locking query, a savepoint and two DML statements for any number of requests. Duplicate items inside one request are rejected with `DUPLICATE_IN_REQUEST`.

## D-009: Loan dates are stamped by a before trigger

`LoanTrigger` (one trigger on Loan__c) calls `LoanTriggerHandler`, which stamps Reserved On, Checked Out On, Returned On and a default due date when the status changes. Because the trigger sets these fields, staff only need edit access to the fields they really choose (due date and channel), and user mode DML still works.

## D-010: Intake logic in an autolaunched subflow

Screen flows cannot be run from Apex tests. The intake screen flow `CareLoop_Intake` only collects input, and all logic lives in the autolaunched subflow `CareLoop_Intake_Reserve`, which Apex tests run with `Flow.Interview.createInterview`. The subflow finds or creates the borrower by email, calls the reservation Apex action and sends every fault to one assignment that returns `FLOW_FAULT` and the fault message instead of failing.

## D-011: Concurrency is proven outside Apex tests

Apex tests run in one transaction and cannot send parallel requests. `scripts/concurrency/reserve-race.mjs` sends many requests for the same item at the same moment to the REST endpoint in the scratch org, checks that exactly one wins, then deletes the test loan and frees the item. It authenticates through `@salesforce/core` using the existing CLI login, and never prints or saves the access token.

## D-012: eslint 9 instead of the template's eslint 10

The Salesforce DX template lists `eslint ^10`, but `@babel/eslint-parser`, which the LWC eslint plugin needs, only supports eslint up to 9 (see RB-003). eslint is pinned to `^9.39.0` so `npm install` resolves without `--force`.

## D-013: One checkout service for both screens

`CheckoutService` holds the checkout, return and cancel rules, with row locks and status rechecks like the reservation service. The legacy Visualforce controller and the future LWC both call it, so the migration changes only the screen. A new `Checkout_Channel__c` field records which screen handed each item out, so the rollout can be watched in a report.

## D-014: Item search calls Apex imperatively, not with @wire

Availability changes every time someone reserves an item, so search results must not come from the Lightning Data Service cache. `searchItems` is not cacheable and is called imperatively after a 300 ms pause in typing. Only the category list, which rarely changes, uses `cacheable=true`.

## D-015: Keyboard and screen reader support in the item search

Rows use native `<button>` elements with an `aria-label` that names the asset tag and model, so every action works with Tab and Enter. Opening the reserve panel moves focus to its heading, Escape closes it and focus returns to the row button that opened it. Result counts, successes and errors are announced in a polite live region, and errors also use `role="alert"`. Jest runs axe-core rules with `@sa11y/jest`. jsdom has no canvas, so colour contrast is not checked in Jest.

## D-016: Recall data goes through recall-relay

See docs/relay-why.md for the measurements. In short: a synchronous callout to the 16 MB feed fails, a Queueable can download it but cannot parse it into objects within the 25 MB heap, and a streaming parse spends about 11 seconds of CPU before saving anything. The relay serves 50 changes in about 16.7 KB.

## D-017: Relay security and data handling

The relay requires an `X-Api-Key` header compared in constant time, refuses every API call if no key is configured, keeps only medical device notices, and treats every feed field as untrusted: it cleans text, keeps only official `https://recalls-rappels.canada.ca/` links and drops records with a bad NID or date. Salesforce cleans the values again before saving (defence in depth) and the UI escapes them when shown.

## D-018: Named Credential with a Custom External Credential

`Recall_Relay` (Named Credential) plus `Recall_Relay_Auth` (External Credential, Custom protocol) adds the `X-Api-Key` header from a named principal parameter. The key is entered in Setup, never committed. Access to the principal is granted through the Safety Reviewer and Admin permission sets. The Named Credential URL is `https://recall-relay.invalid` until a public relay URL exists, because Salesforce cannot call `localhost`.

## D-019: Upsert on NID for duplicate-safe imports

`Recall_Notice__c.NID__c` is a unique external ID and every import is `Database.upsert` on it. Importing the same page twice updates the same records. Duplicate NIDs inside one page are merged before the upsert, so the last version wins. Notices and integration logs are written in system mode because they are background reference data that people only read; the reason is documented in each class.

## D-020: Experiments live outside force-app

`experiments/` is a separate package directory for measurement code (`FeedSizeProbe` and a Remote Site Setting for the raw feed). It is deployed only to the scratch org on purpose, and CI deploys only `force-app`.

## D-021: CI design

Three jobs: static checks, relay tests and a scratch org job that depends on the static job, so a formatting or lint failure does not spend a scratch org. The scratch org job runs only on pull requests from this repository, authenticates with the JWT bearer flow through an External Client App, uses a 1-day scratch org, and deletes it in an `if: always()` step. Code Analyzer fails the build on High or Critical violations; Moderate and Low findings are reported as an artifact and tracked as a baseline.

## D-022: Code Analyzer findings fixed in checkpoint 6

The first Code Analyzer run found 0 High or Critical, 24 Moderate and 88 Low violations. `CheckoutService.apply` (cognitive complexity 33) and `ReservationService.reserve` (cognitive complexity 30) were split into smaller methods. The re-run caught a real issue in the refactor: the new inner classes did DML without a sharing keyword, and Apex inner classes do not inherit the outer class's sharing, so they now declare `with sharing`. An unbounded aggregate query gained a filter. Final count: 0 High or Critical, 20 Moderate, 91 Low. The remaining Moderate findings are parameter-list length and complexity in small parsing methods, accepted for now.

## D-023: Recall matching is a scored text suggestion, never an action

The feed has one general product line per notice and no separate model, serial or lot fields, so matching can only compare words. `RecallMatchService` scores each active notice against each equipment model out of 100: 40 if the manufacturer's brand word appears, up to 40 for the share of model name words that appear, and 20 if a word for the model's category appears. Text is lower cased, punctuation and a few stop words are dropped, and a plural "s" is removed. Archived notices are skipped. Pairs at or above `Loan_Policy__mdt.Match_Threshold__c` (40, an invented demo value) become `Recall_Match__c` records in "Pending Review" with a plain-language reason for every part of the score.

Matching runs from the `Recall_Notice__c` trigger after insert, and after an update only if the title, product or archived flag changed. `Match_Key__c` (NID plus model Id) is a unique external ID, and an existing pair is never touched again, so re-importing a notice can never duplicate a match or reset a reviewer's decision. The threshold is deliberately low: a missed recall is worse than a match a reviewer rejects in a few seconds.

## D-024: Human review rules

Only a user with edit access to `Recall_Match__c` (the CareLoop Safety Reviewer permission set) can decide. Staff can read matches so they can see why an item is on hold. Confirm requires notes and a tick saying the official notice was opened and compared, and the review screen offers Confirm only when the notice has an official `https://recalls-rappels.canada.ca/` link. Reject requires notes. The match row is locked with `FOR UPDATE` and must still be "Pending Review", so two reviewers cannot both decide the same match; the second gets a clear message. Each decision records who, when and why.

## D-025: What a confirmed match does

In one transaction, in user mode: every item of that model that is not Retired goes to Safety Hold with a reason naming the recall and the reviewer; open reservations of those items are cancelled; and one high-priority follow-up Task is created per open loan or reservation, linked to the borrower and the loan, with the official link and a "not safety advice" line. Items on loan stay on loan until returned; a return of a held item completes the loan and keeps the item on Safety Hold (CheckoutService was changed for this). Releasing a hold is a manual staff decision and is out of scope for the demo.

## D-026: Demo notices without a public relay

Salesforce cannot call the relay until it has a public URL (docs/blocked.md B-001). For the demo, `RecallDemoNotices` is a static resource holding real relay output: the relay was run locally against the saved feed sample and one page was saved as is. `scripts/apex/load-demo-notices.apex` passes that page through the same `RecallImportService` path as a live sync, so matching runs exactly as it would after a real import.

Code Analyzer flags the Boolean `checkedOfficialNotice` parameter (AvoidBooleanMethodParameters). It stays: it is the reviewer's explicit statement, it is checked on the server, and the name says exactly what it means.

## D-027: Recall sync job, retries and "Needs Attention"

`RecallSyncJob` is a Queueable with callouts that fetches one relay page per job and chains the next page, up to 40 pages per run. One `Integration_Log__c` row per run carries the correlation ID, cursor, attempt count, records processed, error category, HTTP status and next attempt time. Timeout, Rate Limited and Server Error are retried with `AsyncOptions.MinimumQueueableDelayInMinutes`: the relay's Retry-After rounded up to whole minutes when present, otherwise 1, 2, 4 minutes, always between 1 and 10 (the platform maximum). After `Loan_Policy__mdt.Max_Callout_Attempts__c` attempts (3) the log becomes "Needs Attention" and nothing more is queued. Configuration, Client Error and Parse Error go straight to "Needs Attention" because waiting will not fix them. A Transaction Finalizer marks the log "Needs Attention" if the job dies with an unhandled exception, so a log can never be stuck in "Queued". Only one run is active at a time, and a late duplicate job for a finished run does nothing. A retried page is harmless because notices are upserted on NID (D-019).

Apex tests cannot chain one Queueable from another, so inside a running test job the next job's delay is recorded in a test-visible list instead of being enqueued. Each attempt is tested as its own job run. The real chain was run in careloop-dev (docs/results.md).

## D-028: Inbound inspection API

`POST /services/apexrest/careloop/v1/inspections` takes one message per request. Repeated messages: `Inspection__c.Message_Id__c` is a unique external ID; a known ID returns 200 "duplicate" with the original record and changes nothing, even if the content differs. Out-of-order messages: every inspection is stored for history, but it only updates the item when its `Inspected_At__c` is newer than the item's `Last_Inspection_At__c`; a late, older message returns 201 "stored_not_applied". Concurrent copies: the item row is locked with `FOR UPDATE` before the duplicate check, and a `DUPLICATE_VALUE` from the unique index is also treated as a duplicate.

Least privilege: the sender's user creates the inspection in user mode with the CareLoop Integration permission set (read items, create inspections, API enabled, no app or tabs). The service then writes `Applied__c` and the item's three last-inspection fields in system mode. The integration user has no edit access to items at all, so it cannot change an item's status through the standard API either. Inspection results do not change item status in this checkpoint; acting on a failed inspection is a flow in checkpoint 9.

## D-029: Callout errors that need a person are not retried

The first live run in careloop-dev showed that a missing External Credential parameter surfaces as a `CalloutException` ("Field Recall_Relay_Auth.ApiKey does not exist"), which the client classed as a Server Error and retried three times. Messages about a missing credential, a Named or External Credential, an unknown host or an unauthorized endpoint are now classed as Configuration and go straight to "Needs Attention". See docs/runbook.md RB-007.

## D-030: Reminder and inspection flows

**Overdue reminders.** A scheduled flow (`CareLoop_Overdue_Reminders`, daily at 07:00 in the org's default time zone, for every On Loan loan) calls an autolaunched subflow (`CareLoop_Loan_Reminder`) per loan. The subflow creates a task when the loan is overdue or due in `Loan_Policy__mdt.Reminder_Days_Before_Due__c` days, at most once a day (it stamps `Last_Reminder_On__c`), and returns an outcome. The split exists for testing: Apex cannot start a scheduled flow, but it can start the subflow with `Flow.Interview` and check the outcome.

**Inspection results.** A record-triggered after-save flow (`CareLoop_Inspection_Result`) runs when an inspection becomes Applied. A Pass returns an item that was waiting in Inspection (for example after a return) to Available. A Fail or Needs Repair takes an Available item out of circulation (Inspection) and creates a high-priority task for the item owner. Items on loan or on Safety Hold keep their status: a passed inspection never releases a recall hold. Late, older inspections are never Applied, so they never run the flow.

**Fault paths.** Every Get, Create and Update element has a fault connector to a "Log Fault" element that writes an `Integration_Log__c` with status Needs Attention, category Automation Fault, the interview GUID as the correlation ID and `$Flow.FaultMessage`. Support finds flow faults in the same Needs Attention list view as relay failures. Flows are tested through Apex (`CareLoopFlowsTest`), including the fault path.

## D-031: Checkout migration switch and rollback

One **Checkout** tab hosts `checkoutRouter`, which asks Apex for `FeatureManagement.checkPermission('CareLoop_LWC_Checkout')`. The custom permission comes from a separate permission set, CareLoop LWC Checkout Pilot, so the rollout is per user and rollback is removing an assignment, with no deployment. The check is not cached on the client, so a rollback takes effect on the next page load. Users without the permission see the Visualforce page in an iframe in the same tab, plus a link to open it in a new tab. Both screens call `CheckoutService`, so they cannot drift apart on rules; they record different checkout channels so adoption can be reported. The old Visualforce tab stays in the app for admins to compare.

## D-032: Printable agreement as a Visualforce PDF

`LoanAgreementPdf` uses `renderAs="pdf"` with the Loan standard controller and a small extension. Rendering a PDF is one of the remaining good uses of Visualforce, so it stays Visualforce after the checkout migration. The terms are invented demo text with a clear "not a legal document" banner. The query runs in user mode; a user without access sees "Loan not found, or you do not have access to it."

## D-033: Data volume and query tuning

**Volume.** 170,000 synthetic records (20,000 borrowers, 50,000 retired items, 100,000 returned loans) were loaded with Bulk API 2.0 upserts. That used 332 MB, about 66% of the 500 MB of data storage that this scratch org reports (older Salesforce documentation gives 200 MB for scratch orgs, so the limit was checked first; see docs/bulk-load.md). History items are Retired and history loans are Returned, so the staff screens and the reminder flow behave as before.

**Repeatable loads.** Each object is upserted on an external ID. Loans got a new `Source_Id__c` (unique external ID) for this. Running the loan load a second time updated all 100,000 rows and created none.

**Serial numbers.** Recall notices can list serial numbers, so looking an item up by serial must stay fast. Before tuning, `WHERE Serial_Number__c = ...` was a TableScan over 50,032 items (relative cost 0.677). Marking `Serial_Number__c` as an External ID makes Salesforce index it; the same query became an Index lookup (relative cost 0.000133). It is not marked unique: serial numbers are only unique per manufacturer. The index is used by a new read-only "Check serial numbers" step in the recall review panel.

**Accepted for now.** The reminder flow's `Status__c = 'On Loan'` filter is still a TableScan over 100,015 loans (relative cost 0.677, below the optimizer's limit of 1). A picklist cannot get a custom index from metadata; it needs a Salesforce Support request. The flow runs once a day, so this is accepted at this volume. At ten times the volume, the options are a Support index on `Status__c`, or archiving returned loans.

## D-034: Support drills

Four deliberate drills (relay failure, flow fault, missing permission, slow lookup) were run against the local relay and the scratch org, and each has a runbook entry (RB-008 to RB-011) and a regression test in `SupportDrillsTest`. Drills are labelled as drills everywhere: in the runbook, in the test names and in the one Integration Log a drill left in the org. Two real improvements came out of them: an access message that did not say what to do now names the permission set, and the runbook now notes that a drill input must match its regression test (a 15-character fake ID behaves like a real ID that matches nothing).

## D-035: Docs, screenshots and demo

**Screenshots.** `scripts/screenshots/capture.mjs` drives the Chrome already on the machine in headless mode over the DevTools protocol, so nothing new is installed; its profile folder lives on the external drive. It logs in through `frontdoor.jsp` with the CLI's session, which stays in memory and is never printed or saved. Lightning's synthetic shadow DOM hides components from `document.querySelector`, so the script uses the protocol's `DOM` domain with `pierce: true` to wait for content and to click. Each screenshot was checked by eye before it went into `docs/screenshots`: synthetic names only, and no username, org ID or org URL.

**Real rollback.** The checkout screenshots show the real switch: the pilot permission set was assigned for the LWC capture, and the assignment was deleted before the classic capture. This doubles as a manual check of the rollback that `CheckoutLwcControllerTest` covers.

**Two fixes found while capturing.** A missing space before the "Open it in a new tab" link (LWC templates drop the whitespace between text and an element; fixed with a margin class), and a sync failure message that mentioned `docs/runbook.md`, which Lightning turned into a link to an outside website. The message now names runbook entries instead (RB-012, asserted in `SupportDrillsTest`).

**Diagram.** The README uses a Mermaid diagram so it stays text, is diffable and renders on GitHub without an image file.

## D-036: Scratch orgs in CI with an External Client App

The CI job logs in to the Dev Hub with the JWT bearer flow through the `careloop-ci` External Client App. The first GitHub run failed at `sf org create scratch` with error C-1016 ("problem while attempting to configure and approve the Connected App for your org"). The Salesforce CLI source (`@salesforce/core`, `scratchOrgInfoGenerator.js` and `scratchOrgInfoApi.js`) shows why: when the Dev Hub login has a client ID and a private key, the CLI asks the scratch org signup to install that same client app in the new org and then logs in to the new org with JWT. The signup cannot do that with an External Client App.

The CLI reads `SF_SCRATCH_SIGNUP_CONNECTED_APP`. When it is set, the signup uses that app and the CLI logs in to the new scratch org with the signup's one-time auth code instead of JWT. The job sets it to `PlatformCLI`, the CLI's own built-in app. The Dev Hub login stays on the External Client App, no Connected App is created in the Dev Hub, and no extra secret is needed. Option not taken: creating a Connected App in the Dev Hub only for scratch orgs, which the project rules avoid.

## D-037: One automatic retry in CI, only for a stalled Apex test run

Twice on 2026-12-18 (runs 3 and 5 on pull request #1) the Apex test run in a new CI scratch org stopped making progress, while the same tests finish in about a minute in careloop-dev and in other CI runs. The cause is not known.

Decision: the CI Apex step retries the whole test run once, but only when the run's test queue has not finished after 15 minutes. Before the retry it records the queue status, the classes not completed and the elapsed time, and aborts the stalled run. A failed test, a missing test or a run that cannot start is never retried. If the retry also stalls, the job fails. The log and the job summary say when a retry happened.

Why: a stall gives no test result at all, so retrying it cannot hide a failing test. Retrying failures would. Running the whole suite again, not only the stalled classes, keeps the pass rule simple: one finished result must show every expected test ran and passed.

Cost: a stalled run can add up to 15 minutes to the job. The job timeout is 60 minutes and the Apex step's is 40.
