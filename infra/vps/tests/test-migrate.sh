#!/usr/bin/env bash
# Behaviour tests for infra/vps/migrate.sh argument validation only.
#
# The destructive stages are exercised end to end on the VPS against a
# synthetic staging tree (see the change's verification evidence); these tests
# cover what is testable without Docker: refusal of bad input, and that every
# rejection happens BEFORE anything is copied or created.
#
#   infra/vps/tests/test-migrate.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT="$HERE/../migrate.sh"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-migrate.XXXXXX")
cleanup() { rm -rf -- "$WORKSPACE"; }
trap cleanup EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

test_exists_and_executable() {
  [ -f "$SCRIPT" ] && [ -x "$SCRIPT" ] \
    && pass "migrate.sh exists and is executable" \
    || fail "migrate.sh exists and is executable" "expected $SCRIPT"
}

test_syntax() {
  bash -n "$SCRIPT" && pass "migrate.sh passes bash -n" || fail "migrate.sh passes bash -n"
}

test_help_exits_zero() {
  local out status
  out=$("$SCRIPT" --help 2>&1); status=$?
  [ "$status" -eq 0 ] && grep -q 'migrate.sh' <<<"$out" \
    && pass "--help prints usage and exits 0" \
    || fail "--help prints usage and exits 0" "status $status"
}

test_unknown_flag_rejected() {
  local out status
  out=$("$SCRIPT" --bogus 2>&1); status=$?
  [ "$status" -eq 2 ] && grep -qi 'unknown' <<<"$out" \
    && pass "unknown flag exits 2 and names the problem" \
    || fail "unknown flag exits 2 and names the problem" "status $status, out: $out"
}

test_missing_staging_dir_aborts_non_destructively() {
  local out status

  out=$(STAGING="$WORKSPACE/absent" "$SCRIPT" 2>&1); status=$?
  [ "$status" -ne 0 ] && pass "missing staging dir exits non-zero" \
    || fail "missing staging dir exits non-zero" "status $status"
  grep -qi 'staging' <<<"$out" && pass "missing staging dir names the problem" \
    || fail "missing staging dir names the problem" "out: $out"
  [ -z "$(ls -A "$WORKSPACE" 2>/dev/null)" ] && pass "missing staging dir creates nothing" \
    || fail "missing staging dir creates nothing" "found: $(ls -A "$WORKSPACE")"
}

test_empty_staging_dir_rejected() {
  mkdir -p "$WORKSPACE/empty"
  local out status
  out=$(STAGING="$WORKSPACE/empty" "$SCRIPT" 2>&1); status=$?
  [ "$status" -ne 0 ] && pass "empty staging dir exits non-zero" \
    || fail "empty staging dir exits non-zero" "status $status"
  grep -qi 'empty' <<<"$out" && pass "empty staging dir says it is empty" \
    || fail "empty staging dir says it is empty" "out: $out"
}

test_requires_dockerfile_context() {
  # without a compose file next to the script there is nothing to run
  local staged
  staged="$WORKSPACE/staged"
  mkdir -p "$staged"
  : >"$staged/opencode.db"
  local out status
  out=$(STAGING="$staged" COMPOSE_FILE="$WORKSPACE/nope.yml" "$SCRIPT" 2>&1); status=$?
  [ "$status" -ne 0 ] && pass "missing compose file exits non-zero" \
    || fail "missing compose file exits non-zero" "status $status"
  grep -qi 'compose' <<<"$out" && pass "missing compose file names the problem" \
    || fail "missing compose file names the problem" "out: $out"
}

test_commit_requires_explicit_opt_in() {
  local staged
  staged="$WORKSPACE/staged2"
  mkdir -p "$staged"
  : >"$staged/opencode.db"
  # stdin closed and no flag: must never reach the copy
  local out status
  out=$(STAGING="$staged" "$SCRIPT" </dev/null 2>&1); status=$?
  [ "$status" -ne 0 ] && pass "no confirmation aborts with non-zero" \
    || fail "no confirmation aborts with non-zero" "status $status"
  grep -qiE 'abort|confirm|declin' <<<"$out" && pass "abort message explains why" \
    || fail "abort message explains why" "out: $out"
}

test_commit_refuses_without_verified_state() {
  local staged envf verified
  staged="$WORKSPACE/staged3"
  envf="$WORKSPACE/fake.env"
  verified="$WORKSPACE/not-yet-verified"
  mkdir -p "$staged"
  : >"$staged/opencode.db"
  cat >"$envf" <<'EOF'
OPENCODE_WG_IP=192.0.2.1
OPENCODE_PASSWORD=dummy
EOF
  local out status
  # No verified state: --commit must refuse rather than copy anything, even if
  # a (partial) rehearsal volume happened to exist.
  out=$(STAGING="$staged" ENV_FILE="$envf" VERIFIED_FILE="$verified" \
    "$SCRIPT" --commit 2>&1); status=$?
  [ "$status" -ne 0 ] && pass "--commit without a verified state exits non-zero" \
    || fail "--commit without a verified state exits non-zero" "status $status"
  grep -qi 'stage 1 did not complete\|interrupted' <<<"$out" \
    && pass "--commit explains that stage 1 did not complete" \
    || fail "--commit explains that stage 1 did not complete" "out: $out"
  [ ! -f "$verified" ] && pass "a refused commit writes no verified state" \
    || fail "a refused commit writes no verified state"
}

test_inclusion_file_is_present() {
  local inc
  inc="$HERE/../private-dirs.txt"
  [ -f "$inc" ] && pass "private-dirs.txt ships with the tooling" \
    || fail "private-dirs.txt ships with the tooling"
  grep -q '/home/stefan/.agents' "$inc" && pass "inclusion list covers the harness dir" \
    || fail "inclusion list covers the harness dir"
  grep -q '/home/stefan/DEV #exact' "$inc" && pass "DEV root is marked exact-only" \
    || fail "DEV root is marked exact-only"
}

test_exists_and_executable
test_syntax
test_help_exits_zero
test_unknown_flag_rejected
test_missing_staging_dir_aborts_non_destructively
test_empty_staging_dir_rejected
test_requires_dockerfile_context
test_commit_requires_explicit_opt_in
test_commit_refuses_without_verified_state
test_inclusion_file_is_present

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
