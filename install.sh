#!/usr/bin/env bash
# pass-auto-sync installer: script + post-commit hook + background timer.
#
# shellcheck disable=SC2088 # "~/" is matched literally: it comes from core.hooksPath.
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
prefix="${PREFIX:-$HOME/.local/bin}"
store="${PASSWORD_STORE_DIR:-$HOME/.password-store}"
interval=600
service=auto
force=0
uninstall=0
bin_override=""
plist_label=com.themuuln.pass-auto-sync
plist="$HOME/Library/LaunchAgents/$plist_label.plist"
unit_dir="$HOME/.config/systemd/user"

usage() {
	cat <<EOF
Usage: $0 [options]

Options:
  --store PATH        pass store (default: \$PASSWORD_STORE_DIR or ~/.password-store)
  --prefix DIR        install the script here (default: \$PREFIX or ~/.local/bin)
  --bin PATH          use an existing pass-auto-sync binary instead of installing one
  --interval SECONDS  background sync interval (default: 600)
  --no-service        install only the script and the git hook
  --force             replace an existing post-commit hook (it is backed up)
  --uninstall         remove the script, the hook and the timer
  -h, --help          show this help
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--store) store="${2:?--store needs a path}"; shift 2 ;;
		--prefix) prefix="${2:?--prefix needs a path}"; shift 2 ;;
		--bin) bin_override="${2:?--bin needs a path}"; shift 2 ;;
		--interval) interval="${2:?--interval needs seconds}"; shift 2 ;;
		--no-service) service=none; shift ;;
		--force) force=1; shift ;;
		--uninstall) uninstall=1; shift ;;
		-h|--help) usage; exit 0 ;;
		*) printf 'unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[ -d "$store" ] || { printf 'error: no such directory: %s\n' "$store" >&2; exit 1; }
store="$(cd "$store" && pwd -P)"
git -C "$store" rev-parse --git-dir >/dev/null 2>&1 ||
	{ printf 'error: not a git repository: %s\n' "$store" >&2; exit 1; }

# Effective hooks directory: core.hooksPath wins if set (relative paths are
# relative to the worktree root, where git runs hooks), otherwise .git/hooks.
hooks_dir="$(git -C "$store" config --get core.hooksPath || true)"
if [ -n "$hooks_dir" ]; then
	case "$hooks_dir" in
		"~") hooks_dir="$HOME" ;;
		"~/"*) hooks_dir="$HOME/${hooks_dir#\~/}" ;;
	esac
	case "$hooks_dir" in
		/*) ;;
		*) hooks_dir="$store/$hooks_dir" ;;
	esac
else
	gitdir="$(git -C "$store" rev-parse --absolute-git-dir 2>/dev/null || true)"
	if [ -z "$gitdir" ]; then
		gitdir="$(git -C "$store" rev-parse --git-dir)"
		case "$gitdir" in
			/*) ;;
			*) gitdir="$store/$gitdir" ;;
		esac
	fi
	hooks_dir="$gitdir/hooks"
fi

if [ -n "$bin_override" ]; then
	bin="$bin_override"
else
	bin="$prefix/pass-auto-sync"
fi
hook="$hooks_dir/post-commit"

render_hook() {
	sed -e "s|__STORE__|$store|g" -e "s|__BIN__|$bin|g" "$root/hooks/post-commit"
}

if [ "$uninstall" = 1 ]; then
	if [ "$(uname -s)" = Darwin ] && [ -f "$plist" ]; then
		launchctl bootout "gui/$(id -u)/$plist_label" 2>/dev/null || true
		rm -f "$plist"
	fi
	if [ -f "$unit_dir/pass-auto-sync.timer" ]; then
		systemctl --user disable --now pass-auto-sync.timer 2>/dev/null || true
		rm -f "$unit_dir/pass-auto-sync.timer" "$unit_dir/pass-auto-sync.service"
		systemctl --user daemon-reload 2>/dev/null || true
	fi
	if [ -f "$hook" ] && render_hook | cmp -s - "$hook"; then
		rm -f "$hook"
	fi
	if [ -z "$bin_override" ]; then
		rm -f "$bin"
	fi
	printf 'pass-auto-sync uninstalled.\n'
	exit 0
fi

mkdir -p "$hooks_dir"
if [ -z "$bin_override" ]; then
	mkdir -p "$prefix"
	install -m 755 "$root/bin/pass-auto-sync" "$bin"
fi

tmp_hook="$(mktemp "${TMPDIR:-/tmp}/pass-auto-sync-hook.XXXXXX")"
trap 'rm -f "$tmp_hook"' EXIT
render_hook >"$tmp_hook"
chmod 755 "$tmp_hook"
if [ -e "$hook" ] && ! cmp -s "$tmp_hook" "$hook"; then
	if [ "$force" != 1 ]; then
		printf 'error: post-commit hook already exists: %s\n' "$hook" >&2
		printf 're-run with --force to back it up and replace it.\n' >&2
		exit 1
	fi
	backup="$hook.bak.$(date +%Y%m%d-%H%M%S)"
	cp -p "$hook" "$backup"
	printf 'backed up existing hook to %s\n' "$backup"
fi
install -m 755 "$tmp_hook" "$hook"

if [ "$service" = auto ]; then
	case "$(uname -s)" in
		Darwin) service=launchd ;;
		Linux) service=systemd ;;
		*) service=none ;;
	esac
fi

case "$service" in
	launchd)
		mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
		sed -e "s|__BIN__|$bin|g" \
			-e "s|__STORE__|$store|g" \
			-e "s|__INTERVAL__|$interval|g" \
			-e "s|__LOG__|$HOME/Library/Logs/pass-auto-sync.log|g" \
			"$root/launchd/com.themuuln.pass-auto-sync.plist.in" >"$plist"
		launchctl bootout "gui/$(id -u)/$plist_label" 2>/dev/null || true
		launchctl bootstrap "gui/$(id -u)" "$plist"
		;;
	systemd)
		mkdir -p "$unit_dir"
		sed -e "s|__BIN__|$bin|g" -e "s|__STORE__|$store|g" \
			"$root/systemd/pass-auto-sync.service" >"$unit_dir/pass-auto-sync.service"
		sed -e "s|__INTERVAL__|$interval|g" \
			"$root/systemd/pass-auto-sync.timer" >"$unit_dir/pass-auto-sync.timer"
		systemctl --user daemon-reload
		systemctl --user enable --now pass-auto-sync.timer
		;;
	none) ;;
esac

printf 'pass-auto-sync installed:\n  %s\n  %s\n' "$bin" "$hook"
case "$service" in
	launchd) printf '  %s (every %ss)\n' "$plist" "$interval" ;;
	systemd) printf '  %s (every %ss)\n' "$unit_dir/pass-auto-sync.timer" "$interval" ;;
esac
