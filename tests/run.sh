#!/usr/bin/env bash
# Run every test: hdrctl against a stub hyprctl (and a ddcutil stub that only
# refuses), the Hyprland Lua module under a mock hl (when Lua is installed),
# static checks of the QML and translations, and `omarchy plugin validate`
# (when the command is there).
#
#   tests/run.sh            run everything
#   VERBOSE=1 tests/run.sh  also print the output of passing tests
#   KEEP_TMP=1 tests/run.sh keep the temp dir
#
# Nothing here touches the real config, state or monitor: each test gets its
# own HOME and XDG dirs under a temp dir, and the stub dir is put first on
# PATH so only the stubs answer as hyprctl and ddcutil. Exits non-zero if any
# test fails.

set -uo pipefail

REPO=$(cd -P -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
STUBS="$REPO/tests/fixtures/bin"

for tool in jq awk; do
  command -v "$tool" >/dev/null || { echo "run.sh: $tool is required" >&2; exit 2; }
done

export PATH="$STUBS:$PATH"
# Refuse to run unless the stubs are what answers as hyprctl and ddcutil.
if [[ ${PATH%%:*} != "$STUBS" ||
  $(readlink -f -- "$(command -v hyprctl)") != "$STUBS/hyprctl" ||
  $(readlink -f -- "$(command -v ddcutil)") != "$STUBS/ddcutil" ]]; then
  echo "run.sh: refusing to run: the stubs in $STUBS are not first on PATH" >&2
  exit 2
fi

TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/omc-tests.XXXXXX") || exit 2
TEST_ROOT=$(cd -P -- "$TEST_ROOT" && pwd)
if [[ -z ${KEEP_TMP:-} ]]; then
  trap 'rm -rf -- "$TEST_ROOT"' EXIT
else
  echo "temp dir: $TEST_ROOT"
fi

# shellcheck source=lib.sh
source "$REPO/tests/lib.sh"
# Lua for the module tests, if there is one.
LUA=""
for l in lua5.4 lua; do command -v "$l" >/dev/null && { LUA=$(command -v "$l"); break; }; done

source "$REPO/tests/hdrctl_test.sh"
source "$REPO/tests/backlight_test.sh"
source "$REPO/tests/setup_test.sh"
source "$REPO/tests/lua_test.sh"
source "$REPO/tests/qml_test.sh"

section "omarchy plugin validate"
if command -v omarchy >/dev/null; then
  validate_test() {
    local out
    out=$(omarchy plugin validate "$REPO" 2>&1) || fail "omarchy plugin validate" "$out"
  }
  t "manifest and entry points pass omarchy plugin validate" validate_test
else
  skip "omarchy plugin validate" "omarchy is not installed"
fi

printf '\n%d passed, %d failed, %d skipped\n' "$PASSED" "$FAILED" "$SKIPPED"
if ((FAILED > 0)); then
  printf 'failed:\n'
  printf '  %s\n' "${FAILED_NAMES[@]}"
  exit 1
fi
exit 0
