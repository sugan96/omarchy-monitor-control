# hypr/monitor-control.lua under a mock Hyprland (tests/lua/module_test.lua).
# Sourced by run.sh; skipped when no Lua interpreter is installed.

section "Lua module (hypr/monitor-control.lua)"

if [[ -z $LUA ]]; then
  skip "Lua module tests" "no lua5.4 or lua on PATH"
else
  # Omarchy's own wide-gamut.lua when it is installed, else the copy kept
  # with the fixtures (from Omarchy 4.0.0.alpha).
  WIDE_GAMUT="${OMARCHY_PATH:-/usr/share/omarchy}/default/hypr/wide-gamut.lua"
  [[ -r $WIDE_GAMUT ]] || WIDE_GAMUT="$FIXTURES/wide-gamut.lua"
  printf '  (%s, %s)\n' "$("$LUA" -v 2>&1 | head -n1)" "$WIDE_GAMUT"

  lua_dir=$(mktemp -d "$TEST_ROOT/lua.XXXXXX")
  mkdir -p "$lua_dir/state/omarchy-monitor-control"
  lua_out=$(cd "$lua_dir" && HOME="$lua_dir" "$LUA" "$REPO/tests/lua/module_test.lua" unit "$REPO" "$lua_dir/state" "$WIDE_GAMUT" 2>&1)
  lua_rc=$?
  lua_seen=0
  while IFS= read -r line; do
    case $line in
      "ok - "*) PASSED=$((PASSED + 1)); lua_seen=1; printf '  ok      %s\n' "${line#ok - }" ;;
      "not ok - "*) FAILED=$((FAILED + 1)); lua_seen=1; FAILED_NAMES+=("lua: ${line#not ok - }"); printf '  not ok  %s\n' "${line#not ok - }" ;;
      *) printf '  %s\n' "$line" ;;
    esac
  done <<<"$lua_out"
  if ((lua_seen == 0 || (lua_rc != 0 && FAILED == 0))); then
    FAILED=$((FAILED + 1)); FAILED_NAMES+=("lua: module_test.lua crashed (exit $lua_rc)")
    printf '  not ok  module_test.lua crashed (exit %d)\n' "$lua_rc"
  fi
fi
