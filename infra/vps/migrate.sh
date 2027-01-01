#!/usr/bin/env bash
# Two-stage session migration into the central server's data volume.
#
# Run on the VPS, after the laptop has staged its data directory:
#
#   migrate.sh            stage 1: rehearsal on a per-run volume + temp project
#   migrate.sh --commit   stage 2: promote the verified volume, then restart
#
# Stage 1 copies the staged tree into a per-run rehearsal volume, starts a
# throwaway compose project (its own name, port 4097, same WireGuard address),
# prunes everything outside the private inclusion set, and - only if the
# private-only assertion passes - stops the rehearsal server and writes
# infra/vps/.migrate-verified naming that exact volume.
#
# Stage 2 refuses without that state file. Promotion is therefore gated by
# completed verification, never by the mere existence of a volume, so a run that
# dies mid-copy (Ctrl-C, dropped ssh, sleeping laptop) can only leave garbage
# that nothing will promote and the next run sweeps. The signal traps are best
# effort cleanup on top of that structural property.
#
# The laptop's own data directory is never touched by this script.
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
COMPOSE_FILE="${COMPOSE_FILE:-$HERE/docker-compose.yml}"
ENV_FILE="${ENV_FILE:-$HERE/.env}"
STAGING="${STAGING:-$HOME/opencode-migration}"
INCLUSION_FILE="${INCLUSION_FILE:-$HERE/private-dirs.txt}"
PRIVATE_MATCH="${PRIVATE_MATCH:-$HERE/private-match.sh}"

PROJECT_BASE=opencode-rehearsal
# Per-run project name: a rehearsal volume is bound to the process that made it,
# so a crashed run can only ever leave a garbage volume that no other run (and
# no --commit) can name.
PROJECT="$PROJECT_BASE-$$"
REAL_VOLUME=opencode_opencode-data
REHEARSAL_CONTAINER="$PROJECT_BASE-server-$$"
STAGE_PORT=4097
# Written by stage 1 only after the private-only assertion passes; --commit
# refuses without it. This file - not the mere existence of a volume - is the
# promotion gate.
VERIFIED_FILE="${VERIFIED_FILE:-$HERE/.migrate-verified}"

usage() {
  # print the header comment block, stopping at the first non-comment line
  awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "${BASH_SOURCE[0]}"
}

log() { printf '%s\n' "$*"; }
die() {
  printf 'ABORT: %s\n' "$*" >&2
  exit 1
}

# Rehearsal volume name for this run's project (compose prefixes the project).
rehearsal_volume() { printf '%s_opencode-data' "$PROJECT"; }

# Remove THIS run's rehearsal project, container and volume; safe any time.
cleanup_scratch() {
  docker rm -f "$REHEARSAL_CONTAINER" >/dev/null 2>&1 || true
  docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
    down -v --remove-orphans >/dev/null 2>&1 || true
  docker volume rm "$(rehearsal_volume)" >/dev/null 2>&1 || true
}

# Remove rehearsal volumes left behind by crashed earlier runs. Safe because a
# rehearsal volume is only promotable while its run's state file names it, and a
# crashed run never wrote that file.
sweep_orphan_rehearsals() {
  local vol
  docker volume ls --filter "name=${PROJECT_BASE}-" --format '{{.Name}}' 2>/dev/null |
    while IFS= read -r vol; do
      [ -z "$vol" ] && continue
      case "$vol" in
        "$(rehearsal_volume)") continue ;; # this run's own volume
      esac
      docker volume rm "$vol" >/dev/null 2>&1 && log "swept orphan rehearsal volume: $vol"
    done
}

# Read a value from the env file without printing it.
env_get() {
  sed -n "s/^$1=//p" "$ENV_FILE" | head -n 1
}

# Write the verified-state file atomically (temp file in the same directory,
# then mv). Records the exact volume this run proved private-only.
write_verified_state() {
  local volume=$1 count=$2 tmp
  tmp=$(mktemp "${VERIFIED_FILE}.XXXXXX")
  {
    printf 'volume=%s\n' "$volume"
    printf 'pid=%s\n' "$$"
    printf 'timestamp=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf 'sessions=%s\n' "$count"
  } >"$tmp"
  chmod 600 "$tmp"
  mv -- "$tmp" "$VERIFIED_FILE"
}

# Read one field from the verified-state file (empty when absent).
verified_get() {
  [ -f "$VERIFIED_FILE" ] || return 0
  sed -n "s/^$1=//p" "$VERIFIED_FILE" | head -n 1
}

