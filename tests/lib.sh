# Test helpers, sourced by tests/run.sh. Each test runs in a subshell of its
# own with HOME and every XDG directory inside a fresh temp dir, and hdrctl is
# only ever run through hc, which refuses to run outside that sandbox or with
# the real hyprctl or ddcutil on PATH.

: "${REPO:?}" "${STUBS:?}" "${TEST_ROOT:?}"
HDRCTL="$REPO/hdrctl"
FIXTURES="$REPO/tests/fixtures"
GIGA="GIGA-BYTE TECHNOLOGY CO. LTD. Gigabyte M32U SN0000000001"
EXAMPLE="Example Co HDR27 0001"
EVAL_LINE='hyprctl eval if o.monitor_control then o.monitor_control.apply() else error("monitor-control is not loaded") end'

PASSED=0 FAILED=0 SKIPPED=0
FAILED_NAMES=()

# --- Sandbox -----------------------------------------------------------------

sandbox() {
  SANDBOX="$1"
  export HOME="$SANDBOX/home"
  export XDG_STATE_HOME="$SANDBOX/state"
  export XDG_CONFIG_HOME="$SANDBOX/config"
  export XDG_RUNTIME_DIR="$SANDBOX/run"
  export XDG_CACHE_HOME="$SANDBOX/cache"
  export XDG_DATA_HOME="$SANDBOX/data"
  export STUB_LOG="$SANDBOX/stub.log"
  unset STUB_MONITORS STUB_EVAL_OUTPUT STUB_EVAL_EXIT STUB_DDC_DETECT STUB_DDC_VALUE \
    STUB_DDC_GET_EXIT STUB_DDC_SET_EXIT STUB_DDC_BAD_BUS OMARCHY_PATH
  mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
  chmod 700 "$XDG_RUNTIME_DIR"
  : >"$STUB_LOG"
  cd "$SANDBOX" || exit 99
}

