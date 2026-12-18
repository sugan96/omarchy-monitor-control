# hdrctl setup / unsetup / status against a sandboxed hypr/monitors.lua.
# Sourced by run.sh.

LOAD_BEGIN="-- >>> omarchy-monitor-control: load >>>"
LOAD_END="-- <<< omarchy-monitor-control: load <<<"
APPLY_BEGIN="-- >>> omarchy-monitor-control: apply >>>"
APPLY_END="-- <<< omarchy-monitor-control: apply <<<"

MONITORS_LUA_REL="hypr/monitors.lua"
mlua() { printf '%s' "$XDG_CONFIG_HOME/$MONITORS_LUA_REL"; }
backups() { find "$(dirname -- "$1")" -maxdepth 1 -name "$(basename -- "$1").bak.*" | LC_ALL=C sort; }

# A monitors.lua with live rules, as a user would have it.
RULES_LUA='-- my monitors
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.6 })
hl.monitor({ output = "DP-2", mode = "3840x2160@144", position = "0x0", scale = 1.5 })

hl.config({ misc = { vrr = 2 } })'

section "hdrctl setup and unsetup"

# check_installed FILE: one load block first, one apply block last, the
# module path of this checkout.
check_installed() {
  local f="$1"
  eq "load block first" "$LOAD_BEGIN" "$(head -n1 "$f")"
  eq "apply block last" "$APPLY_END" "$(tail -n1 "$f")"
  local m
  for m in "$LOAD_BEGIN" "$LOAD_END" "$APPLY_BEGIN" "$APPLY_END"; do
    eq "one $m" 1 "$(grep -cxF -- "$m" "$f")"
  done
  eq "loads this checkout's module" 1 "$(grep -cxF -- "  local module = \"$HDRCTL_MODULE\"" "$f")"
}
HDRCTL_MODULE="$REPO/hypr/monitor-control.lua"

test_setup_template() {
  make_hypr
  local f; f=$(mlua)
  cp -p "$f" "$SANDBOX/orig"
  run status
  jqeq "status before" '[.installed, .current, .luaConfig, .monitorsLuaExists, .canSetup, .reason]' '[false,false,true,true,true,""]'
  run setup
  rc_is "setup" 0
  jqeq "status after" '[.installed, .current, .installedModule == .module, .legacyHdrModule]' '[true,true,true,false]'
  check_installed "$f"
  contains "the original is kept between the blocks" "$(<"$SANDBOX/orig")" "$(<"$f")"
  local b; b=$(backups "$f")
  eq "one backup" 1 "$(grep -c . <<<"$b")"
  same_file "the backup is the original" "$SANDBOX/orig" "$b"
  eq "mode kept" "$(stat -c %a "$SANDBOX/orig")" "$(stat -c %a "$f")"
  eq "no temp files left" "" "$(find "$(dirname "$f")" -name 'monitors.lua.??????')"
  eq "setup never calls hyprctl" "" "$(<"$STUB_LOG")"

  cp -p "$f" "$SANDBOX/installed"
  run setup
  rc_is "setup again" 0
  same_file "setup is idempotent" "$SANDBOX/installed" "$f"
  eq "and makes no second backup" 1 "$(backups "$f" | grep -c .)"

  run unsetup
  rc_is "unsetup" 0
  jqeq "status after unsetup" '[.installed, .current, .canSetup]' '[false,false,true]'
  same_file "setup + unsetup gives the original back" "$SANDBOX/orig" "$f"
  cp -p "$f" "$SANDBOX/after"
  run unsetup
  rc_is "unsetup again" 0
  same_file "unsetup is idempotent" "$SANDBOX/after" "$f"
}
t "setup on Omarchy's monitors.lua, idempotent, byte-identical unsetup" test_setup_template

# round_trip NAME CONTENT-FILE
round_trip() {
  make_hypr "$2"
  local f; f=$(mlua)
  run setup
  [[ $RC == 0 ]] || { fail "$1: setup (exit $RC)" "$ERR"; return; }
  check_installed "$f"
  run setup
  run unsetup
  [[ $RC == 0 ]] || { fail "$1: unsetup (exit $RC)" "$ERR"; return; }
  same_file "$1: round trip is byte-identical" "$2" "$f"
}

