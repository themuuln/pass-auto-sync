# Automatic password-store Git sync

## Intent

> Автомат арын синкийг нэмээд, алдаа гарсан үед дахин оролдох UX-ийг загварчил., also make this pull too

## Why

Password-store commits currently remain local until the user manually pushes. Devices also miss remote commits until they pull. A background bidirectional sync should keep routine changes flowing without blocking password operations, while making failures visible and recoverable without discarding encrypted entries.

## What Changes

- Add a `pass sync` extension with `enable`, `disable`, `status`, and `retry` commands.
- `enable` installs a repository-local Git `post-commit` hook path; the hook launches sync in the background after a commit.
- Background sync pulls remote changes and pushes local commits, with bounded retry/backoff for transient failures.
- Persist non-secret sync state under Git's per-worktree metadata so `pass sync status` can report last success, pending/retrying/failed state, and a concise cause.
- `pass sync retry` retries synchronously and reports actionable conflict/auth/network guidance. Never force-push or discard local work.

## Assumptions

- A1: The store uses the existing `pass` extension mechanism and its current configured upstream. Reversal cost: replace the extension entry point.
- A2: Background sync may use `git pull --rebase` only when the worktree is clean; conflicts stop retries and preserve Git's rebase state for explicit resolution. Reversal cost: switch to fast-forward-only and require manual rebase.
- A3: Automatic sync begins after local commits, not on an idle polling schedule; `pass sync retry` also pulls. Reversal cost: add a platform scheduler later.
- A4: Setup is explicit through `pass sync enable`, because changing local Git hook configuration should not happen as a side effect of installing tracked files. Reversal cost: auto-enable during setup.

## Non-goals

- No force push, automatic conflict resolution, credential setup, or remote changes.
- No periodic idle polling or platform-specific launch agent.
- No password content is copied into sync-state files or user-facing error text.

## Decisions

- Chosen: one Git `post-commit` hook invokes the extension; this covers `pass` mutations because the installed `pass` command commits each changed entry. Rejected: modify the installed `pass` executable or shell startup files; those are machine-local and outside this repository.
- Chosen: retry transient failures a bounded number of times, then retain a failure state and offer explicit retry. Rejected: an infinite background loop, which could hide persistent auth/configuration failures.
- Chosen: clean-tree rebase for pulling diverged histories. Rejected: force-push or silently prefer one device's encrypted file on conflict.

## Verification

- With a temporary local bare remote, a committed entry starts a detached sync; the remote gains the commit, and a remote-only commit is pulled.
- A simulated transient failure retries and eventually reports success; a persistent failure becomes visible through `pass sync status` and `pass sync retry`.
- A conflicting edit does not overwrite either side or force-push; the command reports the rebase state and recovery steps.
- Enable/disable changes only this repository's `core.hooksPath` and is reversible.

## Open questions

None.