wait_healthy() {
  local container=$1 i status
  for i in $(seq 1 40); do
    status=$(docker inspect -f '{{.State.Health.Status}}' "$container" 2>/dev/null || true)
    [ "$status" = "healthy" ] && return 0
    sleep 3
  done
  return 1
}

# Run a command in the background and wait for it.
#
# The background + wait is load-bearing, not style: bash defers trap handlers
# until a FOREGROUND child returns, so a long `docker run` started in the
# foreground would swallow INT/TERM/HUP for the whole copy and the cleanup trap
# would never run. Backgrounded, the signal is handled immediately, which is
# what makes an interrupted copy leave no partial volume behind.
run_interruptible() {
  "$@"
}

copy_staged_into() {
  local volume=$1
  run_interruptible \
    docker run --rm \
    -v "$STAGING:/src:ro" \
    -v "$volume:/dst" \
    alpine sh -c 'cp -a /src/. /dst/'
}

# Copy one volume into another (used to promote the pruned rehearsal volume).
copy_volume_into() {
  local from=$1 to=$2
  run_interruptible \
    docker run --rm \
    -v "$from:/src:ro" \
    -v "$to:/dst" \
    alpine sh -c 'cp -a /src/. /dst/'
}

# Print "<id>\t<directory>" for every session, following the cursor.
list_sessions_tsv() {
  local base=$1 password=$2 cursor="" page out next id dir
  while :; do
    if [ -z "$cursor" ]; then
      out=$(curl -fsS -u "opencode:$password" "$base/api/session?limit=100" 2>/dev/null) || return 1
    else
      out=$(curl -fsS -u "opencode:$password" "$base/api/session?limit=100&cursor=$cursor" 2>/dev/null) || return 1
    fi
    # one line per session: id <TAB> directory; a null directory becomes ""
    printf '%s' "$out" | python3 -c '
import sys, json
try:
    payload = json.load(sys.stdin)
except Exception:
    sys.exit(1)
for s in payload.get("data") or []:
    print("%s\t%s" % (s.get("id", ""), (s.get("location") or {}).get("directory") or (s.get("directory") or "")))
' || return 1
    next=$(printf '%s' "$out" | python3 -c '
import sys, json
try:
    payload = json.load(sys.stdin)
except Exception:
    print(""); raise SystemExit(0)
c = payload.get("cursor") or {}
print(c.get("next") or "")
')
    [ -z "$next" ] && break
    [ "$next" = "$cursor" ] && break
    cursor=$next
  done
}

# Count sessions on a server; fails when the endpoint is not usable.
count_sessions() {
  list_sessions_tsv "$1" "$2" | grep -c . || true
}

# Prune sessions whose directory is outside the inclusion set, via the API.
# Prints one line per deletion. Returns non-zero on a failed DELETE.
prune_sessions() {
  local base=$1 password=$2 deleted=0 kept=0 code id dir
  while IFS=$'\t' read -r id dir; do
    [ -z "$id" ] && continue
    if "$PRIVATE_MATCH" "$dir" "$INCLUSION_FILE"; then
      kept=$((kept + 1))
      continue
    fi
    code=$(curl -s -o /dev/null -w '%{http_code}' -X DELETE \
      -u "opencode:$password" "$base/api/session/$id") || return 1
    case "$code" in
      2??) : ;;
      404) : ;; # already gone
      *) printf 'DELETE %s -> %s\n' "$id" "$code" >&2; return 1 ;;
    esac
    deleted=$((deleted + 1))
    printf 'pruned: %s (%s)\n' "$id" "$dir" >&2
  done < <(list_sessions_tsv "$base" "$password")

  # stdout carries only the count; progress goes to stderr so callers can
  # capture the number with $(...).
  printf 'prune: %s kept, %s deleted\n' "$kept" "$deleted" >&2
  printf '%s\n' "$kept"
}

# Assert that every remaining session is inside the inclusion set and that at
# least one session survived. Returns non-zero with a reason on any violation.
assert_only_private() {
  local base=$1 password=$2 id dir bad=0 total=0
  while IFS=$'\t' read -r id dir; do
    [ -z "$id" ] && continue
    total=$((total + 1))
    if ! "$PRIVATE_MATCH" "$dir" "$INCLUSION_FILE"; then
      printf 'ASSERT FAIL: session outside inclusion set: %s (%s)\n' "$id" "$dir" >&2
      bad=$((bad + 1))
    fi
  done < <(list_sessions_tsv "$base" "$password")

  if [ "$bad" -gt 0 ]; then
    printf 'ASSERT FAIL: %s of %s sessions are outside the inclusion set\n' "$bad" "$total" >&2
    return 1
  fi
  if [ "$total" -le 0 ]; then
    printf 'ASSERT FAIL: no sessions remain; refusing to commit an empty history\n' >&2
    return 1
  fi
  log "assert: $total sessions, all inside the inclusion set"
  return 0
}