# The guard every hdrctl run goes through.
safe_env() {
  local v
  for v in HOME XDG_STATE_HOME XDG_CONFIG_HOME XDG_RUNTIME_DIR STUB_LOG; do
    [[ ${!v:-} == "$TEST_ROOT"/* && ${!v} != *..* ]] || { echo "REFUSING: $v=${!v:-} is outside $TEST_ROOT" >&2; return 1; }
  done
  local h d
  h=$(command -v hyprctl) && h=$(readlink -f -- "$h")
  [[ $h == "$STUBS/hyprctl" ]] || { echo "REFUSING: hyprctl resolves to '$h', not the stub" >&2; return 1; }
  if d=$(command -v ddcutil); then
    d=$(readlink -f -- "$d")
    [[ $d == "$STUBS/ddcutil" ]] || { echo "REFUSING: ddcutil resolves to '$d', not the stub" >&2; return 1; }
  fi
}

hc() {
  safe_env || exit 99
  "$HDRCTL" "$@"
}

# Run hdrctl, keeping stdout in OUT, stderr in ERR and the exit code in RC.
run() {
  OUT=$(hc "$@" 2>"$SANDBOX/.stderr")
  RC=$?
  ERR=$(<"$SANDBOX/.stderr")
}

STATE_FILE_REL="omarchy-monitor-control/settings"
settings_file() { printf '%s' "$XDG_STATE_HOME/$STATE_FILE_REL"; }

# write_settings key=value ... (a fresh file)
write_settings() {
  mkdir -p "$XDG_STATE_HOME/omarchy-monitor-control"
  printf '%s\n' "$@" >"$(settings_file)"
}

setting() { sed -n "s/^$1=//p" "$(settings_file)" 2>/dev/null; }

# A fingerprint of every file under the state, config and runtime dirs.
snapshot() {
  local d
  for d in "$XDG_STATE_HOME" "$XDG_CONFIG_HOME" "$XDG_RUNTIME_DIR"; do
    [[ -d $d ]] || { echo "absent $d"; continue; }
    find "$d" -printf '%P %y %m\n' | LC_ALL=C sort
    find "$d" -type f -print0 | LC_ALL=C sort -z | xargs -0r sha256sum
  done
}

# A Hyprland Lua config to set up in: hyprland.lua and Omarchy's monitors.lua.
make_hypr() {
  mkdir -p "$XDG_CONFIG_HOME/hypr"
  printf -- '-- test hyprland.lua\n' >"$XDG_CONFIG_HOME/hypr/hyprland.lua"
  cp "${1:-$FIXTURES/monitors.lua}" "$XDG_CONFIG_HOME/hypr/monitors.lua"
}

# --- Assertions --------------------------------------------------------------

fail() {
  printf '    FAIL: %s\n' "$1"
  shift
  local line
  for line in "$@"; do printf '          %s\n' "$line"; done
  : >"$SANDBOX/.failed"
}

eq() {  # eq DESC EXPECTED ACTUAL
  [[ $2 == "$3" ]] || fail "$1" "expected: $(printf '%q' "$2")" "actual:   $(printf '%q' "$3")"
}

ok() {  # ok DESC COMMAND...
  local d="$1"; shift
  "$@" || fail "$d" "command failed: $*"
}

not_ok() {
  local d="$1"; shift
  ! "$@" || fail "$d" "command succeeded: $*"
}

rc_is() { eq "$1: exit code (stderr: ${ERR:0:200})" "$2" "$RC"; }

# jqeq DESC FILTER EXPECTED: run FILTER on $OUT, compare the compact result.
jqeq() {
  local got
  # Numbers compared by value: jq keeps a literal 119.91000 or 1.0 as written.
  got=$(jq -c "($2) | walk(if type == \"number\" then . + 0 else . end)" <<<"$OUT" 2>&1) || got="(jq failed: $got; OUT=${OUT:0:300})"
  eq "$1" "$3" "$got"
}

contains() {  # contains DESC NEEDLE HAYSTACK
  [[ $3 == *"$2"* ]] || fail "$1" "missing: $2" "in: ${3:0:400}"
}

lacks() {
  [[ $3 != *"$2"* ]] || fail "$1" "unexpected: $2" "in: ${3:0:400}"
}

same_file() {  # same_file DESC A B (byte-identical)
  cmp -s -- "$2" "$3" || fail "$1" "$(diff <(od -c -- "$2") <(od -c -- "$3") | head -8)"
}

count_lines() { grep -cF -- "$1" "$2" 2>/dev/null || true; }

# --- Runner ------------------------------------------------------------------

# Every hyprctl call any test makes must be the monitor list or the one fixed
# eval; ddcutil setvcp only from the brightness tests.
check_stub_log() {
  local log="$1" allow_setvcp="$2" line bad=()
  while IFS= read -r line; do
    case $line in
      "hyprctl monitors all -j" | "$EVAL_LINE") ;;
      "ddcutil detect --terse" | "ddcutil --bus "*" getvcp 10 --terse") ;;
      "ddcutil --bus "*" setvcp 10 "*) [[ $allow_setvcp == 1 ]] || bad+=("$line") ;;
      *) bad+=("$line") ;;
    esac
  done <"$log"
  ((${#bad[@]} == 0)) || { fail "only the fixed hyprctl/ddcutil calls are made" "${bad[@]}"; return 1; }
}

# t NAME FUNCTION: run one test in its own sandbox.
t() {
  local name="$1" fn="$2" dir
  dir=$(mktemp -d "$TEST_ROOT/t.XXXXXX")
  local out
  out=$(
    sandbox "$dir"
    set +e
    "$fn"
    check_stub_log "$STUB_LOG" "${ALLOW_SETVCP:-0}"
    exit 0
  ) 2>&1
  local rc=$?
  if ((rc != 0)) || [[ -e $dir/.failed ]]; then
    FAILED=$((FAILED + 1)); FAILED_NAMES+=("$name")
    printf '  not ok  %s\n' "$name"
    [[ -n $out ]] && printf '%s\n' "$out"
    ((rc != 0)) && printf '    (test exited %d)\n' "$rc"
  else
    PASSED=$((PASSED + 1))
    printf '  ok      %s\n' "$name"
    [[ -n ${VERBOSE:-} && -n $out ]] && printf '%s\n' "$out"
  fi
}

skip() {
  SKIPPED=$((SKIPPED + 1))
  printf '  SKIP    %s (%s)\n' "$1" "$2"
}

section() { printf '\n%s\n' "$1"; }
