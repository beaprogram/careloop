# CareLoop runbook

Each entry records a problem, how it was diagnosed and how it was fixed. Entries marked "Real issue" happened during development. Entries marked "Drill" are deliberate exercises.

Placeholders: `<your-my-domain>` is your org's My Domain, `<devhub-alias>` is `careloop-devhub` in this project.

---

## RB-001: Scratch org creation fails with NotADevHubError

**Type:** Real issue (not a drill)

**Date:** 2026-12-17 (times are local, UTC-4)

**Area:** Salesforce CLI, Dev Hub authentication

### Symptom

Creating the first scratch org failed straight away:

```bash
sf org create scratch --target-dev-hub careloop-devhub --definition-file config/project-scratch-def.json --alias careloop-dev --set-default --duration-days 7 --wait 15
```

```text
Error (NotADevHubError): Parsing --target-dev-hub
        The specified org careloop-devhub is not a Dev Hub.
See more help with --help
```

### Timeline

| Time             | Event                                                                                                                                                     |
| ---------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| about 21:17      | First CLI login to the Developer Edition org with `--set-default-dev-hub`.                                                                                |
| after that login | `sf org list` showed `isDevHub: false`. A query on `ScratchOrgInfo` failed with `INVALID_TYPE`, so the Dev Hub objects were not available to the API yet. |
| before 21:25     | The Dev Hub page in Setup was checked again: Enable Dev Hub was switched on and the page was reloaded.                                                    |
| by 21:25         | `SELECT COUNT() FROM ScratchOrgInfo` succeeded, so Dev Hub was active in the org.                                                                         |
| 21:42            | Scratch org creation failed with `NotADevHubError`.                                                                                                       |
| 21:43            | Logged in again. The same create command then succeeded in 12.95 seconds.                                                                                 |

### Diagnosis

- The org itself was a working Dev Hub by 21:25, because the `ScratchOrgInfo` query succeeded.
- The CLI still reported `isDevHub: false` for the alias. The error says `Parsing --target-dev-hub`, so the CLI rejected the alias while reading the flag. The likely cause is that it used the org details saved at the first login, before Dev Hub was active. Logging in again fixed it, which supports this.
- The failed attempt did not use a daily scratch org allocation. After the one successful creation, `DailyScratchOrgs` showed 5 of 6 remaining.

### Fix

Log in again with the same alias so the CLI saves fresh org details. Run from the project folder:

```bash
sf org login web --alias careloop-devhub --instance-url https://<your-my-domain>.my.salesforce.com --set-default-dev-hub
```

After this login, `target-dev-hub` was set at project level (Local).

### Verify

```bash
sf data query --query "SELECT COUNT() FROM ScratchOrgInfo" --target-org <devhub-alias>
sf org list --json | jq '.result.devHubs[] | {alias, isDevHub}'
```

Expected: the query returns a count without `INVALID_TYPE`, and the alias shows `isDevHub: true`.

### Prevention

After enabling Dev Hub, run both checks in Verify before the first scratch org. If the query works but `isDevHub` is still `false`, log in again before creating scratch orgs.

---

## RB-002: Apex tests fail with "fields being inaccessible" on plain insert

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Apex, API version 68.0

### Symptom

All 11 tests in `CareLoopDataModelTest` failed in test setup:

```
System.DmlException: Operation failed due to fields being inaccessible on Sobject Equipment_Item__c, check errors on Exception or Result!
```

The failing line was a plain `insert items;` in `TestDataFactory`.

### Diagnosis

- The Apex Reference Guide says that from API version 67.0, Apex runs in user mode by default, so object and field permissions are enforced on database operations. In API 66.0 and earlier, system mode was the default.
- CareLoop classes use API 68.0. In a new scratch org the admin running the tests has no field-level access to newly deployed custom fields, so the plain insert was rejected.
- A second finding while seeding data: anonymous Apex cannot use system mode at all. `sf apex run` failed with `Cannot use SYSTEM_MODE access level in anonymous execution of Apex.`

### Fix

- Every query and DML statement now states its access mode (decision D-001). Test setup uses `as system`. Permission tests run as a test user with `AccessLevel.USER_MODE` on purpose.
- Added the CareLoop Admin permission set so seed scripts can run in user mode. Assign it before running `scripts/apex/seed.apex`.