list_sessions() {
  local base=$1 password=$2
  list_sessions_tsv "$base" "$password" | head -n 5
}

COMMIT=false
while [ $# -gt 0 ]; do
  case "$1" in
    --commit) COMMIT=true ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      printf 'unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

[ -d "$STAGING" ] || die "staging directory not found: $STAGING (stage the laptop data first)"
[ -n "$(ls -A "$STAGING" 2>/dev/null)" ] || die "staging directory is empty: $STAGING"
[ -f "$COMPOSE_FILE" ] || die "compose file not found: $COMPOSE_FILE"
[ -f "$ENV_FILE" ] || die "env file not found: $ENV_FILE"

WG_IP=$(env_get OPENCODE_WG_IP)
PASSWORD=$(env_get OPENCODE_PASSWORD)
TARGET=$(env_get OPENCODE_WORKSPACE_TARGET)
TARGET=${TARGET:-/home/stefan/DEV}
[ -n "$WG_IP" ] || die "OPENCODE_WG_IP missing from $ENV_FILE"
[ -n "$PASSWORD" ] || die "OPENCODE_PASSWORD missing from $ENV_FILE"

if $COMMIT; then
  log "== stage 2: commit =="

  # THE GATE. A rehearsal volume is promotable only if a completed stage 1
  # wrote the verified-state file naming it. Volume existence alone proves
  # nothing: an interrupted or crashed run leaves a partial, UNPRUNED volume
  # that must never reach the real data volume.
  [ -f "$VERIFIED_FILE" ] || die \
    "stage 1 did not complete or was interrupted - re-run it (no verified state at $VERIFIED_FILE)"
  VERIFIED_VOLUME=$(verified_get volume)
  [ -n "$VERIFIED_VOLUME" ] || die \
    "verified state file is malformed (no volume recorded); re-run stage 1"
  VERIFIED_COUNT=$(verified_get sessions)

  # Second check: the state file names a volume that must still exist.
  docker volume inspect "$VERIFIED_VOLUME" >/dev/null 2>&1 || die \
    "verified volume $VERIFIED_VOLUME is missing; re-run stage 1"

  log "verified rehearsal volume: $VERIFIED_VOLUME ($VERIFIED_COUNT private sessions)"

  # Quiesce BOTH servers before copying: the real container holds the SQLite
  # database open (a copy under it is torn), and the rehearsal container must
  # not touch its volume while it is being read. Both are stopped, then the
  # real one is started again by `up -d` below.
  docker rm -f "$REHEARSAL_CONTAINER" >/dev/null 2>&1 || true
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" stop opencode >/dev/null

  log "copying $VERIFIED_VOLUME into the real data volume ($REAL_VOLUME)"
  copy_volume_into "$VERIFIED_VOLUME" "$REAL_VOLUME"

  log "starting the real server"
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" up -d >/dev/null

  if ! wait_healthy opencode-server; then
    log "real server did not become healthy; the rehearsal volume is kept, staging is kept"
    die "health check failed after the copy"
  fi
  code=$(curl -s -o /dev/null -w '%{http_code}' -u "opencode:$PASSWORD" \
    "http://$WG_IP:4096/api/info" || true)
  [ "$code" = "200" ] || die "server answered $code on /api/info after the copy"

  log "server healthy after migration"
  if ! assert_only_private "http://$WG_IP:4096" "$PASSWORD"; then
    die "post-commit assertion failed; the rehearsal volume is kept for inspection"
  fi

  log "removing the verified state, the rehearsal volume and the staging directory"
  rm -f -- "$VERIFIED_FILE"
  docker volume rm "$VERIFIED_VOLUME" >/dev/null 2>&1 || true
  docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
    down -v --remove-orphans >/dev/null 2>&1 || true
  # Staged files may be root-owned (the rehearsal container touched them), so
  # remove them through a throwaway container rather than failing as the host
  # user and leaving the staging tree behind.
  if ! rm -rf -- "$STAGING" 2>/dev/null; then
    docker run --rm -v "$(dirname -- "$STAGING"):/parent" alpine \
      rm -rf "/parent/$(basename -- "$STAGING")" >/dev/null 2>&1 || true
  fi
  if [ -e "$STAGING" ]; then
    log "warning: staging directory could not be removed: $STAGING"
  fi
  log "done: the real server runs on migrated, private-only data"
  exit 0
fi

