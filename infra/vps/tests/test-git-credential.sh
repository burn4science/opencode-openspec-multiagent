#!/usr/bin/env bash
# Behaviour tests for infra/vps/git-credential-github (the container's git
# credential helper). No framework, no external dependencies. Run with:
#
#   infra/vps/tests/test-git-credential.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
HELPER="$HERE/../git-credential-github"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-credential.XXXXXX")
cleanup() { rm -rf -- "$WORKSPACE"; }
trap cleanup EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

sample_token="ghp_test_token_value_1234567890"

test_helper_exists_and_is_executable() {
  [ -f "$HELPER" ] && [ -x "$HELPER" ] \
    && pass "helper exists and is executable" \
    || fail "helper exists and is executable" "expected $HELPER"
}

test_answers_get_with_env_value() {
  local out
  out=$(printf 'protocol=https\nhost=github.com\n\n' | GITHUB_PAT="$sample_token" "$HELPER" get)
  [ "$(sed -n 's/^username=//p' <<<"$out")" = "x-access-token" ] \
    && [ "$(sed -n 's/^password=//p' <<<"$out")" = "$sample_token" ] \
    && pass "get echoes the env token as password" \
    || fail "get echoes the env token as password" "got: $out"
}

test_get_without_token_provides_nothing() {
  local out status
  out=$(printf 'protocol=https\nhost=github.com\n\n' | env -u GITHUB_PAT "$HELPER" get)
  status=$?
  [ -z "$out" ] && [ "$status" -eq 0 ] \
    && pass "get without GITHUB_PAT prints nothing and succeeds" \
    || fail "get without GITHUB_PAT prints nothing and succeeds" "status $status, got: $out"
}

test_ignores_other_hosts() {
  local out
  out=$(printf 'protocol=https\nhost=gitlab.example.com\n\n' | GITHUB_PAT="$sample_token" "$HELPER" get)
  [ -z "$out" ] && pass "get for another host stays silent" \
    || fail "get for another host stays silent" "got: $out"
}

test_store_and_erase_are_noops() {
  local before after
  before=$(ls -A "$WORKSPACE")
  printf 'protocol=https\nhost=github.com\n\n' | GITHUB_PAT="$sample_token" "$HELPER" store
  printf 'protocol=https\nhost=github.com\n\n' | GITHUB_PAT="$sample_token" "$HELPER" erase
  after=$(ls -A "$WORKSPACE")
  [ "$before" = "$after" ] && pass "store/erase write nothing to disk" \
    || fail "store/erase write nothing to disk" "before: $before after: $after"
}

test_writes_nothing_to_disk() {
  local home
  home=$(mktemp -d "$WORKSPACE/home.XXXXXX")
  HOME="$home" XDG_CONFIG_HOME="$home/.config" GIT_CONFIG_GLOBAL=/dev/null \
    GITHUB_PAT="$sample_token" "$HELPER" get <<<"protocol=https
host=github.com
" >/dev/null
  [ "$(find "$home" -mindepth 1 | head -1)" = "" ] \
    && pass "get leaves HOME empty" \
    || fail "get leaves HOME empty" "found: $(find "$home" -mindepth 1)"
}

test_unknown_operation_fails() {
  "$HELPER" bogus </dev/null >/dev/null 2>&1
  [ "$?" -ne 0 ] && pass "unknown operation exits non-zero" \
    || fail "unknown operation exits non-zero"
}

test_helper_exists_and_is_executable
test_answers_get_with_env_value
test_get_without_token_provides_nothing
test_ignores_other_hosts
test_store_and_erase_are_noops
test_writes_nothing_to_disk
test_unknown_operation_fails

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
