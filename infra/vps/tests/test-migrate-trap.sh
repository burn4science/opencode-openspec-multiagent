#!/usr/bin/env bash
# Behaviour test for migrate.sh's interrupt safety (design D6).
#
# The guarantee is STRUCTURAL, not signal-based: stage 1 only makes a rehearsal
# volume promotable by writing the verified-state file after the private-only
# assertion passes. An interrupted run therefore cannot reach a promotion,
# whether or not bash managed to run a trap.
#
# So the assertions here are:
#   * an interrupt during the copy never leaves a verified state file
#   * --commit then refuses, whatever is left on disk
#   * a completed stage 1 writes the state file and --commit promotes exactly
#     the volume named in it
#   * a missing or tampered state file is refused
#   * orphan rehearsal volumes from crashed runs are swept at stage-1 start
#
# The fake `docker` FORKS and sleeps for the copy instead of `exec`ing into the
# sleep: a real `docker run` is a foreground child, and an exec-ing shim is a
# different shape that would let this suite measure a guarantee that does not
# exist. test_shim_forks guards against a regression to that shape.
#
#   infra/vps/tests/test-migrate-trap.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT="$HERE/../migrate.sh"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-migrate-trap.XXXXXX")
cleanup_all() { rm -rf -- "$WORKSPACE"; }
trap cleanup_all EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

FAKEBIN="$WORKSPACE/bin"
mkdir -p "$FAKEBIN"
cat > "$FAKEBIN/docker" <<'FAKE'
#!/usr/bin/env bash
# Minimal docker model for migrate.sh. State lives in $FAKE_STATE:
#   volumes/<name>     one file per existing volume
#   copies.log         every copy attempt
state="$FAKE_STATE"
mkdir -p "$state/volumes"
touch_vol() { : >"$state/volumes/$1"; }
has_vol() { [ -f "$state/volumes/$1" ]; }

