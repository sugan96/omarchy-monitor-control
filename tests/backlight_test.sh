# backlight: whether a display's backlight moves when it's told to. Sourced by
# run.sh; Omarchy's brightness command is a stub that keeps a level in a file.

section "backlight"

# fake_brightness LEVEL MODE: moves | locked | dropfirst | unreadable
fake_brightness() {
  mkdir -p "$SANDBOX/bin"
  echo "$1" >"$SANDBOX/level"
  echo "$2" >"$SANDBOX/mode"
  cat >"$SANDBOX/bin/omarchy-brightness-display" <<'STUB'
#!/usr/bin/env bash
mode=$(<"$SANDBOX/mode") last=${!#}
if [[ $last != *% ]]; then
  [[ $mode != unreadable ]] || exit 1
  cat "$SANDBOX/level"; exit 0
fi
echo "$*" >>"$SANDBOX/sets"
case $mode in
  moves) echo "${last%\%}" >"$SANDBOX/level" ;;
  dropfirst) echo moves >"$SANDBOX/mode" ;;
esac
STUB
  chmod +x "$SANDBOX/bin/omarchy-brightness-display"
  : >"$SANDBOX/sets"
  export SANDBOX PATH="$SANDBOX/bin:$PATH" BACKLIGHT_WAIT=0
}

test_backlight_results() {
  fake_brightness 73 moves
  eq "a backlight that moves" moved "$("$REPO/backlight" DP-2 40)"
  eq "is set" 40 "$(<"$SANDBOX/level")"
  eq "once, on the named display" "--no-osd --monitor DP-2 40%" "$(<"$SANDBOX/sets")"
  fake_brightness 73 locked
  eq "accepted but unmoved twice is locked" locked "$("$REPO/backlight" DP-2 40)"
  eq "after two sets" 2 "$(grep -c . "$SANDBOX/sets")"
  fake_brightness 73 dropfirst
  eq "one dropped set is not a lock" moved "$("$REPO/backlight" DP-2 40)"
  fake_brightness 73 locked
  eq "asking for the level it has says nothing about a lock" moved "$("$REPO/backlight" DP-2 73)"
  fake_brightness 73 unreadable
  eq "an unreadable level is unknown" unknown "$("$REPO/backlight" DP-2 40)"
  "$REPO/backlight" DP-2 'x;id' >/dev/null 2>&1
  eq "a level that isn't a number is refused" 2 "$?"
}
t "tells a locked backlight from one that moves" test_backlight_results

test_backlight_locked_setting() {
  run set enabled 1 backlight_locked 1 sdrbrightness 1.25
  jqeq "saved with the level" '[.backlightLocked, .sdrBrightness]' '[true,1.25]'
  run toggle
  run state
  jqeq "kept when HDR goes off" '.backlightLocked' true
  run set backlight_locked 0
  jqeq "can be cleared" '.backlightLocked' false
  run set backlight_locked 2
  rc_is "only 0 or 1" 1
  export STUB_MONITORS="$TWO_HDR"
  run set output "$GIGA" backlight_locked 1
  run set output "$EXAMPLE"
  jqeq "another monitor starts unlocked" '.backlightLocked' false
}
t "the lock is remembered per monitor" test_backlight_locked_setting
