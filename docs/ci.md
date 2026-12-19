# Continuous integration

Workflow: `.github/workflows/ci.yml`. It runs on pull requests to `main` (and by hand with `workflow_dispatch`).

| Job           | What it does                                                                                                                                                                                                                                                                                                                      | Needs secrets |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------- |
| `static`      | Prettier check, ESLint on LWC, Jest with coverage, Salesforce Code Analyzer (fails on High or Critical)                                                                                                                                                                                                                           | No            |
| `relay`       | `mvn -B test` for `recall-relay/`                                                                                                                                                                                                                                                                                                 | No            |
| `scratch-org` | Logs in to the Dev Hub with the JWT bearer flow, creates a 1-day scratch org, deploys `force-app`, runs all local Apex tests, runs the README setup steps (`scripts/ci/check-readme-setup.sh`), uploads results, then deletes the scratch org with `if: always()` so it is removed even when a step fails or the run is cancelled | Yes           |

The scratch org job only runs for pull requests from this repository, because forks get no secrets. The Dev Hub allows 3 active and 6 new scratch orgs a day, so scratch orgs are never created on every push. The 1-day duration is a second safety net if deletion ever fails.

## How the Apex test step decides pass or fail

`scripts/ci/run-apex-tests.sh` runs the Apex tests. It does not trust the exit code of `sf apex run test --wait`, which is 0 when the wait runs out (docs/runbook.md RB-015).

1. It starts `RunLocalTests` and polls the run's `ApexTestQueueItem` records until every class is Completed, Failed or Aborted.
2. It fetches the finished result and runs `scripts/ci/check-apex-result.js`. That passes only when every `@IsTest` method and `@TestSetup` method in `force-app/main/default/classes` appears in the result, every test method passed, no other test ran and org-wide code coverage is at least 75% (the Salesforce minimum for a production deploy).
3. If the queue has not finished after 15 minutes, the run counts as stalled. The script writes `apex-results/attempt-1/stall-report.txt` (queue status, classes not completed, elapsed time) before the scratch org is deleted, aborts the queued classes and runs all tests once more. The log shows `RETRY` and the job summary says a retry was used.
4. A failed test is never retried. A second stall fails the step.

To try it against an org that has only `force-app` deployed: `scripts/ci/run-apex-tests.sh <org alias>`. `APEX_CLASSES_DIR`, `APEX_STALL_MINUTES` and `APEX_OUTPUT_DIR` change the defaults.

## Run logs

On 2026-12-18 the logs of runs 1 to 4 on pull request #1 were deleted because the login and scratch org steps printed the Dev Hub org ID and My Domain URL. The run records remain. Those steps now write their output to a file and print only a short status.

## Run the same checks locally

```
source /Volumes/PortableSSD/DevTools/careloop-env.sh   # this machine only: keeps caches on the SSD
scripts/ci/local-ci.sh
```

## One-time setup for the scratch org job (owner only)

These steps create credentials, so they are done by the project owner, not by automation. See docs/blocked.md (B-003).

1. Create a private key and a self-signed certificate on your own machine. Never commit them; `.gitignore` already excludes `*.key` and `*.crt`.

   ```
   openssl req -x509 -newkey rsa:2048 -nodes -keyout devhub.key -out devhub.crt -days 365 -subj "/CN=careloop-ci"
   ```

2. In the Dev Hub org, create an **External Client App** (not a Connected App) for CI. Enable OAuth, enable the JWT bearer flow, upload `devhub.crt`, and give it the `api` and `refresh_token, offline_access` scopes. Set it so admin-approved users are pre-authorized, and approve only the CI user. Follow the current Salesforce guide for authorizing an org with the JWT flow and External Client Apps.
3. In GitHub, add three repository secrets: `SF_DEVHUB_CLIENT_ID` (the app's consumer key), `SF_DEVHUB_USERNAME` (the Dev Hub username) and `SF_DEVHUB_JWT_KEY` (the full contents of `devhub.key`).
4. Open a pull request and check that all three jobs pass and that the scratch org is gone afterwards (`sf org list` in the Dev Hub).

The scratch org itself is logged in through the CLI's built-in app (`SF_SCRATCH_SIGNUP_CONNECTED_APP: PlatformCLI` in the workflow), because a scratch org signup cannot install an External Client App (error C-1016, docs/decisions.md D-036).

The login and scratch org steps write the CLI's output to a file (`--json`) and print only an error, because the human output names the Dev Hub org ID and its My Domain URL. GitHub masks the three secrets in the log either way.

The username and password OAuth flow is never used.
