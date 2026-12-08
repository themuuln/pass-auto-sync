#!/usr/bin/env bash
# Integration tests for pass-auto-sync.
# Self-contained: fake HOME, throwaway pass store, local bare remote.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home"
mkdir -p "$HOME"
unset PASSWORD_STORE_DIR PASS_AUTO_SYNC_BIN PASS_AUTO_SYNC_RUNNING || true

store="$HOME/.password-store"
remote="$tmp/remote.git"
sync="$HOME/.local/bin/pass-auto-sync"
hook="$HOME/.config/git/hooks/post-commit"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
head_subject() { git -C "$1" log -1 --format=%s "${2:-main}"; }

git init -q --bare -b main "$remote"
git config --global user.email test@example.com
git config --global user.name Test
git config --global core.hooksPath "$HOME/.config/git/hooks"
git init -q --bare "$remote"
git init -q -b main "$store"
printf 'one\n' >"$store/entry.gpg"
git -C "$store" add -A
git -C "$store" commit -qm init
git -C "$store" remote add origin "$remote"

"$root/install.sh" --store "$store" --no-service >/dev/null
[ -x "$sync" ] || fail 'binary not installed'
[ -x "$hook" ] || fail 'hook not installed in core.hooksPath directory'
git -C "$store" push -q -u origin main

printf '== hook pushes after commit ==\n'
printf 'two\n' >"$store/second.gpg"
git -C "$store" add second.gpg
git -C "$store" commit -qm 'add second'
[ "$(head_subject "$remote")" = 'add second' ] || fail "hook did not push (remote head: $(head_subject "$remote"))"

printf '== sync pulls remote commits and pushes local ones ==\n'
git clone -q "$remote" "$tmp/other"
git -C "$tmp/other" config user.email other@example.com
git -C "$tmp/other" config user.name Other
printf 'three\n' >"$tmp/other/third.gpg"
git -C "$tmp/other" add third.gpg
git -C "$tmp/other" commit -qm 'add third'
git -C "$tmp/other" push -q origin main
"$sync"
[ -f "$store/third.gpg" ] || fail 'pull did not bring third.gpg'
[ "$(git -C "$store" rev-list --count origin/main..main)" = 0 ] || fail 'local ahead after sync'
[ "$(git -C "$store" rev-list --count main..origin/main)" = 0 ] || fail 'local behind after sync'

printf '== conflict aborts cleanly ==\n'
printf 'A\n' >"$store/conflict.gpg"
git -C "$store" add conflict.gpg
git -C "$store" commit -qm 'conflict A'
git -C "$tmp/other" pull -q --rebase origin main
printf 'B\n' >"$tmp/other/conflict.gpg"
git -C "$tmp/other" add conflict.gpg
git -C "$tmp/other" commit -qm 'conflict B'
git -C "$tmp/other" push -q origin main
printf 'C\n' >"$store/conflict.gpg"
git -C "$store" add conflict.gpg
git -C "$store" commit -qm 'conflict C' 2>/dev/null || true
if [ -d "$store/.git/rebase-merge" ] || [ -d "$store/.git/rebase-apply" ]; then
	fail 'rebase left in progress'
fi
[ -z "$(git -C "$store" status --porcelain)" ] || fail 'store not clean after aborted sync'
[ "$(head_subject "$remote")" = 'conflict B' ] || fail 'conflicting commit was pushed'

printf '== hook ignores other repositories ==\n'
git init -q -b main "$tmp/unrelated"
git -C "$tmp/unrelated" remote add origin "$remote"
before="$(git -C "$remote" rev-parse main)"
git -C "$tmp/unrelated" commit --allow-empty -qm 'unrelated commit'
[ "$before" = "$(git -C "$remote" rev-parse main)" ] || fail 'hook acted on an unrelated repository'

printf '== --bin reuses an existing binary ==\n'
home2="$tmp/home2"
bin2="$tmp/bin2/pass-auto-sync"
store2="$tmp/store2"
mkdir -p "$home2" "$(dirname "$bin2")"
cp "$sync" "$bin2"
chmod 755 "$bin2"
git init -q -b main "$store2"
HOME="$home2" "$root/install.sh" --store "$store2" --bin "$bin2" --no-service >/dev/null
if [ -e "$home2/.local/bin/pass-auto-sync" ]; then
	fail 'installer copied the binary despite --bin'
fi
grep -qF "$bin2" "$store2/.git/hooks/post-commit" || fail 'hook does not point at --bin'
HOME="$home2" "$root/install.sh" --store "$store2" --bin "$bin2" --uninstall >/dev/null
[ -x "$bin2" ] || fail 'uninstall removed an externally managed binary'
if [ -e "$store2/.git/hooks/post-commit" ]; then
	fail 'uninstall left the hook behind'
fi

printf 'all tests passed\n'