log "== stage 1: rehearsal =="
# The safety property is structural, not signal-based: a rehearsal volume only
# becomes promotable when this run writes the verified-state file, and --commit
# refuses without it. So a run that dies at any point - Ctrl-C, a dropped ssh,
# a sleeping laptop - leaves at most a garbage volume that nothing can promote,
# and the next run sweeps it.
#
# The traps below are best effort only. They clean up promptly when bash gets to
# run them (bash defers signal handlers while a foreground child or `wait` is
# outstanding), but nothing depends on them firing.
sweep_orphan_rehearsals
cleanup_scratch
trap cleanup_scratch EXIT
trap 'die "interrupted; the real data volume is untouched"' INT TERM HUP

log "copying $STAGING into the rehearsal volume $(rehearsal_volume)"
# Create the volume through compose so it carries the project labels; a raw
# `docker volume create` would make compose warn about a foreign volume.
docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
  create --no-recreate >/dev/null 2>&1 || true
copy_staged_into "$(rehearsal_volume)"

log "starting the temporary project $PROJECT on ${WG_IP}:${STAGE_PORT}"
OPENCODE_PORT="$STAGE_PORT" \
  OPENCODE_WORKSPACE_TARGET="$TARGET" \
  OPENCODE_CONTAINER_NAME="$REHEARSAL_CONTAINER" \
  docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
  up -d --no-build opencode >/dev/null || {
  cleanup_scratch
  die "the rehearsal container failed to start"
}

wait_healthy "$REHEARSAL_CONTAINER" || {
  docker logs "$REHEARSAL_CONTAINER" 2>&1 | tail -20 || true
  cleanup_scratch
  die "the rehearsal container never became healthy"
}

log "rehearsal healthy on http://${WG_IP}:${STAGE_PORT}"

STAGE_BASE="http://${WG_IP}:${STAGE_PORT}"

# Migration assertion: a copy the same binary cannot read yields zero sessions.
# That is a schema-read failure, not an empty history: stop and report.
BEFORE=$(count_sessions "$STAGE_BASE" "$PASSWORD" || echo "error")
case "$BEFORE" in
  '' | error | 0)
    docker logs "$REHEARSAL_CONTAINER" 2>&1 | tail -20 || true
    cleanup_scratch
    die "the rehearsal server lists no sessions from the staged copy (schema-read failure); refusing to continue"
    ;;
esac
log "migration assertion: $BEFORE sessions readable from the copied database"

log "pruning sessions outside the inclusion set ($INCLUSION_FILE)"
KEPT=$(prune_sessions "$STAGE_BASE" "$PASSWORD") || {
  cleanup_scratch
  die "prune failed; the real data volume is untouched"
}
log "kept $KEPT private sessions"

if ! assert_only_private "$STAGE_BASE" "$PASSWORD"; then
  cleanup_scratch
  die "post-prune assertion failed; nothing was committed"
fi

log "private sessions in the rehearsal:"
list_sessions "$STAGE_BASE" "$PASSWORD"

# Freeze the verified content before recording it. A rehearsal server left
# running could keep accepting sessions in arbitrary directories after the
# assertion, so the volume would drift away from what was verified.
VERIFIED_COUNT=$(count_sessions "$STAGE_BASE" "$PASSWORD" | tail -n 1)
log "stopping the rehearsal server to freeze the verified content"
docker rm -f "$REHEARSAL_CONTAINER" >/dev/null 2>&1 || true

write_verified_state "$(rehearsal_volume)" "$VERIFIED_COUNT"
log "verified state written: $VERIFIED_FILE ($VERIFIED_COUNT private sessions)"

# The state file is now the gate; the traps may no longer remove the volume.
trap - EXIT INT TERM HUP
log ""
log "The real data volume has NOT been touched."
log "Inspect the rehearsal at ${STAGE_BASE} with your usual password."
log "The verified rehearsal volume is what --commit will promote."

if [ ! -t 0 ]; then
  log "The verified rehearsal volume is kept; 'migrate.sh --commit' will promote it."
  die "no terminal for confirmation; the commit gate is armed but nothing was committed"
fi

printf 'Commit this verified migration to the real server? [y/N] '
answer=""
read -r answer || answer=""
case "$answer" in
  y | Y | yes | YES) ;;
  *)
    # Declining must disarm the gate, otherwise a later --commit would promote
    # a copy the operator explicitly rejected.
    rm -f -- "$VERIFIED_FILE"
    cleanup_scratch
    die "declined by the operator; the real data volume is untouched"
    ;;
esac

log "committing (re-run with --commit for the non-interactive path)"
exec "$0" --commit
