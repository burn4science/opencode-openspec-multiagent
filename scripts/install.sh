#!/usr/bin/env bash
# Derive this machine's OpenCode configuration from the hub repo.
#
# The repo is the single source of truth. This script makes the canonical
# global paths point into it with symlinks and copies nothing. Run it after
# every fresh clone and it stays safe to run again.
#
#   scripts/install.sh            install or repair the symlinks
#   scripts/install.sh --yes      replace conflicting real files without asking
#   scripts/install.sh --check    report the state, change nothing
#   scripts/install.sh --help
#
# Canonical paths, relative to the config directory (default ~/.config/opencode):
#
#   AGENTS.md     -> <repo>/AGENTS.md
#   agents        -> <repo>/agents
#   skills        -> <repo>/skills
#   opencode.json -> <repo>/opencode/opencode.json
#   plugins       -> <repo>/opencode/plugins
#
# `cli.json` is the exception. The running OpenCode TUI owns that file and
# rewrites it from memory, so a symlink there is reverted within milliseconds.
# The installer seeds it from <repo>/opencode/cli.json only when it is absent
# and never touches a file that already exists.
#
# Existing symlinks are re-pointed silently; a real file or directory is only
# replaced after an explicit confirmation. Everything else in the config
# directory is left alone.
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"

ASSUME_YES=false
CHECK_ONLY=false

# source path inside the repo, then target name inside the config directory
LINKS=(
  "AGENTS.md:AGENTS.md"
  "agents:agents"
  "skills:skills"
  "opencode/opencode.json:opencode.json"
  "opencode/plugins:plugins"
)

# Seeded files: written from the repo only when absent, never overwritten
SEEDS=(
  "opencode/cli.json:cli.json"
)

usage() {
  sed -n '2,/^set -euo/{/^#/!d;s/^# \{0,1\}//;p}' "${BASH_SOURCE[0]}"
}

log() { printf '%s\n' "$*"; }

conflicts=0
changed=0
problems=0

# Confirm replacing a real file or directory that is not ours.
confirm_replace() {
  local target=$1
  if $ASSUME_YES; then
    return 0
  fi
  if [ ! -t 0 ]; then
    log "conflict: $target is a real file, refusing to replace it without confirmation"
    return 1
  fi
  local answer
  printf 'conflict: %s exists and is not a symlink into the repo. Replace it? [y/N] ' "$target"
  read -r answer || answer=""
  case "$answer" in
    y | Y | yes | YES) return 0 ;;
    *) return 1 ;;
  esac
}

link_one() {
  local source_rel=$1 target_name=$2
  local source="$REPO_DIR/$source_rel"
  local target="$CONFIG_DIR/$target_name"

  if [ ! -e "$source" ]; then
    log "error: missing in checkout: $source_rel"
    problems=$((problems + 1))
    return
  fi

  if [ -L "$target" ]; then
    if [ "$(readlink -f "$target")" = "$(readlink -f "$source")" ]; then
      $CHECK_ONLY || log "ok: $target_name"
      return
    fi
    if $CHECK_ONLY; then
      log "stale: $target_name points at $(readlink "$target")"
      changed=$((changed + 1))
      return
    fi
    ln -sfn "$source" "$target"
    log "re-pointed: $target_name"
    changed=$((changed + 1))
    return
  fi

  if [ -e "$target" ]; then
    if $CHECK_ONLY; then
      conflicts=$((conflicts + 1))
      log "conflict: $target_name is a real file"
      return
    fi
    if confirm_replace "$target"; then
      # Unlink the file itself. A directory is only removed when it is empty;
      # a non-empty one is a genuine conflict that must be resolved by hand.
      if [ -d "$target" ]; then
        if ! rmdir -- "$target" 2>/dev/null; then
          log "conflict: $target is a non-empty directory; move it aside first"
          conflicts=$((conflicts + 1))
          return
        fi
      else
        command rm -f -- "$target"
      fi
    else
      conflicts=$((conflicts + 1))
      return
    fi
  fi

  ln -s "$source" "$target"
  log "linked: $target_name"
  changed=$((changed + 1))
}

seed_one() {
  local source_rel=$1 target_name=$2
  local source="$REPO_DIR/$source_rel"
  local target="$CONFIG_DIR/$target_name"

  if [ ! -e "$source" ]; then
    log "error: missing in checkout: $source_rel"
    problems=$((problems + 1))
    return
  fi

  # A live file belongs to the application; never replace or re-point it.
  if [ -e "$target" ] || [ -L "$target" ]; then
    $CHECK_ONLY || log "ok: $target_name (present)"
    return
  fi

  if $CHECK_ONLY; then
    log "missing: $target_name would be seeded"
    changed=$((changed + 1))
    return
  fi
  # The TUI may write this file at any moment, so copy instead of linking it.
  command cp -- "$source" "$target"
  log "seeded: $target_name"
  changed=$((changed + 1))
}

while [ $# -gt 0 ]; do
  case "$1" in
    -y | --yes) ASSUME_YES=true ;;
    -n | --check | --dry-run) CHECK_ONLY=true ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      log "error: unknown argument: $1"
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [ ! -d "$REPO_DIR/agents" ] || [ ! -d "$REPO_DIR/skills" ] || [ ! -d "$REPO_DIR/opencode" ]; then
  log "error: $REPO_DIR does not look like the hub repo (agents/, skills/, opencode/ missing)"
  exit 1
fi

# The compatibility tree ~/.agents must be this very checkout, otherwise
# OpenCode would load a second, possibly divergent copy of the harness.
AGENTS_COMPAT="${HOME}/.agents"
if [ -e "$AGENTS_COMPAT" ] || [ -L "$AGENTS_COMPAT" ]; then
  if [ "$(readlink -f "$AGENTS_COMPAT")" = "$REPO_DIR" ]; then
    : # this checkout is the compatibility tree, nothing to do
  elif $CHECK_ONLY; then
    log "warn: $AGENTS_COMPAT is a different checkout than $REPO_DIR"
  fi
fi

if ! $CHECK_ONLY; then
  mkdir -p "$CONFIG_DIR"
fi

for entry in "${LINKS[@]}"; do
  link_one "${entry%%:*}" "${entry##*:}"
done

for entry in "${SEEDS[@]}"; do
  seed_one "${entry%%:*}" "${entry##*:}"
done

if $CHECK_ONLY; then
  log "$changed to change, $conflicts conflict(s)"
  [ "$conflicts" -eq 0 ] && [ "$problems" -eq 0 ]
  exit
fi

if [ "$problems" -gt 0 ]; then
  log "error: $problems path(s) could not be installed"
  exit 1
fi
if [ "$conflicts" -gt 0 ]; then
  log "error: $conflicts conflicting path(s) left untouched; re-run with --yes or answer the prompts"
  exit 1
fi

log "done: $CONFIG_DIR now points into $REPO_DIR"
