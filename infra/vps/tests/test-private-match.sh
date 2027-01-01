#!/usr/bin/env bash
# Behaviour tests for infra/vps/private-match.sh (the session inclusion rule).
#
#   infra/vps/tests/test-private-match.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
MATCH="$HERE/../private-match.sh"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-private-match.XXXXXX")
cleanup() { rm -rf -- "$WORKSPACE"; }
trap cleanup EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

LIST="$WORKSPACE/list.txt"
cat > "$LIST" <<'EOF'
# comment line
/home/stefan/.agents

/home/stefan/DEV #exact
/home/stefan/DEV/NBA-Scout
EOF

expect_include() {
  local dir=$1 label=${2:-$1}
  if "$MATCH" "$dir" "$LIST"; then pass "included: $label"; else fail "included: $label"; fi
}

expect_exclude() {
  local dir=$1 label=${2:-$1}
  local status
  "$MATCH" "$dir" "$LIST"; status=$?
  if [ "$status" -eq 1 ]; then pass "excluded: $label"; else fail "excluded: $label" "exit $status"; fi
}

test_syntax() {
  bash -n "$MATCH" && pass "private-match.sh passes bash -n" || fail "private-match.sh passes bash -n"
}

test_usage() {
  "$MATCH" >/dev/null 2>&1
  [ "$?" -eq 2 ] && pass "missing argument exits 2" || fail "missing argument exits 2"
  "$MATCH" /x "$WORKSPACE/nope.txt" >/dev/null 2>&1
  [ "$?" -eq 2 ] && pass "missing inclusion file exits 2" || fail "missing inclusion file exits 2"
}

test_exact_match() {
  expect_include "/home/stefan/DEV/NBA-Scout"
  expect_include "/home/stefan/.agents"
  expect_include "/home/stefan/DEV"
}

test_prefix_match_on_boundary() {
  expect_include "/home/stefan/DEV/NBA-Scout/src" "project subdirectory"
  expect_include "/home/stefan/DEV/NBA-Scout/src/deep/dir" "nested deeper"
  expect_include "/home/stefan/.agents/skills/tdd" "harness subdirectory"
  expect_include "/home/stefan/DEV/NBA-Scout/" "trailing slash normalised"
}

test_no_partial_segment_match() {
  expect_exclude "/home/stefan/DEV/NBA-Scout-old" "sibling with shared name prefix"
  expect_exclude "/home/stefan/DEVX/NBA-Scout" "different parent with shared prefix"
  expect_exclude "/home/stefan/.agents-other" "shared prefix on harness dir"
}

test_exact_only_marker() {
  local list="$WORKSPACE/exact.txt"
  cat > "$list" <<'EOF'
/home/stefan/DEV #exact
/home/stefan/DEV/NBA-Scout
EOF
  "$MATCH" "/home/stefan/DEV" "$list" \
    && pass "exact-only entry matches the directory itself" \
    || fail "exact-only entry matches the directory itself"
  "$MATCH" "/home/stefan/DEV/CORES-X" "$list" \
    && fail "exact-only entry does not match subdirectories" \
    || pass "exact-only entry does not match subdirectories"
  "$MATCH" "/home/stefan/DEV/NBA-Scout/src" "$list" \
    && pass "plain entries still prefix-match below an exact-only sibling" \
    || fail "plain entries still prefix-match below an exact-only sibling"
}

test_foreign_directories() {
  expect_exclude "/home/stefan/DEV/ISNC21/globalplanner" "business project"
  expect_exclude "/home/stefan/DEV/CORES-X" "other project"
  expect_exclude "/workspace" "legacy path"
  expect_exclude "/tmp/opencode-skill-eval-abcd" "scratch directory"
  expect_exclude "/" "filesystem root"
}

test_real_inclusion_file() {
  local real="$HERE/../private-dirs.txt"
  [ -f "$real" ] && pass "private-dirs.txt exists" || { fail "private-dirs.txt exists"; return; }
  "$MATCH" "/home/stefan/DEV/bus-zeiterfassung" "$real" \
    && pass "real list includes a private project" \
    || fail "real list includes a private project"
  "$MATCH" "/home/stefan/DEV/CORES-X" "$real" \
    && fail "real list excludes business project CORES-X" \
    || pass "real list excludes business project CORES-X"
}

test_syntax
test_usage
test_exact_match
test_prefix_match_on_boundary
test_no_partial_segment_match
test_exact_only_marker
test_foreign_directories
test_real_inclusion_file

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