test_setup_round_trips() {
  local d="$SANDBOX/cases"
  mkdir -p "$d"
  printf '%s\n' "$RULES_LUA" >"$d/rules"
  printf '%s' "$RULES_LUA" >"$d/no-final-newline"
  printf '%s\n\n\n' "$RULES_LUA" >"$d/trailing-blanks"
  printf '\n\n%s\n' "$RULES_LUA" >"$d/leading-blanks"
  : >"$d/empty"
  printf '\n' >"$d/one-newline"
  printf -- '-- only a comment\n' >"$d/comment"
  printf '%s\r\n' 'hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })' >"$d/crlf"
  printf '%s\n' "local x = 1" "" "" "local y = 2" >"$d/inner-blanks"
  local c
  for c in rules no-final-newline trailing-blanks leading-blanks empty one-newline comment crlf inner-blanks; do
    rm -rf "$XDG_CONFIG_HOME"
    round_trip "$c" "$d/$c"
  done
}
t "setup + unsetup round trips on edge-case files" test_setup_round_trips

test_setup_symlink() {
  make_hypr
  mkdir -p "$SANDBOX/dotfiles"
  printf '%s\n' "$RULES_LUA" >"$SANDBOX/dotfiles/monitors.lua"
  cp -p "$SANDBOX/dotfiles/monitors.lua" "$SANDBOX/orig"
  ln -sfn ../../dotfiles/monitors.lua "$(mlua)"
  run setup
  rc_is "setup through a symlink" 0
  ok "monitors.lua is still a symlink" test -L "$(mlua)"
  eq "pointing where it did" "../../dotfiles/monitors.lua" "$(readlink "$(mlua)")"
  check_installed "$SANDBOX/dotfiles/monitors.lua"
  eq "backup beside the real file" 1 "$(backups "$SANDBOX/dotfiles/monitors.lua" | grep -c .)"
  eq "no backup beside the link" "" "$(backups "$(mlua)")"
  run status
  jqeq "status sees it" '.installed' true
  run unsetup
  rc_is "unsetup through a symlink" 0
  ok "still a symlink" test -L "$(mlua)"
  same_file "round trip through a symlink" "$SANDBOX/orig" "$SANDBOX/dotfiles/monitors.lua"
}
t "setup through a symlinked monitors.lua" test_setup_symlink

# refused DESC EXIT: setup is refused with EXIT and changes nothing.
refused() {
  local before; before=$(snapshot)
  run setup
  rc_is "$1" "${2:-2}"
  eq "$1: nothing changed" "$before" "$(snapshot)"
}

test_setup_refusals() {
  mkdir -p "$XDG_CONFIG_HOME/hypr"
  cp "$FIXTURES/monitors.lua" "$(mlua)"
  refused "no hyprland.lua"
  contains "says why" "hyprland.lua" "$ERR"
  run status
  jqeq "status: no-lua-config" '[.canSetup, .reason]' '[false,"no-lua-config"]'

  rm -rf "$XDG_CONFIG_HOME"
  make_hypr
  rm "$(mlua)"
  refused "no monitors.lua"
  ok "monitors.lua not created" test ! -e "$(mlua)"
  run status
  jqeq "status: no-monitors-lua" '[.canSetup, .reason, .monitorsLuaExists]' '[false,"no-monitors-lua",false]'
  run unsetup
  rc_is "unsetup with no monitors.lua" 0

  local m
  for m in "$LOAD_BEGIN" "$APPLY_BEGIN"; do
    printf '%s\n' "$RULES_LUA" "$m" 'print("half a block")' >"$(mlua)"
    refused "begin marker without its end ($m)"
    contains "says why" "without its end marker" "$ERR"
    local before; before=$(snapshot)
    run unsetup
    rc_is "unsetup refuses it too" 2
    eq "unsetup changed nothing" "$before" "$(snapshot)"
  done

  printf '%s\n' "$RULES_LUA" "return M" "-- trailing comment" "" >"$(mlua)"
  refused "file ending in return"
  contains "says why" "return" "$ERR"
}
t "setup refuses: no hyprland.lua, no monitors.lua, unmatched marker, return" test_setup_refusals

test_setup_unwritable() {
  ((EUID != 0)) || { echo "    (root can write anything: skipped)"; return; }
  make_hypr
  chmod 444 "$(mlua)"
  refused "read-only monitors.lua"
  contains "says why" "not writable" "$ERR"
}
t "setup refuses a read-only monitors.lua" test_setup_unwritable

