# Password-store Git sync

## ADDED Requirements

### Requirement: Bidirectional automatic sync
When automatic sync is enabled and a Git commit is created in the password store, the system MUST start a non-blocking sync that pulls the configured upstream and pushes local commits. It MUST NOT force-push or discard local changes.

#### Scenario: Local password change syncs
- **WHEN** a password-store operation creates a Git commit and the remote is reachable
- **THEN** background sync pulls upstream commits and pushes local commits without delaying the password-store command

#### Scenario: Remote-only commit is pulled
- **WHEN** the upstream has commits and the local branch can safely rebase onto it
- **THEN** background sync incorporates those commits and reports the resulting sync time

#### Scenario: Concurrent conflicting changes
- **WHEN** local and upstream commits conflict while rebasing
- **THEN** sync stops without force-pushing or discarding either change and exposes a recovery state

#### Scenario: Dirty worktree blocks pulling
- **WHEN** upstream has new commits and the password store has uncommitted or untracked changes
- **THEN** sync does not rebase over the worktree, does not discard those changes, and reports that pull was skipped

### Requirement: Bounded retry and recoverable status
Background sync MUST retry transient failures with bounded backoff. After retries are exhausted or a conflict occurs, it MUST preserve a concise status that can be queried and retried without exposing password contents.

#### Scenario: Temporary network failure
- **WHEN** a background network operation fails transiently and a later retry succeeds
- **THEN** the sync eventually completes and status reports success

#### Scenario: Persistent failure is surfaced
- **WHEN** bounded retries are exhausted
- **THEN** `pass sync status` reports the last failure and tells the user how to retry

#### Scenario: User retries
- **WHEN** the user runs `pass sync retry`
- **THEN** the extension attempts pull and push immediately and reports success or actionable recovery guidance

### Requirement: Explicit reversible hook setup
Enabling sync MUST configure only the current repository's Git hook path. Disabling sync MUST remove that configuration only when it still points to this feature's hook directory.

#### Scenario: Enable and disable
- **WHEN** the user enables then disables automatic sync
- **THEN** the repository-local hook configuration is installed then restored without changing global Git configuration

#### Scenario: Enabling from a linked worktree is refused
- **WHEN** the user runs `pass sync enable` from a linked worktree
- **THEN** the extension refuses to set the shared hook path and leaves repository configuration unchanged
