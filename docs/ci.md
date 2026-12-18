# Continuous integration

Workflow: `.github/workflows/ci.yml`. It runs on pull requests to `main` (and by hand with `workflow_dispatch`).

| Job           | What it does                                                                                                                                                                                                                                                    | Needs secrets |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------- |
| `static`      | Prettier check, ESLint on LWC, Jest with coverage, Salesforce Code Analyzer (fails on High or Critical)                                                                                                                                                         | No            |
| `relay`       | `mvn -B test` for `recall-relay/`                                                                                                                                                                                                                               | No            |
| `scratch-org` | Logs in to the Dev Hub with the JWT bearer flow, creates a 1-day scratch org, deploys `force-app`, runs all local Apex tests, uploads results, then deletes the scratch org with `if: always()` so it is removed even when a step fails or the run is cancelled | Yes           |

The scratch org job only runs for pull requests from this repository, because forks get no secrets. The Dev Hub allows 3 active and 6 new scratch orgs a day, so scratch orgs are never created on every push. The 1-day duration is a second safety net if deletion ever fails.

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
