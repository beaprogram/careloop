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

- One step and one terminal command at a time. State the working directory first. Wait for the user's output.
- Write multi-line files with `cat > file <<'EOF'` when the user runs the command.
- Ask before installing, creating accounts, deploying or pushing. The user enters all passwords and secrets.
- Never commit auth URLs, access tokens, keys or `.sf/` / `.sfdx/` folders.
- Work on feature branches with small commits. Never backdate or force-push.
- No em dashes in public text (README, docs, UI, commit messages).
