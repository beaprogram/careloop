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

Report both numbers. The deploy-and-test script now prints the test method count, the setup method count and how many tests come from `experiments/`. Results rows written before this was noticed use the CLI's `testsRan` number; that is stated in the README.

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
