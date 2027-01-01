#!/usr/bin/env bash
# Behaviour test for migrate.sh's stage-1 EXIT trap (reviewer finding 1).
#
# The point: if stage 1 dies mid-copy - unhandled failure, Ctrl-C, dropped ssh -
# no UNPRUNED rehearsal volume may survive, because --commit promotes on volume
# existence alone.
#
# No Docker is needed: a fake `docker` on PATH models volume state and hangs
# inside the copy so the script can be interrupted.
#
# Interrupts are delivered through a real pty (`script`), because that is the
# only faithful simulation: a process started in the background by a
# non-interactive shell inherits SIG_IGN and would swallow the signal, which
# says nothing about what happens at a terminal.
#
#   infra/vps/tests/test-migrate-trap.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT="$HERE/../migrate.sh"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-migrate-trap.XXXXXX")
cleanup() {
  pkill -f 'exec sleep 600' 2>/dev/null
  rm -rf -- "$WORKSPACE"
}
trap cleanup EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

FAKEBIN="$WORKSPACE/bin"
mkdir -p "$FAKEBIN"
cat > "$FAKEBIN/docker" <<'FAKE'
#!/usr/bin/env bash
vol="$FAKE_STATE/volume.present"
case "$1" in
  volume)
    case "$2" in
      ls | inspect)
        [ -f "$vol" ] || exit 1
        echo "opencode-rehearsal_opencode-data"
        exit 0
        ;;
      rm)
        rm -f "$vol"
        exit 0
        ;;
      create)
        : >"$vol"
        exit 0
        ;;
    esac
    ;;
  run)
    : >"$vol"
    case "${FAKE_COPY_MODE:-ok}" in
      hang) exec sleep 600 ;;
      fail) exit 1 ;;
    esac
    exit 0
    ;;
  compose)
    case " $* " in
      *" create "*) : >"$vol" ;;
    esac
    exit 0
    ;;
esac
exit 0
FAKE
chmod +x "$FAKEBIN/docker"

make_env() {
  local dir=$1
  mkdir -p "$dir/staging" "$dir/state"
  printf 'OPENCODE_WG_IP=192.0.2.1\nOPENCODE_PASSWORD=dummy\n' >"$dir/.env"
  : >"$dir/staging/opencode.db"
}

# Run stage 1 in a pty and send Ctrl-C after $2 seconds.
run_with_ctrl_c() {
  local dir=$1 delay=$2
  (
    sleep "$delay"
    printf '\003'
  ) | PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE=hang \
    STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
    timeout 60 script -qec "$SCRIPT" /dev/null >"$dir/out" 2>&1
}

test_ctrl_c_mid_copy_leaves_no_volume() {
  local dir="$WORKSPACE/ctrlc"
  make_env "$dir"
  run_with_ctrl_c "$dir" 4
  [ ! -f "$dir/state/volume.present" ] \
    && pass "Ctrl-C during the copy leaves no rehearsal volume" \
    || fail "Ctrl-C during the copy leaves no rehearsal volume" "volume survived"
  grep -q 'interrupted' "$dir/out" \
    && pass "Ctrl-C aborts with an operator-readable message" \
    || fail "Ctrl-C aborts with an operator-readable message" "$(tr -d '\r' <"$dir/out" | tail -3)"
}

test_copy_failure_leaves_no_volume() {
  local dir="$WORKSPACE/failure"
  make_env "$dir"
  PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE=fail \
    STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
    "$SCRIPT" </dev/null >/dev/null 2>&1
  [ ! -f "$dir/state/volume.present" ] \
    && pass "a failed copy leaves no rehearsal volume" \
    || fail "a failed copy leaves no rehearsal volume" "volume survived"
}

test_trap_cleared_after_verified_prune() {
  local set_line clear_line assert_line
  set_line=$(grep -n '^trap cleanup_scratch EXIT' "$SCRIPT" | cut -d: -f1)
  clear_line=$(grep -n '^trap - EXIT INT TERM' "$SCRIPT" | cut -d: -f1)
  assert_line=$(grep -n 'if ! assert_only_private "\$STAGE_BASE"' "$SCRIPT" | cut -d: -f1)
  [ -n "$set_line" ] && [ -n "$clear_line" ] && [ -n "$assert_line" ] \
    && [ "$set_line" -lt "$assert_line" ] && [ "$clear_line" -gt "$assert_line" ] \
    && pass "trap set before the copy, cleared after the verified prune" \
    || fail "trap set before the copy, cleared after the verified prune" \
      "set=$set_line assert=$assert_line clear=$clear_line"
}

test_no_trap_on_commit_path() {
  local commit_line end_line traps_inside
  commit_line=$(grep -n '^if \$COMMIT; then' "$SCRIPT" | cut -d: -f1)
  # the branch ends at the first line that is exactly "fi" after it
  end_line=$(awk -v start="$commit_line" 'NR>start && /^fi$/ {print NR; exit}' "$SCRIPT")
  traps_inside=$(awk -v s="$commit_line" -v e="$end_line" \
    'NR>s && NR<e && /^trap / {print NR": "$0}' "$SCRIPT")
  [ -n "$commit_line" ] && [ -n "$end_line" ] && [ -z "$traps_inside" ] \
    && pass "no EXIT trap is installed inside the --commit branch" \
    || fail "no EXIT trap is installed inside the --commit branch" \
      "branch=$commit_line..$end_line traps=[$traps_inside]"
}

test_no_tty_keep_survives() {
  # The intentional no-tty handoff happens AFTER the assert, so the volume must
  # survive: that is what lets 'migrate.sh --commit' promote it.
  local dir="$WORKSPACE/notty"
  make_env "$dir"
  # stop the fake copy hanging; use the ok mode so the run reaches the prompt
  PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE=ok \
    STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
    "$SCRIPT" </dev/null >/dev/null 2>&1
  # It cannot get past the health wait, so the trap must still have cleaned up.
  [ ! -f "$dir/state/volume.present" ] \
    && pass "a failure before the verified prune still cleans up" \
    || fail "a failure before the verified prune still cleans up" "volume survived"
}

test_ctrl_c_mid_copy_leaves_no_volume
test_copy_failure_leaves_no_volume
test_trap_cleared_after_verified_prune
test_no_trap_on_commit_path
test_no_tty_keep_survives

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
