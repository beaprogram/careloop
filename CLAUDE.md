# CareLoop: rules for Claude Code

CareLoop is a demo Salesforce equipment-lending app with a recall safety loop. It is a learning and portfolio project, not client or production work.

## Disk and environment rules

- Every download, install and cache goes on the SSD, never the internal drive.
  - Tools: `/Volumes/PortableSSD/DevTools`
  - Caches: `/Volumes/PortableSSD/DevCache`
- Run `source /Volumes/PortableSSD/DevTools/careloop-env.sh` before any `sf`, `npm` or `mvn` command, including commands Claude runs itself. In Claude's Bash tool, chain it in the same call, for example `source /Volumes/PortableSSD/DevTools/careloop-env.sh && sf org list`.
- Salesforce CLI is the tarball install at `/Volumes/PortableSSD/DevTools/sf`. Do not use or suggest the `.pkg` installer or `npm -g`.
- Before installing anything, state the exact install path. If something can only go on the internal drive, stop and ask.
- Exception: Salesforce login files may stay in the home folder (`~/.sf`, `~/.sfdx`) and the Mac Keychain.
- Do not install the VS Code Salesforce extensions for now. They install to the internal drive by default.

## Working rules

- Build mode (set by the user on 2026-12-17): Claude runs commands itself, deploys to the scratch org `careloop-dev`, runs tests and commits on feature branches, then merges into `main` locally.
- Never do these without the user: push to GitHub, create a remote repo or deploy publicly; create accounts or enter passwords, keys or secrets; spend money; install anything on the internal drive; delete an org, delete anything outside this project, or rewrite Git history. Record them in `docs/blocked.md` instead.
- Record design decisions in `docs/decisions.md`. Record blocked work in `docs/blocked.md`.
- Never mark anything Done unless its tests passed. Never invent results: every number comes from a command that was run.
- Synthetic data only. No health information.
- Nothing about interviews, job applications, resumes or employers goes into this repo, its commits or commit messages.
- Never commit auth URLs, access tokens, keys or `.sf/` / `.sfdx/` folders.
- Work on feature branches with small commits. Never backdate or force-push.
- No em dashes in public text (README, docs, UI, commit messages).
