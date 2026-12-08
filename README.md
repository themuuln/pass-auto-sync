# pass-auto-sync

Automatic bidirectional git sync for [pass](https://www.passwordstore.org/), the standard unix password manager.

`pass` commits every change to the store's git repository, but it never pushes or pulls. This package adds:

- **push after every change**, via a guarded `post-commit` hook,
- **periodic pull + push**, via launchd (macOS) or a systemd user timer (Linux),
- **conflict safety**: encrypted `.gpg` blobs cannot be merged automatically, so a conflicting rebase is aborted and left for you to resolve, with both sides intact.

## Install

Requirements: `pass` with a git-backed store, `git` and `bash`.

### Homebrew

```sh
brew install themuuln/tap/pass-auto-sync
pass-auto-sync-setup          # installs the git hook + background timer
```

`pass-auto-sync-setup --uninstall` removes the hook and timer.

### From source

```sh
git clone https://github.com/themuuln/pass-auto-sync.git
cd pass-auto-sync
./install.sh
```

The installer:

1. installs `pass-auto-sync` to `~/.local/bin`,
2. installs a guarded `post-commit` hook into the store's effective hooks directory (respecting `core.hooksPath`),
3. installs and starts a launchd agent (macOS) or a systemd user timer (Linux) that syncs every 10 minutes.

If a different `post-commit` hook already exists, the installer refuses unless `--force` is given; with `--force` the old hook is backed up first. `./install.sh --uninstall` removes everything. See `./install.sh --help` for all options.

## How it works

```mermaid
flowchart LR
  A[pass insert/edit] --> B[git commit]
  B --> C[post-commit hook]
  T[launchd / systemd timer] --> S[pass-auto-sync]
  C --> S
  S --> F[git fetch]
  F --> D{remote moved?}
  D -- no --> P[git push]
  D -- yes --> R[git rebase]
  R -- conflict --> X[abort: manual resolution]
  R -- clean --> P
```

Runs are serialized with a lock, and the sync does nothing while the store has uncommitted changes (a `pass` operation may be mid-flight). It never force-pushes and never deletes entries.

## Configuration

| Variable | Default | Meaning |
|---|---|---|
| `PASSWORD_STORE_DIR` | `~/.password-store` | Store location |
| `PASS_AUTO_SYNC_REMOTE` | `origin` | Remote to sync with |
| `PASS_AUTO_SYNC_BRANCH` | current branch | Branch to sync |
| `PASS_AUTO_SYNC_BIN` | installed path | Script the hook runs |
| `PASS_AUTO_SYNC_VERBOSE` | `0` | `1` logs progress to stderr |

## Other devices

Run the same setup on every computer that uses the store; mobile pass clients that support git pull on demand. When both sides changed the same entry, the encrypted files differ and git cannot merge them. Where the sync reports a conflict:

```sh
pass git pull --rebase
# resolve the conflicting .gpg file (keep one version, or both under different names)
pass git add <resolved-entry>.gpg
pass git rebase --continue
pass git push
```

## Security notes

- Only the file contents are encrypted; file and directory names are visible in the git remote. That is how `pass` works.
- Use a **private** remote, as `pass` recommends.
- The hook only acts on the configured password store; in every other repository it is a no-op.

## Development

```sh
make lint   # shellcheck
make test   # self-contained integration tests (fake HOME + local bare remote)
```

## Credits

The push-on-commit pattern is widely used in the pass community. Background:

- <https://blog.beardhatcode.be/2021/05/pass-auto-push.html>
- <https://blog.strboul.com/posts/pass-sync-git>
- <https://lists.zx2c4.com/pipermail/password-store/2016-February/001995.html>

## License

MIT