### Verify

```
sf apex run test --target-org careloop-dev --test-level RunLocalTests --code-coverage --wait 30
```

Expected: all tests pass.

### Prevention

Code review checks that new queries and DML declare an access mode. Code Analyzer rules for CRUD and FLS run in CI (checkpoint 6).

---

## RB-003: npm install fails with ERESOLVE on a fresh Salesforce DX project

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Node tooling

### Symptom

`npm install` stopped with `ERESOLVE unable to resolve dependency tree`. The report said `peer eslint@"^7.5.0 || ^8.0.0 || ^9.0.0" from @babel/eslint-parser`, while the project asked for `eslint@^10.16.0`.

### Diagnosis

The generated `package.json` asks for eslint 10, but `@lwc/eslint-plugin-lwc` needs `@babel/eslint-parser`, which does not support eslint 10 yet.

### Fix

Pin eslint to `^9.39.0` in `package.json` (decision D-012). Do not use `--force` or `--legacy-peer-deps`, which hide the conflict.

### Verify

`npm install` finishes and `npx eslint --version` prints a 9.x version.

---

## RB-004: Script gets 401 INVALID_AUTH_HEADER with the token from sf org display

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Salesforce CLI, scripts

### Symptom

The first version of the concurrency script read `accessToken` from `sf org display --json` and every REST call returned `401 INVALID_AUTH_HEADER`.

### Diagnosis

Salesforce CLI 2.162.7 redacts the access token in `sf org display` output. The value was a placeholder, not a session token.

### Fix

The script now gets a connection from the existing CLI login through `@salesforce/core` (`Org.create(...).getConnection()` and `refreshAuth()`). The token stays in memory.

### Verify

`node scripts/concurrency/reserve-race.mjs --org careloop-dev --rounds 1 --concurrency 5` prints a result line with `"pass":true`.

---

## RB-005: Deploy fails with "no FlowDefinition named CareLoop_Intake;" after formatting

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Prettier, metadata XML

### Symptom

After running Prettier, the deploy failed on both permission sets:

```
In field: flow - no FlowDefinition named CareLoop_Intake; found
```

### Diagnosis

The permission set file now had `CareLoop_Intake;` on its own line inside `<flow>`. The Prettier XML plugin formats the text of an element as embedded code when the element name matches a Prettier parser name, and `flow` is the name of Prettier's Flow (typed JavaScript) parser. The text was formatted as a JavaScript statement, which added the semicolon.

### Fix

`.prettierrc` turns off `embeddedLanguageFormatting` for `**/*.xml`. Regenerate or restore the affected files.

### Verify

`npx prettier --write "force-app/**/*.xml"` leaves `<flow>CareLoop_Intake</flow>` unchanged, and the deploy succeeds.

### Prevention

The pre-commit hook runs Prettier on every commit, so this fix also protects future commits.

## RB-006: "Tests ran" from the CLI is higher than the number of test methods

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Apex test reporting

### Symptom

`sf apex run test --result-format json` reported `testsRan: 75`, but the `tests` array in the same output listed 67 test methods.

### Diagnosis

The JSON has a separate `setup` array with one entry per `@TestSetup` method (8 at the time). The summary's `testsRan` and `passing` count those setup methods as well.

### Fix

Report both numbers. The deploy-and-test script now prints the test method count, the setup method count and how many tests come from `experiments/`. Results rows written before this was noticed use the CLI's `testsRan` number; that is stated in docs/results.md.

### Verify

`jq '.result.tests | length, (.result.setup | length)'` on the JSON gives 67 and 8, which add up to 75.

### Prevention

Every new Results row gives test methods and setup methods separately.

## RB-007: Recall sync retries a problem that retrying cannot fix

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Recall sync, Named Credential

### Symptom

The first `RecallSyncJob` run in the scratch org ended as "Needs Attention" after 3 attempts over 3 minutes. Every attempt failed with `Relay call failed: Field Recall_Relay_Auth.ApiKey does not exist. Check spelling.` and Error Category "Server Error".

### Timeline (UTC)

