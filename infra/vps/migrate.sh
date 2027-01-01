#!/usr/bin/env bash
# Two-stage session migration into the central server's data volume.
#
# Run on the VPS, after the laptop has staged its data directory:
#
#   migrate.sh            stage 1: rehearsal on a scratch volume + temp project
#   migrate.sh --commit   stage 2: copy into the real volume and restart
#
# Stage 1 copies the staged tree into a scratch volume, starts a throwaway
# compose project (own name, port 4097, same WireGuard address, scratch volume)
# and waits until it is healthy. It then prints the session-list evidence, pauses
# for explicit confirmation, and aborts WITHOUT touching the real data on any
# failure or missing confirmation.
#
# Stage 2 copies the staged tree into the real data volume, restarts the real
# server, verifies health, and only then removes the scratch project, the
# scratch volume and the staging directory.
#
# The laptop's own data directory is never touched by this script.
set -euo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
COMPOSE_FILE="${COMPOSE_FILE:-$HERE/docker-compose.yml}"
ENV_FILE="${ENV_FILE:-$HERE/.env}"
STAGING="${STAGING:-$HOME/opencode-migration}"
INCLUSION_FILE="${INCLUSION_FILE:-$HERE/private-dirs.txt}"
PRIVATE_MATCH="${PRIVATE_MATCH:-$HERE/private-match.sh}"

PROJECT=opencode-rehearsal
REAL_VOLUME=opencode_opencode-data
REHEARSAL_CONTAINER=opencode-rehearsal-server
STAGE_PORT=4097

usage() {
  # print the header comment block, stopping at the first non-comment line
  awk 'NR==1{next} /^#/{sub(/^# ?/,""); print; next} {exit}' "${BASH_SOURCE[0]}"
}

log() { printf '%s\n' "$*"; }
die() {
  printf 'ABORT: %s\n' "$*" >&2
  exit 1
}

# Remove the rehearsal project, its container and its volume; safe any time.
cleanup_scratch() {
  docker rm -f "$REHEARSAL_CONTAINER" >/dev/null 2>&1 || true
  docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
    down -v --remove-orphans >/dev/null 2>&1 || true
  docker volume rm "${PROJECT}_opencode-data" >/dev/null 2>&1 || true
}

# Read a value from the env file without printing it.
env_get() {
  sed -n "s/^$1=//p" "$ENV_FILE" | head -n 1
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

copy_staged_into() {
  local volume=$1
  docker run --rm \
    -v "$STAGING:/src:ro" \
    -v "$volume:/dst" \
    alpine sh -c 'cp -a /src/. /dst/'
}

# Copy one volume into another (used to promote the pruned rehearsal volume).
copy_volume_into() {
  local from=$1 to=$2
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

  # The rehearsal volume is the source of truth: it is the copy that was
  # pruned and asserted. Refuse to commit anything else.
  docker volume inspect "${PROJECT}_opencode-data" >/dev/null 2>&1 || die \
    "pruned rehearsal volume not found; run the rehearsal stage first (it produces the pruned copy)"

  # Quiesce BOTH servers before copying: the real container holds the SQLite
  # database open (a copy under it is torn), and the rehearsal container must
  # not touch its volume while it is being read. Both are stopped, then the
  # real one is started again by `up -d` below.
  docker rm -f "$REHEARSAL_CONTAINER" >/dev/null 2>&1 || true
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" stop opencode >/dev/null

  log "copying the pruned rehearsal volume into the real data volume ($REAL_VOLUME)"
  copy_volume_into "${PROJECT}_opencode-data" "$REAL_VOLUME"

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

  log "removing the rehearsal project, its volume and the staging directory"
  cleanup_scratch
  rm -rf -- "$STAGING"
  log "done: the real server runs on migrated, private-only data"
  exit 0
fi

log "== stage 1: rehearsal =="
cleanup_scratch
# Until the prune has been verified, any exit path - an unhandled failure, a
# Ctrl-C, a dropped ssh session - must not leave a partial, UNPRUNED rehearsal
# volume behind: --commit promotes on volume existence alone. The trap is
# cleared once assert_only_private has passed, so the "kept for inspection"
# state is reachable only for a verified-private copy.
#
# Signals are handled explicitly because a background job ignores SIGINT (Ctrl-C
# via job control, or an ssh channel close) and would otherwise keep running:
# both interrupt paths must exit, and the EXIT trap then cleans up.
trap cleanup_scratch EXIT
trap 'die "interrupted; the real data volume is untouched"' INT TERM

log "copying $STAGING into the rehearsal volume ${PROJECT}_opencode-data"
# Create the volume through compose so it carries the project labels; a raw
# `docker volume create` would make compose warn about a foreign volume.
docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$COMPOSE_FILE" \
  create --no-recreate >/dev/null 2>&1 || true
copy_staged_into "${PROJECT}_opencode-data"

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

# Verified private-only: from here the rehearsal volume may survive on purpose
# (kept for inspection, or promoted by --commit below).
trap - EXIT INT TERM

log "private sessions in the rehearsal:"
list_sessions "$STAGE_BASE" "$PASSWORD"
log ""
log "The real data volume has NOT been touched."
log "Inspect the rehearsal at ${STAGE_BASE} with your usual password."
log "The pruned rehearsal volume is what --commit will promote."

if [ ! -t 0 ]; then
  log "The pruned rehearsal volume is kept, so 'migrate.sh --commit' can promote it."
  die "no terminal for confirmation; nothing was committed (re-run interactively or pass --commit)"
fi

printf 'Commit this pruned migration to the real server? [y/N] '
answer=""
read -r answer || answer=""
case "$answer" in
  y | Y | yes | YES) ;;
  *)
    cleanup_scratch
    die "declined by the operator; the real data volume is untouched"
    ;;
esac

log "committing (re-run with --commit for the non-interactive path)"
exec "$0" --commit