# A copy of the plugin at a path that can't go into a Lua string.
test_setup_unsafe_path() {
  local name
  for name in 'plug in' "it's" 'a"b' 'a]]b' 'a\b' $'a\nb' 'a$(id)b'; do
    rm -rf "$XDG_CONFIG_HOME"
    make_hypr
    local dir="$SANDBOX/copies/$name/sugan.monitor-control"
    mkdir -p "$dir/hypr"
    cp "$REPO/hdrctl" "$dir/"
    cp "$REPO/hypr/monitor-control.lua" "$dir/hypr/"
    HDRCTL="$dir/hdrctl" refused "install path $(printf '%q' "$name")"
    HDRCTL="$dir/hdrctl" run status
    jqeq "status: unsafe-path for $(printf '%q' "$name")" '[.canSetup, .reason]' '[false,"unsafe-path"]'
  done
}
t "setup refuses an install path that is unsafe in Lua" test_setup_unsafe_path

test_setup_repoint() {
  make_hypr
  local f; f=$(mlua)
  printf '%s\n' "$RULES_LUA" >"$f"
  cp -p "$f" "$SANDBOX/orig"
  # Install from another copy first.
  local other="$SANDBOX/other/sugan.monitor-control"
  mkdir -p "$other/hypr"
  cp "$REPO/hdrctl" "$other/"
  cp "$REPO/hypr/monitor-control.lua" "$other/hypr/"
  HDRCTL="$other/hdrctl" run setup
  rc_is "setup from another copy" 0
  run status
  jqeq "this copy sees another's blocks" '[.installed, .current, .installedModule]' \
    "[true,false,\"$other/hypr/monitor-control.lua\"]"
  run apply
  rc_is "apply works while another copy is installed" 0
  run setup
  rc_is "setup from this copy" 0
  jqeq "now this copy" '[.installed, .current]' '[true,true]'
  check_installed "$f"
  run unsetup
  same_file "unsetup still gives the original back" "$SANDBOX/orig" "$f"
}
t "setup re-points blocks installed by another copy" test_setup_repoint

test_status_legacy() {
  make_hypr
  printf '%s\n' "$RULES_LUA" 'require("hypr.hdr")' >"$(mlua)"
  run status
  jqeq "require of hypr.hdr is reported" .legacyHdrModule true
  printf '%s\n' "$RULES_LUA" "-- require('hypr.hdr')" >"$(mlua)"
  run status
  jqeq "a commented-out one is not" .legacyHdrModule false
}
t "status reports the hand-made hypr.hdr setup" test_status_legacy

test_setup_lua_runs() {
  [[ -n $LUA ]] || { echo "    (no lua: only the shape is checked)"; return; }
  make_hypr
  printf '%s\n' "$RULES_LUA" >"$(mlua)"
  run setup
  write_settings "output=$GIGA" enabled=1 sdrbrightness=1.3 sdrsaturation=1.1 "mode=3840x2160@97.98"
  local out
  out=$("$LUA" "$REPO/tests/lua/module_test.lua" integration "$REPO" "$XDG_STATE_HOME" "$(mlua)" 2>&1) ||
    fail "the set-up monitors.lua runs under a mock Hyprland" "$out"
  [[ -z ${VERBOSE:-} ]] || printf '%s\n' "$out"
}
t "the set-up monitors.lua loads the module and applies (Lua)" test_setup_lua_runs

# Blocks as earlier versions of setup wrote them ("\n\n" before the apply
# block, trailing newlines of the original dropped), and as moved by hand.
test_unsetup_other_layouts() {
  make_hypr
  local load apply f; f=$(mlua)
  run setup
  load=$(sed -n "/^$LOAD_BEGIN\$/,/^$LOAD_END\$/p" "$f")
  apply=$(sed -n "/^$APPLY_BEGIN\$/,/^$APPLY_END\$/p" "$f")
  printf '%s\n\n%s\n\n%s\n' "$load" "$RULES_LUA" "$apply" >"$f"
  run unsetup
  rc_is "unsetup of the 0.3.0 layout" 0
  eq "0.3.0 layout: the rules back, ending in one newline" "$(printf '%s\n' "$RULES_LUA" | od -c)" "$(od -c <"$f")"

  printf '%s\n\n%s\n\n%s\n%s\n' "$load" "local a = 1" "$apply" "local b = 2" >"$f"
  run unsetup
  rc_is "unsetup with the apply block moved up" 0
  eq "lines around it kept, its blank line taken" $'local a = 1\nlocal b = 2' "$(<"$f")"

  printf '%s\n' "x = 1 $LOAD_BEGIN" "y = 2" >"$f"
  cp "$f" "$SANDBOX/inline"
  run status
  jqeq "a marker inside a line is not a block" .installed false
  run unsetup
  same_file "and unsetup leaves it" "$SANDBOX/inline" "$f"
}
t "unsetup of older and hand-moved layouts" test_unsetup_other_layouts