- 03:00:20 run started, attempt 1 failed, retry queued for 1 minute later
- attempt 2 failed, retry queued for 2 minutes later
- 03:03:21 attempt 3 failed, log set to "Needs Attention"

### Diagnosis

The relay API key has not been entered yet (docs/blocked.md B-002), so the External Credential has no `ApiKey` value. Salesforce reports that as a `CalloutException` before any HTTP request is sent. The client treated every `CalloutException` other than a timeout as a temporary server problem.

### Fix

`RecallRelayClient.calloutCategory` classes messages about a missing credential, a Named or External Credential, an unknown host or an unauthorized endpoint as Configuration, which is not retried.

### Verify

A new run after the deploy ended after 1 attempt with Error Category "Configuration" and the message "Not retried". Regression tests: `RecallRelayClientTest.calloutFailuresAreClassified`, `RecallRelayClientTest.missingCredentialIsAConfigurationError` and `RecallSyncJobTest.missingCredentialIsNotRetried`, which use the real error text.

### What to check when a recall sync needs attention

1. Open the log in the Integration Logs tab, Needs Attention list view. Note the Correlation ID, Error Category and HTTP Status.
2. Configuration: check the `Recall_Relay` Named Credential URL, the `Recall_Relay_Auth` principal's `ApiKey`, and that the running user has the Safety Reviewer or Admin permission set (principal access).
3. Rate Limited or Server Error after all attempts: check the relay's health endpoint and its log for the same Correlation ID.
4. Parse Error: save the relay response for that Correlation ID and compare it with docs/relay-contract.md.
5. After fixing the cause, start a new run: `RecallSyncJob.start()`. Notices already imported are kept.

## Support drills

The entries below are **deliberate exercises**, not incidents. Each one was run on 2026-12-17 against the local relay or the `careloop-dev` scratch org, and each has a regression test in `SupportDrillsTest`.

## RB-008: Drill: the relay is rate limiting, failing, slow or down

**Type:** Drill (deliberate exercise)
**Area:** recall-relay, RecallSyncJob

### How the drill was run

The relay was started locally with `RELAY_SIMULATE=true` and a 3 second simulated delay, and called with `X-Relay-Simulate` and a known `X-Correlation-Id`:

| Simulated | Relay answer                     | Time     | Relay log line                                              |
| --------- | -------------------------------- | -------- | ----------------------------------------------------------- |
| nothing   | 200                              | 28 ms    | `GET /api/v1/notices status=200 correlationId=drill-none-1` |
| 429       | 429, `Retry-After: 30`           | 21 ms    | `... status=429 correlationId=drill-429-1`                  |
| 500       | 500                              | 21 ms    | `... status=500 correlationId=drill-500-1`                  |
| timeout   | 504 after the delay              | 3,025 ms | `... status=504 correlationId=drill-timeout-1`              |
| no key    | 401                              |          |                                                             |
| stopped   | connection refused (curl exit 7) |          |                                                             |

### What support sees in Salesforce

- 429, 500, 503, 504 and timeouts: the Integration Log shows "Retrying" with the next attempt time, then "Needs Attention" after 3 attempts, with the HTTP status and "See docs/runbook.md".
- 401 or 403: "Needs Attention" at once, category Configuration.
- Relay unreachable or not configured: see RB-007.

### Diagnosis

1. Integration Logs tab, Needs Attention list view. Copy the Correlation ID.
2. Search the relay log for `correlationId=<that ID>`. The relay logs one line per request with the status it returned.
3. 429: the relay asked for a pause; the job already waited for Retry-After. Repeated 429s mean the schedule runs too often.
4. 5xx or 504: check `GET /actuator/health` on the relay and its log around that time.

### Fix and verify

Fix the relay, then start a new run with `RecallSyncJob.start()`. Imports are upserts on NID, so pages that were already imported are harmless to fetch again. Verify that the new log ends "Succeeded".

### Regression tests

`SupportDrillsTest.rb008RelayDownEndsInNeedsAttentionWithARunbookPointer`, `SupportDrillsTest.rb008SlowRelayIsRetried`, plus the relay's `NoticesApiTest` simulation tests.

## RB-009: Drill: a flow fails

**Type:** Drill (deliberate exercise)
**Area:** CareLoop Loan Reminder flow

