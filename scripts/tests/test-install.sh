#!/usr/bin/env bash
# Behaviour tests for scripts/install.sh. No framework, no external dependencies.
#
# Each test runs the installer in a throwaway HOME against a fake checkout, so
# the real ~/.config/opencode is never touched. Run the whole suite with:
#
#   scripts/tests/test-install.sh
set -uo pipefail

HERE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd -- "$HERE/../.." && pwd)
INSTALL="$REPO/scripts/install.sh"

PASS=0
FAIL=0
WORKSPACE=$(mktemp -d "${TMPDIR:-/tmp}/test-install.XXXXXX")

cleanup() { rm -rf -- "$WORKSPACE"; }
trap cleanup EXIT

pass() { PASS=$((PASS + 1)); printf 'ok   - %s\n' "$1"; }
fail() { FAIL=$((FAIL + 1)); printf 'FAIL - %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }

# Build a fake checkout with the canonical layout and a throwaway HOME.
make_fixture() {
  FIXTURE_HOME=$(mktemp -d "$WORKSPACE/home.XXXXXX")
  FIXTURE_REPO=$(mktemp -d "$WORKSPACE/repo.XXXXXX")
  mkdir -p "$FIXTURE_REPO/agents" "$FIXTURE_REPO/skills/demo" \
    "$FIXTURE_REPO/opencode/plugins" "$FIXTURE_REPO/scripts"
  : >"$FIXTURE_REPO/AGENTS.md"
  : >"$FIXTURE_REPO/agents/developer.md"
  : >"$FIXTURE_REPO/skills/demo/SKILL.md"
  : >"$FIXTURE_REPO/opencode/opencode.json"
  : >"$FIXTURE_REPO/opencode/cli.json"
  : >"$FIXTURE_REPO/opencode/plugins/example.ts"
  cp "$INSTALL" "$FIXTURE_REPO/scripts/install.sh"
  ln -s "$FIXTURE_HOME" "$WORKSPACE/current-home"
}

# Run the fixture's installer with a clean environment and a fake config root.
run_install() {
  HOME="$FIXTURE_HOME" XDG_CONFIG_HOME="${FIXTURE_CONFIG_HOME:-$FIXTURE_HOME/.config}" \
    bash "$FIXTURE_REPO/scripts/install.sh" "$@" </dev/null
}

confdir() { printf '%s/opencode' "${FIXTURE_CONFIG_HOME:-$FIXTURE_HOME/.config}"; }

test_requires_executable_script() {
  [ -f "$INSTALL" ] && [ -x "$INSTALL" ] \
    && pass "install.sh exists and is executable" \
    || fail "install.sh exists and is executable" "expected $INSTALL to be an executable file"
}

test_syntax_is_valid() {
  bash -n "$INSTALL" && pass "install.sh passes bash -n" || fail "install.sh passes bash -n"
}

test_fresh_install_creates_symlinks() {
  make_fixture
  run_install >/dev/null 2>&1 || { fail "fresh install exits 0"; return; }
  local ok=true target
  for link in AGENTS.md agents skills opencode.json plugins; do
    target=$(confdir)/$link
    if [ ! -L "$target" ]; then
      ok=false
      printf '       missing symlink: %s\n' "$target"
    fi
  done
  $ok && pass "fresh install symlinks all canonical paths" || fail "fresh install symlinks all canonical paths"
  [ "$(readlink -f "$(confdir)/skills")" = "$(readlink -f "$FIXTURE_REPO/skills")" ] \
    && [ "$(readlink -f "$(confdir)/opencode.json")" = "$(readlink -f "$FIXTURE_REPO/opencode/opencode.json")" ] \
    && pass "symlinks resolve into the checkout (skills/, opencode.json)" \
    || fail "symlinks resolve into the checkout (skills/, opencode.json)"
  [ "$(cat "$(confdir)/agents/developer.md")" = "" ] && [ -f "$(confdir)/skills/demo/SKILL.md" ] \
    && pass "content is reachable through the symlinks" \
    || fail "content is reachable through the symlinks"
}

test_second_run_is_noop() {
  make_fixture
  run_install >/dev/null 2>&1
  local before after output status
  before=$(ls -lAR --time-style=full-iso "$(confdir)")
  output=$(run_install 2>&1)
  status=$?
  after=$(ls -lAR --time-style=full-iso "$(confdir)")
  [ "$status" -eq 0 ] && pass "second run exits 0" || fail "second run exits 0" "exit status $status"
  [ "$before" = "$after" ] && pass "second run leaves the tree untouched" || fail "second run leaves the tree untouched"
  grep -qi 'replace\|overwrite\|\[y/' <<<"$output" \
    && fail "second run asks nothing" "prompted: $output" \
    || pass "second run asks nothing"
}

test_refuses_real_file_without_confirmation() {
  make_fixture
  mkdir -p "$(confdir)"
  printf 'precious\n' >"$(confdir)/opencode.json"
  local output status
  output=$(run_install 2>&1)
  status=$?
  [ "$status" -ne 0 ] && pass "declining a conflicting file exits non-zero" \
    || fail "declining a conflicting file exits non-zero" "exit status $status"
  [ "$(cat "$(confdir)/opencode.json")" = "precious" ] && [ ! -L "$(confdir)/opencode.json" ] \
    && pass "declining leaves the real file unchanged" \
    || fail "declining leaves the real file unchanged"
  grep -q 'opencode.json' <<<"$output" && pass "declining names the conflicting path" \
    || fail "declining names the conflicting path" "output: $output"
  [ -L "$(confdir)/skills" ] && pass "unrelated paths are still installed" \
    || fail "unrelated paths are still installed" "skills was not linked"
}

test_real_file_is_replaced_with_yes() {
  make_fixture
  mkdir -p "$(confdir)"
  printf 'precious\n' >"$(confdir)/opencode.json"
  chmod 644 "$(confdir)/opencode.json"
  local output status
  output=$(run_install --yes 2>&1)
  status=$?
  [ "$status" -eq 0 ] && pass "--yes replaces a real file and exits 0" \
    || fail "--yes replaces a real file and exits 0" "exit status $status; $output"
  [ -L "$(confdir)/opencode.json" ] \
    && [ "$(readlink -f "$(confdir)/opencode.json")" = "$(readlink -f "$FIXTURE_REPO/opencode/opencode.json")" ] \
    && pass "--yes leaves a symlink into the checkout behind" \
    || fail "--yes leaves a symlink into the checkout behind"
}

test_non_empty_directory_is_a_conflict() {
  make_fixture
  mkdir -p "$(confdir)/agents"
  printf 'keep me\n' >"$(confdir)/agents/local.md"
  local output status
  # stdin closed: no confirmation is possible, so the directory must survive
  output=$(run_install 2>&1)
  status=$?
  [ "$status" -ne 0 ] && pass "non-empty directory conflict exits non-zero" \
    || fail "non-empty directory conflict exits non-zero" "exit status $status"
  [ "$(cat "$(confdir)/agents/local.md" 2>/dev/null)" = "keep me" ] \
    && [ ! -L "$(confdir)/agents" ] \
    && pass "non-empty directory and its content survive" \
    || fail "non-empty directory and its content survive"
  grep -qi 'agents' <<<"$output" && pass "non-empty directory conflict names the path" \
    || fail "non-empty directory conflict names the path" "output: $output"
  [ -L "$(confdir)/skills" ] && pass "the rest of the install still completes" \
    || fail "the rest of the install still completes"
}

test_foreign_symlink_is_replaced() {
  make_fixture
  mkdir -p "$(confdir)"
  ln -s /nonexistent/elsewhere "$(confdir)/agents"
  local output status
  output=$(run_install 2>&1)
  status=$?
  [ "$status" -eq 0 ] && pass "re-pointing a stale symlink exits 0" \
    || fail "re-pointing a stale symlink exits 0" "exit status $status; $output"
  [ "$(readlink -f "$(confdir)/agents")" = "$(readlink -f "$FIXTURE_REPO/agents")" ] \
    && pass "stale symlink is re-pointed at the checkout" \
    || fail "stale symlink is re-pointed at the checkout"
}

test_unrelated_files_survive() {
  make_fixture
  mkdir -p "$(confdir)/_archiv_agents"
  printf 'keep me\n' >"$(confdir)/_archiv_agents/old.md"
  printf 'keep me too\n' >"$(confdir)/node_modules_note.txt"
  run_install >/dev/null 2>&1
  [ "$(cat "$(confdir)/_archiv_agents/old.md")" = "keep me" ] \
    && [ "$(cat "$(confdir)/node_modules_note.txt")" = "keep me too" ] \
    && pass "unrelated files are untouched" \
    || fail "unrelated files are untouched"
}

test_honours_xdg_config_home() {
  make_fixture
  FIXTURE_CONFIG_HOME=$(mktemp -d "$WORKSPACE/xdg.XXXXXX")
  run_install >/dev/null 2>&1
  [ -L "$FIXTURE_CONFIG_HOME/opencode/skills" ] && [ ! -e "$FIXTURE_HOME/.config/opencode/skills" ] \
    && pass "honours XDG_CONFIG_HOME" \
    || fail "honours XDG_CONFIG_HOME"
}

test_seeds_cli_json_without_linking() {
  make_fixture
  run_install >/dev/null 2>&1
  local target="$(confdir)/cli.json"
  [ -f "$target" ] && [ ! -L "$target" ] \
    && pass "cli.json is seeded as a real file, not a symlink" \
    || fail "cli.json is seeded as a real file, not a symlink"
  cmp -s "$target" "$FIXTURE_REPO/opencode/cli.json" \
    && pass "seeded cli.json matches the versioned default" \
    || fail "seeded cli.json matches the versioned default"
}

test_never_touches_existing_cli_json() {
  make_fixture
  mkdir -p "$(confdir)"
  printf '{"live":"tui state"}\n' >"$(confdir)/cli.json"
  local output status
  output=$(run_install 2>&1)
  status=$?
  [ "$status" -eq 0 ] && pass "a live cli.json is not a conflict" \
    || fail "a live cli.json is not a conflict" "exit status $status; $output"
  [ "$(cat "$(confdir)/cli.json")" = '{"live":"tui state"}' ] \
    && pass "a live cli.json is left byte-identical" \
    || fail "a live cli.json is left byte-identical"
}

test_reports_missing_checkout_content() {
  make_fixture
  rm -rf "$FIXTURE_REPO/skills"
  run_install >/dev/null 2>&1
  local status=$?
  [ "$status" -ne 0 ] && pass "missing checkout content is a hard error" \
    || fail "missing checkout content is a hard error" "exit status $status"
}

test_requires_executable_script
test_syntax_is_valid
test_fresh_install_creates_symlinks
test_second_run_is_noop
test_refuses_real_file_without_confirmation
test_real_file_is_replaced_with_yes
test_non_empty_directory_is_a_conflict
test_foreign_symlink_is_replaced
test_unrelated_files_survive
test_honours_xdg_config_home
test_seeds_cli_json_without_linking
test_never_touches_existing_cli_json
test_reports_missing_checkout_content

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