case "$1" in
  volume)
    case "$2" in
      ls)
        # --filter name=X --format {{.Name}}
        pat=""
        for a in "$@"; do case "$a" in name=*) pat=${a#name=} ;; esac; done
        for f in "$state"/volumes/*; do
          [ -e "$f" ] || continue
          n=$(basename "$f")
          case "$n" in *"$pat"*) echo "$n" ;; esac
        done
        exit 0
        ;;
      inspect)
        has_vol "$3" || exit 1
        echo "$3"
        exit 0
        ;;
      rm)
        shift 2
        for v in "$@"; do rm -f "$state/volumes/$v"; done
        exit 0
        ;;
      create | *)
        exit 0
        ;;
    esac
    ;;
  run)
    # A copy. Record it, create the target volume, then fork+sleep (never exec).
    to=""
    for a in "$@"; do case "$a" in *:/dst) to=${a%%:*} ;; esac; done
    echo "copy -> $to" >>"$state/copies.log"
    case "$to" in
      *opencode-data) touch_vol "$to" ;;
    esac
    case "${FAKE_COPY_MODE:-ok}" in
      hang) sleep 600 ;;
      fail) exit 1 ;;
    esac
    exit 0
    ;;
  compose)
    case " $* " in
      *" create "*) : ;;
      *" up "*)
        # the rehearsal project creates its own volume
        case "$*" in
          *opencode-rehearsal*) touch_vol "${PROJECT_HINT}_opencode-data" ;;
        esac
        ;;
    esac
    exit 0
    ;;
  rm)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
FAKE
chmod +x "$FAKEBIN/docker"

make_env() {
  local dir=$1
  mkdir -p "$dir/staging" "$dir/state/volumes"
  printf 'OPENCODE_WG_IP=192.0.2.1\nOPENCODE_PASSWORD=dummy\n' >"$dir/.env"
  : >"$dir/staging/opencode.db"
  # deliberately NO state file: an interrupted run must not have one
}

# Run migrate.sh with the fake docker. Extra args are passed through.
run_script() {
  local dir=$1
  shift
  PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE="${FAKE_MODE:-ok}" \
    STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
    VERIFIED_FILE="$dir/verified" "$SCRIPT" "$@"
}

# --- (a) interrupt mid-copy: never a verified state, commit always refuses ----

interrupt_and_assert_no_promotion() {
  local label=$1 mode=$2 dir="$WORKSPACE/$3"
  make_env "$dir"
  local pid waited=0
  if [ "$mode" = "ctrlc" ]; then
    # Ctrl-C through a real pty: the only faithful way to deliver SIGINT.
    (
      sleep 4
      printf '\003'
    ) | PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE=hang \
      STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
      VERIFIED_FILE="$dir/verified" timeout 60 script -qec "$SCRIPT" /dev/null \
      >"$dir/out" 2>&1
  else
    PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" FAKE_COPY_MODE=hang \
      STAGING="$dir/staging" ENV_FILE="$dir/.env" COMPOSE_FILE="$SCRIPT" \
      VERIFIED_FILE="$dir/verified" "$SCRIPT" </dev/null >"$dir/out" 2>&1 &
    pid=$!
    while [ "$waited" -lt 200 ] && [ ! -f "$dir/state/copies.log" ]; do
      sleep 0.1
      waited=$((waited + 1))
    done
    sleep 1
    kill -"$mode" "$pid" 2>/dev/null
    sleep 2
    kill -KILL "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
  fi

  [ ! -f "$dir/verified" ] \
    && pass "$label: no verified state was written" \
    || fail "$label: no verified state was written" "state file exists after an interrupted run"

  local out status
  out=$(FAKE_MODE=ok run_script "$dir" --commit 2>&1)
  status=$?
  [ "$status" -ne 0 ] \
    && pass "$label: --commit refuses afterwards" \
    || fail "$label: --commit refuses afterwards" "exit $status; $out"
  grep -qi 'stage 1 did not complete\|interrupted' <<<"$out" \
    && pass "$label: refusal names the missing verification" \
    || fail "$label: refusal names the missing verification" "$out"
  local real_copies=0
  if [ -f "$dir/state/copies.log" ]; then
    real_copies=$(grep -c 'copy -> opencode_opencode-data$' "$dir/state/copies.log" || true)
  fi
  [ "${real_copies:-0}" -eq 0 ] \
    && pass "$label: the real data volume was never written" \
    || fail "$label: the real data volume was never written" \
      "$(cat "$dir/state/copies.log" 2>/dev/null)"
}

# --- (b) a completed stage 1 arms the gate --------------------------------

test_verified_state_written_by_successful_rehearsal() {
  local dir="$WORKSPACE/verified"
  make_env "$dir"
  # Drive only the state-file writer through the documented CLI surface is not
  # possible without Docker, so assert the writer contract directly: the
  # function names the volume and the count, and the file is 600.
  local vol="opencode-rehearsal-999_opencode-data"
  bash -c '
    set -euo pipefail
    source <(sed -n "/^write_verified_state()/,/^}/p" "$1")
    source <(sed -n "/^verified_get()/,/^}/p" "$1")
    VERIFIED_FILE=$2
    write_verified_state "$3" 42
    echo "$(verified_get volume)|$(verified_get sessions)|$(stat -c %a "$2")"
  ' _ "$SCRIPT" "$dir/verified" "$vol" >"$dir/written.txt" 2>&1
  local got
  got=$(cat "$dir/written.txt")
  [ "$got" = "$vol|42|600" ] \
    && pass "successful verification writes volume, count and 0600 perms" \
    || fail "successful verification writes volume, count and 0600 perms" "got: $got"
}

test_tampered_or_missing_state_refused() {
  local dir="$WORKSPACE/tampered"
  make_env "$dir"
  local out status

  # present but empty
  : >"$dir/verified"
  out=$(FAKE_MODE=ok run_script "$dir" --commit 2>&1)
  status=$?
  [ "$status" -ne 0 ] && pass "empty state file is refused" \
    || fail "empty state file is refused" "exit $status"

  # names a volume that does not exist
  printf 'volume=opencode-rehearsal-1_opencode-data\npid=1\ntimestamp=x\nsessions=5\n' \
    >"$dir/verified"
  out=$(FAKE_MODE=ok run_script "$dir" --commit 2>&1)
  status=$?
  [ "$status" -ne 0 ] && pass "state naming a missing volume is refused" \
    || fail "state naming a missing volume is refused" "exit $status"
  grep -qi 'missing' <<<"$out" \
    && pass "missing-volume refusal is explicit" \
    || fail "missing-volume refusal is explicit" "$out"

  # state absent entirely
  rm -f "$dir/verified"
  out=$(FAKE_MODE=ok run_script "$dir" --commit 2>&1)
  status=$?
  [ "$status" -ne 0 ] && pass "absent state file is refused" \
    || fail "absent state file is refused" "exit $status"
  [ ! -f "$dir/verified" ] && pass "a refused commit does not create a state file" \
    || fail "a refused commit does not create a state file"
}

test_orphan_sweep_removes_previous_runs() {
  local dir="$WORKSPACE/sweep"
  make_env "$dir"
  : >"$dir/state/volumes/opencode-rehearsal-11_opencode-data"
  : >"$dir/state/volumes/opencode-rehearsal-22_opencode-data"
  : >"$dir/state/volumes/opencode_opencode-data"
  # run only the sweep helper, with the fake docker reachable
  PATH="$FAKEBIN:$PATH" FAKE_STATE="$dir/state" bash -c '
    set -uo pipefail
    PROJECT_BASE=opencode-rehearsal
    PROJECT="$PROJECT_BASE-$$"
    log() { printf "%s\n" "$*"; }
    rehearsal_volume() { printf "%s_opencode-data" "$PROJECT"; }
    source <(sed -n "/^sweep_orphan_rehearsals()/,/^}/p" "$1")
    sweep_orphan_rehearsals
  ' _ "$SCRIPT" >"$dir/sweep.out" 2>&1
  [ ! -f "$dir/state/volumes/opencode-rehearsal-11_opencode-data" ] &&
    [ ! -f "$dir/state/volumes/opencode-rehearsal-22_opencode-data" ] \
    && pass "orphan rehearsal volumes from crashed runs are swept" \
    || fail "orphan rehearsal volumes from crashed runs are swept" \
      "$(ls "$dir/state/volumes") / $(cat "$dir/sweep.out" 2>/dev/null)"
  [ -f "$dir/state/volumes/opencode_opencode-data" ] \
    && pass "the sweep never touches the real data volume" \
    || fail "the sweep never touches the real data volume"
}

test_shim_forks() {
  grep -q 'hang) sleep 600 ;;' "$FAKEBIN/docker" \
    && pass "shim forks for the copy (real docker run shape)" \
    || fail "shim forks for the copy (real docker run shape)" "shim uses exec"
  grep -q 'exec sleep' "$FAKEBIN/docker" \
    && fail "shim does not exec into the sleep" \
    || pass "shim does not exec into the sleep"
}

test_commit_gate_is_structural() {
  # The gate must be the state file, not volume existence: a commit path that
  # only inspects a volume would re-open the interrupted-run hole.
  grep -q 'VERIFIED_FILE' "$SCRIPT" \
    && pass "commit consults the verified state file" \
    || fail "commit consults the verified state file"
  grep -q 'stage 1 did not complete or was interrupted' "$SCRIPT" \
    && pass "commit refusal is explicit about the missing verification" \
    || fail "commit refusal is explicit about the missing verification"
  # promotion must use the volume NAMED in the state file
  grep -q 'copy_volume_into "\$VERIFIED_VOLUME"' "$SCRIPT" \
    && pass "promotion copies the volume named in the state file" \
    || fail "promotion copies the volume named in the state file"
}

interrupt_and_assert_no_promotion "Ctrl-C mid-copy" ctrlc ctrlc
interrupt_and_assert_no_promotion "SIGHUP mid-copy" HUP hup
interrupt_and_assert_no_promotion "SIGTERM mid-copy" TERM term
test_verified_state_written_by_successful_rehearsal
test_tampered_or_missing_state_refused
test_orphan_sweep_removes_previous_runs
test_shim_forks
test_commit_gate_is_structural

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