### How the drill was run

In `careloop-dev`, anonymous Apex started `CareLoop_Loan_Reminder` with the record ID `not-an-id`. The flow took its fault path, returned outcome `FAULT` and wrote an Integration Log: status Needs Attention, category Automation Fault, operation "Flow: Loan reminder", correlation ID = the flow interview GUID. The message was the platform's fault text, including `invalid ID field: not-an-id`. The drill log's message was then prefixed with "DRILL 2026-12-17" so nobody mistakes it for a real fault.

A first attempt used `drill-not-an-id`. That string is 15 characters long, the length of a Salesforce ID, so the flow's lookup simply found no loan and the flow ended normally with "No reminder". That is also correct behaviour; it is noted here because a drill must use the same input as its regression test.

### Diagnosis

1. Integration Logs, Needs Attention, operation starting with "Flow:". Read the message: it names the element that failed ("look up records", "create records", "update records") and the platform error.
2. For a record-triggered flow, the failing record is usually named in the message. For the reminder flow, the scheduled run passes one loan at a time.
3. Setup, Paused and Failed Flow Interviews shows interviews that failed without a fault path. CareLoop flows have fault paths on every data element, so they should not appear there.

### Fix and verify

Fix the data or the flow. For the reminder flow, run it again for that loan: `Flow.Interview.createInterview('CareLoop_Loan_Reminder', new Map<String, Object>{'recordId' => '<loan id>'}).start();` and check the outcome. Close the log by setting its status to Succeeded with a note.

### Regression test

`SupportDrillsTest.rb009FlowFaultIsLoggedForSupport` (and `CareLoopFlowsTest.reminderFaultIsLogged`).

## RB-010: Drill: a user is missing a permission set

**Type:** Drill (deliberate exercise)
**Area:** permission sets

### How the drill was run

An Apex test user with no CareLoop permission set called each entry point: the checkout, the recall review screen and the inspections API. Each answered with a message naming the permission set to ask for, and the API answered 403.

While running the drill, one message was found that did not say what to do: the reviewer's serial number check said only "You do not have access to equipment items." It now adds "Ask an admin for the CareLoop Staff permission set."

### Diagnosis

Check what the user has (in `careloop-dev` this returned CareLoop_Admin, CareLoop_Safety_Reviewer and CareLoop_Staff for the CLI user):

```sh
sf data query --target-org careloop-dev --query "SELECT PermissionSet.Name FROM PermissionSetAssignment WHERE Assignee.Username = '<username>' AND PermissionSet.Name LIKE 'CareLoop%'"
```

| Task                                      | Permission sets                              |
| ----------------------------------------- | -------------------------------------------- |
| Front desk: search, reserve, check out    | CareLoop Staff                               |
| Review recall matches, place safety holds | CareLoop Staff + CareLoop Safety Reviewer    |
| New checkout screen (pilot)               | CareLoop Staff + CareLoop LWC Checkout Pilot |
| Inspection tool (API only)                | CareLoop Integration only                    |
| Seed scripts and bulk loads               | CareLoop Admin                               |

### Fix and verify

Assign the missing permission set (`sf org assign permset --name <name> --on-behalf-of <username>`), then have the user reload the page. Do not give the integration user anything beyond CareLoop Integration.

### Regression test

`SupportDrillsTest.rb010MissingPermissionGivesAnActionableMessage`.

## RB-011: Drill: a lookup is slow at volume

**Type:** Drill (deliberate exercise)
**Area:** query performance

### How the drill was run

With 50,032 items loaded (docs/bulk-load.md), the item lookup by serial number was measured with the Query Plan before the field was indexed: TableScan, relative cost 0.677, median round trip 115 ms. After making `Serial_Number__c` an External ID: Index, relative cost 0.000133, median 57 ms (docs/results/query-plan-*-2026-12-17.json).

### Diagnosis

1. Run `node scripts/perf/query-plan.mjs --org <alias> --label check` or use the Query Plan tool in the Developer Console.
2. A leading operation of TableScan with a relative cost near or above 1 means the filter cannot use an index.
3. Check whether the filtered field is indexed: Id, Name, lookups, External ID and unique fields are; most other custom fields are not.

### Fix and verify

