#!/usr/bin/env bash
# dots-update.sh — check the end-4/dots-hyprland checkout for upstream updates and apply them.
#
# Shipped with the shell (scripts/dots-update.sh) so `Directories.scriptPath` finds it.
# Used by services/DotsUpdate.qml and the "Dotfiles" section of Settings → About.
#
#   dots-update.sh check       print a JSON summary of local vs. upstream state
#   dots-update.sh update      open a terminal running the guided update (update-run)
#   dots-update.sh update-run  the guided update itself (interactive, run inside a terminal)
#
# The checkout is auto-detected; override with II_DOTS_REPO=/path/to/dots-hyprland.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# scripts/ lives inside the live shell tree (~/.config/quickshell/ii)
LIVE="${II_LIVE_SHELL:-$(cd "$SCRIPT_DIR/.." && pwd)}"
REMOTE_BRANCH="main"
BACKUP_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/dots-update-backups"

say()  { printf '\033[1;36m::\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*"; }
err()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; }

# Find the dots checkout: the installer clones it to ~/.cache/dots-hyprland, manual
# installs usually land in ~/dots-hyprland. A candidate counts only if it is a git
# work tree that ships the setup script.
find_repo() {
    if [[ -n "${II_DOTS_REPO:-}" ]]; then
        printf '%s' "$II_DOTS_REPO"
        return 0
    fi
    local candidate
    for candidate in \
        "$HOME/.cache/dots-hyprland" \
        "$HOME/dots-hyprland" \
        "$HOME/.local/share/dots-hyprland" \
        "$HOME/.dots-hyprland" \
        "$HOME/.config/dots-hyprland"; do
        if [[ -f "$candidate/setup" && -d "$candidate/.git" ]]; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

# Remote to compare against: `upstream` when the user keeps a fork, else `origin`.
upstream_remote() {
    if git remote get-url upstream >/dev/null 2>&1; then
        printf 'upstream'
    else
        printf 'origin'
    fi
}

# ---------------------------------------------------------------- check
cmd_check() {
    local repo
    if ! repo=$(find_repo); then
        printf '{"ok":false,"error":"dots-hyprland checkout not found (set II_DOTS_REPO)"}\n'
        exit 1
    fi
    if ! command -v jq >/dev/null 2>&1; then
        printf '{"ok":false,"error":"jq is required to check for updates"}\n'
        exit 1
    fi
    cd "$repo" || exit 1

    local remote branch
    remote=$(upstream_remote)
    branch=$(git rev-parse --abbrev-ref HEAD 2>/dev/null)

    local local_sha local_subject local_date local_rel
    local_sha=$(git rev-parse --short=8 HEAD 2>/dev/null)
    local_subject=$(git log -1 --pretty=%s HEAD 2>/dev/null)
    local_date=$(git log -1 --date=format:'%Y-%m-%d %H:%M' --pretty=%ad HEAD 2>/dev/null)
    local_rel=$(git log -1 --pretty=%cr HEAD 2>/dev/null)

    local offline=false
    if ! timeout 25 git fetch --quiet "$remote" "$REMOTE_BRANCH" 2>/dev/null; then
        offline=true
    fi

    local remote_ref="$remote/$REMOTE_BRANCH"
    local remote_sha remote_subject remote_date remote_rel
    remote_sha=$(git rev-parse --short=8 "$remote_ref" 2>/dev/null)
    remote_subject=$(git log -1 --pretty=%s "$remote_ref" 2>/dev/null)
    remote_date=$(git log -1 --date=format:'%Y-%m-%d %H:%M' --pretty=%ad "$remote_ref" 2>/dev/null)
    remote_rel=$(git log -1 --pretty=%cr "$remote_ref" 2>/dev/null)

    local behind=0 ahead=0 dirty=0
    behind=$(git rev-list --count "HEAD..$remote_ref" 2>/dev/null || echo 0)
    ahead=$(git rev-list --count "$remote_ref..HEAD" 2>/dev/null || echo 0)
    dirty=$(git status --porcelain 2>/dev/null | wc -l)

    local commits_json='[]'
    if [[ "$behind" -gt 0 ]]; then
        commits_json=$(git log --pretty=format:'%h|%cr|%s' "HEAD..$remote_ref" 2>/dev/null \
            | head -n 12 \
            | jq -R -s 'split("\n") | map(select(length > 0) | split("|") | {sha: .[0], rel: .[1], subject: (.[2:] | join("|"))})')
    fi

    # Files present in the live shell but different from the checkout (local tweaks
    # that the installer would overwrite). Cheap enough on ~500 QML files.
    local drift=0
    if [[ -d "$LIVE" && -d "$repo/dots/.config/quickshell/ii" ]]; then
        drift=$(diff -rq "$repo/dots/.config/quickshell/ii" "$LIVE" 2>/dev/null | wc -l)
    fi

    jq -n \
        --arg repo "$repo" --arg branch "$branch" --arg remote "$remote" \
        --arg localSha "$local_sha" --arg localSubject "$local_subject" \
        --arg localDate "$local_date" --arg localRel "$local_rel" \
        --arg remoteSha "$remote_sha" --arg remoteSubject "$remote_subject" \
        --arg remoteDate "$remote_date" --arg remoteRel "$remote_rel" \
        --argjson behind "$behind" --argjson ahead "$ahead" --argjson dirty "$dirty" \
        --argjson drift "$drift" --argjson offline "$offline" \
        --arg checkedAt "$(date '+%Y-%m-%d %H:%M')" \
        --argjson commits "$commits_json" \
        '{ok: true, offline: $offline, repo: $repo, branch: $branch, remote: $remote,
          local: {sha: $localSha, subject: $localSubject, date: $localDate, rel: $localRel},
          upstream: {sha: $remoteSha, subject: $remoteSubject, date: $remoteDate, rel: $remoteRel},
          behind: $behind, ahead: $ahead, updates: ($behind > 0),
          dirtyWorkingTree: $dirty, liveDrift: $drift,
          commits: $commits, checkedAt: $checkedAt}'
}

