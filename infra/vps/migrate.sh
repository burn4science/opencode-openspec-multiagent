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

list_sessions() {
  local base=$1 password=$2
  curl -fsS -u "opencode:$password" "$base/api/session?limit=5" 2>/dev/null || true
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
  log "copying $STAGING into the real data volume ($REAL_VOLUME)"
  copy_staged_into "$REAL_VOLUME"

  log "restarting the real server"
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" up -d >/dev/null
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" restart opencode >/dev/null

  wait_healthy opencode-server || {
    log "server did not become healthy; scratch project kept for inspection"
    die "health check failed after the copy"
  }
  code=$(curl -s -o /dev/null -w '%{http_code}' -u "opencode:$PASSWORD" \
    "http://$WG_IP:4096/api/info" || true)
  [ "$code" = "200" ] || die "server answered $code on /api/info after the copy"

  log "server healthy after migration"
  log "sessions now on the server:"
  list_sessions "http://$WG_IP:4096" "$PASSWORD" | head -c 500
  echo

  log "removing the scratch project, the scratch volume and the staging directory"
  cleanup_scratch
  rm -rf -- "$STAGING"
  log "done: the real server runs on migrated data"
  exit 0
fi

log "== stage 1: rehearsal =="
cleanup_scratch

log "copying $STAGING into the rehearsal volume ${PROJECT}_opencode-data"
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
log "session list from the rehearsal (evidence):"
list_sessions "http://${WG_IP}:${STAGE_PORT}" "$PASSWORD" | head -c 500
echo
log ""
log "The real data volume has NOT been touched."
log "Inspect the rehearsal at http://${WG_IP}:${STAGE_PORT} with your usual password."
log "Nothing was copied to the real server yet."

if [ ! -t 0 ]; then
  cleanup_scratch
  die "no terminal for confirmation; nothing was committed (re-run interactively or pass --commit)"
fi

printf 'Commit this migration to the real server? [y/N] '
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