Make the filter selective on an indexed field (for text fields, mark them External ID), avoid leading `%` wildcards and negative filters, then run the query plan again. Other fields need a custom index from Salesforce Support.

### Regression tests

`SupportDrillsTest.rb011IndexedLookupFieldsStayIndexed` fails if someone removes the External ID flag; `SupportDrillsTest.rb011SerialLookupIsOneBoundedQuery`.

## RB-012: Log messages linked to an outside website

**Type:** Real issue (not a drill)
**Date:** 2026-12-17
**Area:** Integration Log messages, Lightning

### Symptom

While taking screenshots, the Needs Attention list view showed the text `docs/runbook.md` inside log messages as a link. `.md` is a real top-level domain, so Lightning's automatic linking pointed at `runbook.md`, a website outside Salesforce. Support staff could follow it by accident.

### Fix

`RecallSyncJob` now writes "See the CareLoop runbook, entries RB-007 and RB-008, for what to check." with no file name. The message on the drill log in careloop-dev was changed the same way.

### Verify

`SupportDrillsTest.rb008RelayDownEndsInNeedsAttentionWithARunbookPointer` checks the new text and that the message contains no `.md`. Older logs written before the fix keep their original text.

### Prevention

Do not put file names with domain-like extensions (`.md`, `.io`, `.ai`, `.sh`) in text that Lightning displays. Refer to runbook entries by ID.

## RB-013: An Apex test fails only between 04:00 and 08:00 UTC

**Type:** Real issue (not a drill)
**Date:** 2026-12-18
**Area:** Apex tests, time zones

### Symptom

A full test run from `main` at 04:30 UTC had 1 failure: `IntakeFlowTest.createsNewBorrowerAndReserves`, "Expected: 2027-01-07, Actual: 2027-01-08". The same test passed in every earlier run.

### Diagnosis

The test users from `TestDataFactory` are in America/Halifax. The user running the tests is in America/Los_Angeles, the scratch org default. `Date.today()` uses the running user's time zone. The test built the due date inside `System.runAs` (Halifax, already 2026-12-18) and compared it outside (Los Angeles, still 2026-12-17). The flow was correct.

### Fix

The test now keeps the due date it sent to the flow and compares against that value, so both dates come from the same user.

### Verify

`sf apex run test --test-level RunLocalTests` at 04:31 UTC, inside the failing window: 127 of 127 passed.

### Prevention

In a test, read `Date.today()` or `Datetime.date()` in the same user context as the code under test, or compare with the value that was passed in. Run tests at least once between 04:00 and 08:00 UTC after adding date assertions.

### Second occurrence (2026-12-18, found by CI)

The third GitHub Actions run failed `InspectionServiceTest.newInspectionIsStoredAndApplied` the same way ("Expected: 2026-12-17, Actual: 2026-12-18"). `InspectionService` stores `inspectedAt.date()` in the calling user's time zone (the integration test user, Halifax), while the test computed `at.date()` as the user running the tests (Los Angeles). The inspection time is two hours before now, so the window for this test is 06:00 to 10:00 UTC, which the earlier run at 04:31 missed. The original test failed again in careloop-dev at 06:23 UTC (7 passed, 1 failed). The test now computes the expected date inside the same `System.runAs` block. Full run at 06:23 UTC: 127 of 127 passed. A search of every test class found no other `.date()` comparison across user contexts.

## RB-014: A test passes in careloop-dev but fails in a fresh CI scratch org

**Type:** Real issue (not a drill)
**Date:** 2026-12-18
**Area:** Apex tests, CI

### Symptom

The first GitHub Actions run with a working scratch org had 1 failure out of 124: `SupportDrillsTest.rb011SerialLookupIsOneBoundedQuery`, `System.QueryException: No such column 'Serial_Number__c' on entity 'Equipment_Item__c'`. The same test passed in careloop-dev.

### Diagnosis

`EquipmentItemSelector.bySerialNumbers` queries in user mode. The test called it as the user running the tests. In careloop-dev that user has the CareLoop permission sets, so the field was visible. In a new scratch org the admin has none, and in user mode a field you cannot read reports as "No such column".

### Fix