# ---------------------------------------------------------------- update (spawn terminal)
cmd_update() {
    local self term="" candidate
    self="$(readlink -f "${BASH_SOURCE[0]}")"
    for candidate in "${TERMINAL:-}" kitty foot alacritty wezterm ghostty konsole xterm; do
        [[ -z "$candidate" ]] && continue
        if command -v "$candidate" >/dev/null 2>&1; then term="$candidate"; break; fi
    done
    if [[ -z "$term" ]]; then
        err "No terminal emulator found."
        exit 1
    fi
    local cmd="\"$self\" update-run; printf '\\n\\033[1;36mPress Enter to close\\033[0m\\n'; read -r _"
    case "$(basename "$term")" in
        kitty)    "$term" --title "dots update" -o confirm_os_window_close=0 bash -lc "$cmd" ;;
        alacritty) "$term" -t "dots update" -e bash -lc "$cmd" ;;
        wezterm)  "$term" start -- bash -lc "$cmd" ;;
        *)        "$term" -e bash -lc "$cmd" ;;
    esac
}

# ---------------------------------------------------------------- update (guided, in terminal)
cmd_update_run() {
    local repo
    if ! repo=$(find_repo); then
        err "dots-hyprland checkout not found. Set II_DOTS_REPO to its path."
        return 1
    fi
    cd "$repo" || return 1

    local remote branch behind ahead
    remote=$(upstream_remote)
    branch=$(git rev-parse --abbrev-ref HEAD)
    timeout 30 git fetch --quiet "$remote" "$REMOTE_BRANCH" || { err "Could not reach $remote. Check your connection."; return 1; }
    behind=$(git rev-list --count "HEAD..$remote/$REMOTE_BRANCH")
    ahead=$(git rev-list --count "$remote/$REMOTE_BRANCH..HEAD")

    say "Repository: $repo"
    say "Branch: $branch ($ahead local commit(s) not in $remote/$REMOTE_BRANCH)"
    if [[ "$behind" -eq 0 ]]; then
        say "Already up to date with $remote/$REMOTE_BRANCH."
        return 0
    fi
    say "$behind new commit(s) in $remote/$REMOTE_BRANCH:"
    git log --pretty='  %h %s' "HEAD..$remote/$REMOTE_BRANCH" | head -n 20
    printf '\n'
    read -r -p "Update now? [y/N] " answer
    [[ "$answer" =~ ^[yY]$ ]] || { say "Cancelled."; return 0; }

    mkdir -p "$BACKUP_DIR"
    local stamp backup
    stamp=$(date '+%Y%m%d-%H%M%S')
    backup="$BACKUP_DIR/dots-config-$stamp.tar.gz"
    say "Backing up the live shell and config to $backup"
    tar czf "$backup" -C "$HOME" \
        "${LIVE#$HOME/}" \
        .config/illogical-impulse/config.json \
        .config/hypr/custom 2>/dev/null || warn "Backup finished with warnings (some paths absent)."

    if [[ -n "$(git status --porcelain)" ]]; then
        say "Stashing local changes in the checkout"
        git stash push -m "dots-update $stamp" >/dev/null || { err "git stash failed"; return 1; }
    fi

    say "Merging $remote/$REMOTE_BRANCH into $branch"
    if [[ "$branch" == "$REMOTE_BRANCH" ]]; then
        git pull --ff-only "$remote" "$REMOTE_BRANCH" || { err "git pull --ff-only failed."; return 1; }
    else
        if ! git merge --no-edit "$remote/$REMOTE_BRANCH"; then
            git merge --abort 2>/dev/null
            err "Merge conflict. Resolve it manually; nothing was copied."
            return 1
        fi
    fi

    say "Copying files from the checkout into ~/.config (local files are kept)"
    ./setup exp-update --skip-notice --non-interactive --default-choice keep || {
        err "Installer failed. Restore with: tar xzf \"$backup\" -C \"$HOME\""
        return 1
    }

    printf '\n'
    say "Done. Backup: $backup"
    warn "Restart the shell (Super+Ctrl+R by default) to pick up the changes."
}

case "${1:-check}" in
    check)      cmd_check ;;
    update)     cmd_update ;;
    update-run) cmd_update_run ;;
    *)          echo "Usage: $0 {check|update|update-run}" >&2; exit 64 ;;
esac
