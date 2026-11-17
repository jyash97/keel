# Security policy

Keel edits agent and shell config files, can stop processes and, in the opt-in lid-closed mode, runs a fixed
command as root after the macOS password prompt. Security reports are taken seriously.

## Reporting a vulnerability

Please **do not open a public issue**. Report it privately through GitHub:
**Security > Report a vulnerability** on this repository (GitHub private vulnerability reporting).

Include the version of Keel and macOS, what an attacker can do, and the steps to reproduce. You should get a reply
within a week. Once a fix is released, the report is credited in the release notes unless you prefer otherwise.

## Supported versions

Only the latest release gets security fixes.

## Scope

What Keel reads, writes and runs is listed in [docs/PRIVACY.md](docs/PRIVACY.md). Of particular interest:
the generated hook and status-line scripts, the shell startup block, the root command used by lid-closed mode
(`Sources/KeelCore/Awake`), and anything that stops processes, deletes a worktree folder (`DeletingFolders`) or moves files to the Trash.