The test now calls the selector inside `System.runAs(TestDataFactory.reviewerUser())`, the user who runs serial checks in the app. Nothing about the assertion changed: still exactly one query and three items found.

### Verify

`sf apex run test --class-names SupportDrillsTest` in careloop-dev: 6 of 6 passed. The next GitHub Actions run is the check in a fresh org.

### Prevention

A test that reaches user-mode code must run it as a test user from `TestDataFactory`, never as the user running the tests. CI in a fresh scratch org catches this; careloop-dev cannot, because its admin has every CareLoop permission set.

## RB-015: CI marks the Apex job as passed when the test run never finished

**Type:** Real issue (not a drill)
**Date:** 2026-12-18
**Area:** GitHub Actions, Salesforce CLI

### Symptom

Run 5 on pull request #1 showed all three jobs green. The "Run Apex tests" step took exactly 30 minutes and printed only `Run "sf apex get test -i <id> ..." to retrieve test results`. The `apex-results` artifact held only `test-run-id.txt`.

### Timeline (UTC)

- 06:34:46: `sf apex run test --wait 30` started in the CI scratch org.
- 07:04:50: the wait ran out; the CLI exited 0 and the step passed.
- 07:04:55: the workflow deleted the scratch org, so the results were lost.

Run 3 stalled the same way earlier the same day. There the run did finish after 24 minutes, with one test failing as "Your request exceeded the time limit for processing" and a run time of 0 ms: the platform never ran it. Runs 2 and 4 finished their tests in about a minute.

### Diagnosis

`sf apex run test` treats a wait timeout as a normal exit, not a failure. The workflow trusted the exit code. Why a run stalls in a new scratch org is not known yet; the same tests have never stalled in careloop-dev.

### Fix

First version (not run on GitHub): the step checked for a finished result file with `summary.outcome` equal to `Passed`, and listed the classes still queued when there was none.

Current version: `scripts/ci/run-apex-tests.sh` (docs/ci.md). It no longer relies on `--wait`. It polls the test queue, and on a finished run it checks the result against the source: every `@IsTest` and `@TestSetup` method in `force-app` must appear, every test method must pass and nothing else may run. A run whose queue has not finished after 15 minutes is a stall: the script records the queue status, the classes not completed and the elapsed time before the scratch org is deleted, aborts the run and starts it once more. A failed test is never retried, and a second stall fails the step (docs/decisions.md D-037).

Checked locally before pushing:

- Result checker: the run 4 result passes (112 test methods and 12 setup methods expected, all ran). The run 3 result fails (2 failed tests, 2 expected tests that never ran). Edited copies of the run 4 result with one test missing, one setup missing, one test listed twice or one test failed all fail.
- Script with a stand-in `sf`: pass (exit 0), failed test (exit 1, no retry), one stall then a pass (exit 0, retry shown), two stalls (exit 1), run not started (exit 1).
- Script against careloop-dev: with a 0-minute stall limit it wrote both stall reports, aborted both runs (queue items set to Aborted) and failed. With the default limit it passed: 115 test methods and 12 setup methods (careloop-dev also has the `experiments` test class), matching the CLI's 127 tests ran.

Run 6 on GitHub (2026-12-18, 15:07 UTC): all three jobs passed, the queue finished after 4 minutes 1 second with no stall and no retry, and the checker found all 112 test methods and 12 setup methods. But it reported 0% org-wide coverage, where run 4 reported 95%. Cause: the script started the run without `--code-coverage`, and the CLI then asks the org to skip coverage (`skipCodeCoverage: !flags['code-coverage']` in `@salesforce/plugin-apex`). careloop-dev still showed 93% because it keeps coverage from earlier runs. Fix: pass `--code-coverage` when starting the run, and the checker now also fails when coverage is missing or below 75%. The new checker fails the run 6 result.

Found while checking that fix: careloop-dev refused `RunLocalTests` with `UNKNOWN_EXCEPTION` while a single class still started. It had queued 494 test classes in 24 hours, and the platform allows the greater of 500 or 10 (20 in newer docs for Developer Edition and sandboxes) times the number of test classes per 24 hours. A CI scratch org starts at zero and queues 21 per attempt, so this does not affect CI.

### Prevention

Never trust only the exit code of a command that can stop waiting. Check its output for a finished result.
