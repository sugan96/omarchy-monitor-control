# hdrctl: state, settings, remembered modes, resolution changes, migration,
# apply.
# Sourced by run.sh; setup and unsetup are in setup_test.sh.

TWO_HDR="$FIXTURES/hyprctl-monitors-two-hdr.json"
NO_HDR="$FIXTURES/hyprctl-monitors-no-hdr.json"
M144="3840x2160@144.00"
M120="3840x2160@119.91"
M98="3840x2160@97.98"
M60="3840x2160@60.00"

# Load and apply blocks in place, so apply reaches hyprctl eval.
set_up_hypr() {
  make_hypr
  run setup
  [[ $RC == 0 ]] || fail "setup for the test" "$ERR"
  : >"$STUB_LOG"
}

# --- state ---------------------------------------------------------------------

section "hdrctl state"

test_state_default_fixture() {
  run state
  rc_is "state" 0
  jqeq "picks the HDR monitor" '.output' "\"$GIGA\""
  jqeq "monitor" '.monitor | [.name, .hdrCapable, .width, .height, .refreshRate, .format, .preset]' \
    '["DP-2",true,3840,2160,119.91,"XRGB8888","srgb"]'
  jqeq "defaults" '[.enabled, .sdrBrightness, .sdrSaturation, .mode, .modeAuto, .modeSdr, .modeHdr, .hdrMaxRefresh]' \
    '[false,1,1,"",false,"","",0]'
  jqeq "monitors list" '.monitors' "[{\"name\":\"DP-2\",\"description\":\"$GIGA\",\"selected\":true}]"
  jqeq "rates at the current resolution, fastest first, one per rate" '[.rates[].mode]' \
    '["3840x2160@144.00","3840x2160@119.91","3840x2160@119.88","3840x2160@97.98","3840x2160@60.00","3840x2160@59.94","3840x2160@50.00","3840x2160@29.97","3840x2160@25.00","3840x2160@23.98"]'
  jqeq "no applied key without a change" 'has("applied")' false
  jqeq "setup reported" '.setup | [.installed, .luaConfig, .monitorsLuaExists, .canSetup, .reason]' \
    '[false,false,false,false,"no-lua-config"]'
  eq "only the monitor list was asked for" "hyprctl monitors all -j" "$(<"$STUB_LOG")"
  ok "state writes no state dir" test ! -e "$XDG_STATE_HOME"
  ok "state writes no config" test ! -e "$XDG_CONFIG_HOME"
}
t "state on the default fixture" test_state_default_fixture

test_state_two_hdr() {
  export STUB_MONITORS="$TWO_HDR"
  run state
  rc_is "state" 0
  jqeq "first HDR monitor picked" '.monitor.name' '"DP-2"'
  jqeq "both listed, first selected" '[.monitors[] | [.name, .selected]]' '[["DP-2",true],["HDMI-A-1",false]]'
  run set output "$EXAMPLE"
  rc_is "set output" 0
  jqeq "second monitor chosen" '[.output, .monitor.name, .monitor.width]' "[\"$EXAMPLE\",\"HDMI-A-1\",2560]"
  jqeq "its rates" '[.rates[].rate]' '[165,144,60]'
  jqeq "selection follows" '[.monitors[] | .selected]' '[false,true]'
}
t "state and output choice on the two-HDR fixture" test_state_two_hdr

test_state_no_hdr() {
  export STUB_MONITORS="$NO_HDR"
  run state
  rc_is "state" 0
  jqeq "nothing to control" '[.output, .monitor, .monitors, .rates]' '["",null,[],[]]'
  run set enabled 1
  rc_is "set with no HDR monitor" 1
  contains "says why" "No HDR-capable monitor" "$ERR"
  run toggle
  rc_is "toggle with no HDR monitor" 1
  ok "nothing written" test ! -e "$XDG_STATE_HOME"
}
t "state on the no-HDR fixture" test_state_no_hdr

test_state_no_hyprland() {
  export STUB_MONITORS="$SANDBOX/missing.json"
  run state
  rc_is "state without Hyprland" 0
  jqeq "empty" '[.monitor, .monitors, .rates]' '[null,[],[]]'
  printf 'not json' >"$SANDBOX/bad.json"
  export STUB_MONITORS="$SANDBOX/bad.json"
  run state
  rc_is "state with garbage from hyprctl" 0
  jqeq "empty" '.monitors' '[]'
}
t "state when hyprctl fails or prints garbage" test_state_no_hyprland

test_state_saved_missing() {
  write_settings "output=Gone Monitor 123" enabled=1
  run state
  rc_is "state" 0
  jqeq "saved output kept, monitor null, HDR monitors still listed" '[.output, .monitor, (.monitors | length), .monitors[0].selected]' \
    '["Gone Monitor 123",null,1,false]'
  run set mode "$M144"
  rc_is "set mode for a missing monitor" 1
  contains "says why" "not connected" "$ERR"
  run toggle
  rc_is "toggle for a missing monitor" 1
  run set output "$GIGA"
  rc_is "picking a connected one works" 0
  jqeq "now controlled" '.monitor.name' '"DP-2"'
}
t "a saved monitor that is not connected" test_state_saved_missing

test_state_corrupt_settings() {
  write_settings 'enabled=yes' 'auto_hdr=2' 'hdr_limit_modes=1x1,$(id)' 'sdrbrightness=abc' 'sdrsaturation=9' 'mode=garbage' \
    'hdr_max_refresh=-5' 'mode_auto=x' 'mode_sdr=1x1' 'mode_hdr=$(id)' 'junk line' '=x' 'Output=y'
  run state
  rc_is "state" 0
  jqeq "every bad value back to its default" '[.enabled, .sdrBrightness, .sdrSaturation, .mode, .hdrMaxRefresh, .modeAuto, .modeSdr, .modeHdr]' \
    '[false,1,1,"",0,false,"",""]'
  printf 'output=%s\001x\n' "$GIGA" >"$(settings_file)"
  run state
  jqeq "a control character in output drops it" '.output' "\"$GIGA\""
}
t "state with a hand-mangled settings file" test_state_corrupt_settings

# --- validation ------------------------------------------------------------------

section "hdrctl set: validation"

# Values that must never be accepted for any key.
HOSTILE=(
  '1; rm -rf /' '$(id)' '`id`' $'1\n' $'1.0\nenabled=1' $'1\r' '1 ' ' 1' ''"'"'' '"' '\'
  '"]] os.execute("id") --[[' "') os.execute('id') --" '1\0560' '0x1' '1e0' '-1' '+1' 'nan' 'inf'
  "$(printf 'x%.0s' {1..5000})" "$(printf '9%.0s' {1..300})" '１' '1.0.0' '../../etc/passwd'
)

# expect_rejected KEY VALUE...: each value fails with exit 1, writes nothing,
# and never reaches hyprctl eval.
expect_rejected() {
  local key="$1" v before after; shift
  for v in "$@"; do
    before=$(snapshot)
    : >"$STUB_LOG"
    run set "$key" "$v"
    after=$(snapshot)
    [[ $RC == 1 ]] || fail "set $key $(printf '%q' "${v:0:60}") is rejected (exit $RC)" "${OUT:0:200}"
    [[ $before == "$after" ]] || fail "set $key $(printf '%q' "${v:0:60}") writes nothing"
    ! grep -q eval "$STUB_LOG" || fail "set $key $(printf '%q' "${v:0:60}") reaches hyprctl eval"
  done
  run state
  [[ $RC == 0 ]] || fail "state still works after the rejected $key values" "$ERR"
}

# expect_accepted KEY VALUE [STATE-FILTER EXPECTED]
expect_accepted() {
  run set "$1" "$2"
  [[ $RC == 0 ]] || { fail "set $1 $(printf '%q' "$2") is accepted (exit $RC)" "$ERR"; return; }
  eq "set $1 $(printf '%q' "$2") is saved" "$2" "$(setting "$1")"
  [[ -z ${3:-} ]] || jqeq "set $1 $2: state" "$3" "$4"
}

test_validate_flags() {
  expect_accepted enabled 1
  expect_accepted enabled 0
  expect_rejected enabled 2 01 true yes on "0 " -0 "${HOSTILE[@]}"
}
t "enabled: 0 or 1 only" test_validate_flags

test_validate_sdr() {
  expect_accepted sdrbrightness 0.5 .sdrBrightness 0.5
  expect_accepted sdrbrightness 2.0 .sdrBrightness 2
  expect_accepted sdrbrightness 1.35 .sdrBrightness 1.35
  expect_accepted sdrbrightness 2
  expect_rejected sdrbrightness 0.49 2.01 2.5 0 . 1. .5 1,5 1.5x "${HOSTILE[@]}"
  expect_accepted sdrsaturation 0.5 .sdrSaturation 0.5
  expect_accepted sdrsaturation 1.5 .sdrSaturation 1.5
  expect_rejected sdrsaturation 0.4 1.51 2.0 "${HOSTILE[@]}"
}
t "sdrbrightness 0.5-2.0 and sdrsaturation 0.5-1.5" test_validate_sdr

test_validate_mode() {
  expect_accepted mode "$M144" .mode "\"$M144\""
  expect_accepted mode "$M98" .mode "\"$M98\""
  expect_accepted mode "" .mode '""'
  expect_rejected mode "3840x2160@144" "3840x2160@144.00Hz" "3840x2160@75.00" "1x1@60" \
    "3840x2160" "@144.00" "3840x2160@144.00 " "preferred" "highrr" "${HOSTILE[@]}"
  # The resolution is the Display panel's: a mode at another one is refused.
  expect_rejected mode "2560x1440@120.00" "1920x1080@60.00"
}
t "mode: one of the monitor's modes at its resolution, or empty" test_validate_mode

test_validate_limit() {
  expect_accepted hdr_max_refresh 98 .hdrMaxRefresh 98
  expect_accepted hdr_max_refresh 24
  expect_accepted hdr_max_refresh 1000
  expect_accepted hdr_max_refresh 97.98 .hdrMaxRefresh 97.98
  expect_accepted hdr_max_refresh 0 .hdrMaxRefresh 0
  expect_rejected hdr_max_refresh 23 23.99 1001 10000 0.5 98.1234 98. .98 "${HOSTILE[@]}"
}
t "hdr_max_refresh: 0 or 24-1000" test_validate_limit

test_validate_output() {
  export STUB_MONITORS="$TWO_HDR"
  expect_accepted output "$EXAMPLE" .monitor.name '"HDMI-A-1"'
  expect_accepted output "$GIGA" .monitor.name '"DP-2"'
  expect_rejected output "GIGA-BYTE" "${GIGA} " "${GIGA}"$'\n' "Plain Co SDR24 0002" "DP-2" "desc:$GIGA" "${HOSTILE[@]}"
  # An SDR monitor is never a valid choice.
  export STUB_MONITORS="$NO_HDR"
  expect_rejected output "Plain Co SDR24 0002"
}
t "output: the full description of a connected HDR monitor" test_validate_output

test_validate_keys() {
  expect_rejected mode_sdr "$M144"
  expect_rejected mode_hdr "$M144"
  expect_rejected mode_auto 1
  expect_rejected foo 1
  expect_rejected 'S[enabled]' 1
  expect_rejected 'enabled=1' 1
  expect_rejected '' 1
  expect_rejected $'enabled\n' 1
  local before; before=$(snapshot)
  run set enabled
  rc_is "odd number of arguments" 1
  run set
  rc_is "no arguments" 1
  run set enabled 1 sdrbrightness 9
  rc_is "one bad pair in many" 1
  eq "nothing from the good pair is saved" "$before" "$(snapshot)"
  run bogus
  rc_is "unknown command" 1
  run toggle extra
  rc_is "toggle with an argument" 1
  run brightness
  rc_is "brightness is gone (Omarchy's own now)" 1
  expect_rejected auto_hdr 1
  expect_rejected hdr_limit_modes "$M98"
  eq "still nothing written" "$before" "$(snapshot)"
}
t "internal and unknown keys, argument counts" test_validate_keys

test_set_many() {
  run set enabled 1 sdrbrightness 1.4 sdrsaturation 1.1 hdr_max_refresh 120
  rc_is "several pairs at once" 0
  jqeq "all applied" '[.enabled, .sdrBrightness, .sdrSaturation, .hdrMaxRefresh, .applied]' '[true,1.4,1.1,120,"setup-needed"]'
  eq "file keeps its key order" "output enabled sdrbrightness sdrsaturation mode hdr_max_refresh mode_auto mode_sdr mode_hdr hdr_limit_modes" \
    "$(cut -d= -f1 "$(settings_file)" | tr '\n' ' ' | sed 's/ $//')"
  eq "no temp files left" "settings" "$(ls -A "$XDG_STATE_HOME/omarchy-monitor-control")"
}
t "set several keys at once" test_set_many

# --- remembered modes --------------------------------------------------------------

section "hdrctl: refresh rate remembered for SDR and HDR"

test_modes_remembered() {
  run set mode "$M144"
  jqeq "SDR pick" '[.enabled, .mode, .modeSdr, .modeHdr]' "[false,\"$M144\",\"$M144\",\"\"]"
  run toggle
  rc_is "toggle on" 0
  jqeq "HDR has no pick yet: config's mode" '[.enabled, .mode, .modeSdr, .modeHdr]' "[true,\"\",\"$M144\",\"\"]"
  run set mode "$M98"
  jqeq "HDR pick" '[.mode, .modeSdr, .modeHdr]' "[\"$M98\",\"$M144\",\"$M98\"]"
  run toggle
  jqeq "back to SDR brings its pick back" '[.enabled, .mode]' "[false,\"$M144\"]"
  run toggle
  jqeq "and to HDR brings that one" '[.enabled, .mode]' "[true,\"$M98\"]"
  run set enabled 0
  jqeq "set enabled 0 restores too" '.mode' "\"$M144\""
  run set enabled 1
  jqeq "set enabled 1 restores too" '.mode' "\"$M98\""
  run set mode ""
  jqeq "Auto in HDR forgets the HDR pick only" '[.mode, .modeSdr, .modeHdr]' "[\"\",\"$M144\",\"\"]"
  run set enabled 0
  jqeq "SDR pick survives" '.mode' "\"$M144\""
  run set enabled 0
  jqeq "setting the same state changes nothing" '[.enabled, .mode]' "[false,\"$M144\"]"
}
t "SDR and HDR picks restored across toggle and set enabled" test_modes_remembered

test_modes_seeded_from_old_settings() {
  # Settings from before modes were remembered: no mode_sdr / mode_hdr.
  write_settings "output=$GIGA" enabled=0 "mode=$M144"
  run set sdrbrightness 1.2
  jqeq "the mode in use becomes the SDR pick" '[.mode, .modeSdr, .modeHdr]' "[\"$M144\",\"$M144\",\"\"]"
  write_settings "output=$GIGA" enabled=1 "mode=$M98"
  run toggle
  jqeq "in HDR it becomes the HDR pick" '[.enabled, .mode, .modeSdr, .modeHdr]' "[false,\"\",\"\",\"$M98\"]"
  write_settings "output=$GIGA" enabled=1 "mode=$M98" mode_auto=1 hdr_max_refresh=98
  run toggle
  jqeq "a pinned mode is not taken as a pick" '[.enabled, .mode, .modeHdr]' '[false,"",""]'
}
t "settings from before modes were remembered get seeded" test_modes_seeded_from_old_settings

test_limit_pins() {
  run set mode "$M144" hdr_max_refresh 98
  jqeq "no pin in SDR" '[.mode, .modeAuto, .hdrMaxRefresh]' "[\"$M144\",false,98]"
  run toggle
  jqeq "HDR pins the fastest mode at or below the limit" '[.enabled, .mode, .modeAuto, .modeSdr, .modeHdr]' \
    "[true,\"$M98\",true,\"$M144\",\"\"]"
  run toggle
  jqeq "SDR lets the pin go" '[.mode, .modeAuto]' "[\"$M144\",false]"
  run set enabled 1 mode "$M144"
  jqeq "an HDR pick over the limit is pinned but remembered" '[.mode, .modeAuto, .modeHdr]' "[\"$M98\",true,\"$M144\"]"
  run set mode "$M60"
  jqeq "an HDR pick under the limit runs as is" '[.mode, .modeAuto, .modeHdr]' "[\"$M60\",false,\"$M60\"]"
  run set mode "$M144"
  run set hdr_max_refresh 0
  jqeq "removing the limit restores the HDR pick" '[.mode, .modeAuto]' "[\"$M144\",false]"
  run set hdr_max_refresh 120
  jqeq "limit 120 pins 119.91" '[.mode, .modeAuto]' "[\"$M120\",true]"
}
t "10-bit refresh limit pins and restores" test_limit_pins

# Hyprland runs 4K 10-bit at 119.91 whatever is asked: a faster pick in HDR
# was refused by the link, and that rate becomes the 10-bit limit.
test_limit_learned() {
  set_up_hypr
  local ten="$SANDBOX/ten-bit.json"
  jq '(.[] | select(.name == "DP-2")) |= (.currentFormat = "XBGR2101010" | .colorManagementPreset = "hdr")' \
    "$FIXTURES/hyprctl-monitors-all.json" >"$ten"
  export STUB_MONITORS="$ten"
  run set enabled 1 mode "$M120"
  jqeq "a rate that runs teaches nothing" '[.mode, .hdrMaxRefresh, .applied]' "[\"$M120\",0,\"ok\"]"
  eq "asked once" 1 "$(grep -c '^hyprctl eval' "$STUB_LOG")"
  : >"$STUB_LOG"
  run set mode "$M144"
  jqeq "a refused rate: the one it fell back to is the limit" '[.mode, .modeHdr, .modeAuto, .hdrMaxRefresh]' \
    "[\"$M120\",\"$M120\",false,119.91]"
  eq "tried twice before learning" 2 "$(grep -c '^hyprctl eval' "$STUB_LOG")"
  eq "the Lua module gets the fits" "$M120" "$(setting hdr_limit_modes | tr ',' '\n' | grep '^3840x2160@')"
  run set enabled 0
  export STUB_MONITORS="$FIXTURES/hyprctl-monitors-all.json"
  run set mode "$M144"
  jqeq "SDR learns nothing" '[.mode, .hdrMaxRefresh]' "[\"$M144\",119.91]"
  unset STUB_MONITORS
}
t "10-bit limit learned from a refused rate" test_limit_learned

test_limit_config_mode() {
  # No pick: the config's mode runs (119.91 in the fixture).
  run set hdr_max_refresh 144
  run toggle
  jqeq "the running rate is under the limit: no pin" '[.mode, .modeAuto]' '["",false]'
  run set hdr_max_refresh 98
  jqeq "over it: pinned" '[.mode, .modeAuto]' "[\"$M98\",true]"
  run set hdr_max_refresh 60
  jqeq "a pinned mode is re-pinned under a lower limit" '[.mode, .modeAuto]' "[\"$M60\",true]"
  run set enabled 0
  jqeq "SDR: config's mode again" '[.mode, .modeAuto]' '["",false]'
}
t "10-bit limit with the config's mode" test_limit_config_mode

test_auto_hdr_dropped() {
  # Auto HDR (0.3) is gone: an old file's auto_hdr=1 no longer makes SDR
  # 10-bit, so the limit pins nothing outside HDR, and the key goes on save.
  write_settings "output=$GIGA" enabled=0 auto_hdr=1 "mode=$M144" "mode_sdr=$M144" mode_hdr= hdr_max_refresh=98
  run state
  rc_is "state" 0
  jqeq "no autoHdr in state, SDR mode not pinned" '[has("autoHdr"), .mode, .modeAuto]' "[false,\"$M144\",false]"
  run set sdrbrightness 1.2
  rc_is "set" 0
  eq "auto_hdr dropped on save" "" "$(grep '^auto_hdr' "$(settings_file)")"
  jqeq "still not pinned" '[.mode, .modeAuto]' "[\"$M144\",false]"
}
t "an old auto_hdr key is ignored and dropped" test_auto_hdr_dropped

test_limit_no_mode_fits() {
  jq '.[0].availableModes = ["3840x2160@144.00Hz","3840x2160@120.00Hz","1920x1080@60.00Hz"] | .[0].refreshRate = 144' \
    "$FIXTURES/hyprctl-monitors-all.json" >"$SANDBOX/fast.json"
  export STUB_MONITORS="$SANDBOX/fast.json"
  run set enabled 1
  local before; before=$(snapshot)
  run set hdr_max_refresh 60
  rc_is "no mode fits under the limit" 1
  contains "says why" "No mode at or below" "$ERR"
  eq "nothing saved" "$before" "$(snapshot)"
}
t "10-bit limit with no mode under it" test_limit_no_mode_fits

test_output_change_clears_modes() {
  export STUB_MONITORS="$TWO_HDR"
  run set mode "$M144" hdr_max_refresh 98
  run toggle
  run set mode "$M60"
  jqeq "modes remembered" '[.modeSdr, .modeHdr]' "[\"$M144\",\"$M60\"]"
  run set output "$GIGA"
  jqeq "picking the same monitor keeps them" '[.mode, .modeSdr, .modeHdr]' "[\"$M60\",\"$M144\",\"$M60\"]"
  run set output "$EXAMPLE"
  rc_is "switch monitor" 0
  jqeq "another monitor clears them (HDR on with a limit: pinned on the new one)" '[.monitor.name, .mode, .modeAuto, .modeSdr, .modeHdr]' '["HDMI-A-1","2560x1440@60.00",true,"",""]'
  run set mode "2560x1440@165.00"
  jqeq "HDR still on, limit pins on the new monitor" '[.enabled, .mode, .modeAuto, .modeHdr]' \
    '[true,"2560x1440@60.00",true,"2560x1440@165.00"]'
  run set mode "$M144"
  rc_is "a mode of the old monitor is rejected" 1
}
t "changing output clears remembered modes" test_output_change_clears_modes

# --- resolution changed in Omarchy's Display panel ------------------------------

section "hdrctl: resolution changed in the Display panel"

# The fixture monitor after the panel moved it to 2560x1440 at RATE.
at_1440() {
  jq --argjson r "${1:-144}" '.[0].width = 2560 | .[0].height = 1440 | .[0].refreshRate = $r' \
    "$FIXTURES/hyprctl-monitors-all.json" >"$SANDBOX/1440.json"
  export STUB_MONITORS="$SANDBOX/1440.json"
}

test_resolution_remembered_rates() {
  run set mode "$M144"
  run toggle
  run set mode "$M120"
  jqeq "picks at 4K" '[.enabled, .mode, .modeSdr, .modeHdr]' "[true,\"$M120\",\"$M144\",\"$M120\"]"
  at_1440
  local before; before=$(snapshot)
  run state
  rc_is "state" 0
  jqeq "state shows the picks moved to the same rates at 1440p" '[.mode, .modeSdr, .modeHdr, .modeAuto]' \
    '["2560x1440@120.00","2560x1440@144.00","2560x1440@120.00",false]'
  jqeq "rates are 1440p's" '[.rates[].mode]' '["2560x1440@144.00","2560x1440@120.00","2560x1440@59.95"]'
  eq "state saved nothing" "$before" "$(snapshot)"
  run toggle
  rc_is "toggle" 0
  jqeq "SDR brings its rate back at 1440p" '[.enabled, .mode]' '[false,"2560x1440@144.00"]'
  eq "saved picks moved" "2560x1440@144.00 2560x1440@120.00" "$(setting mode_sdr) $(setting mode_hdr)"
  not_ok "nothing at 3840x2160 is left in the file" grep -q 3840x2160 "$(settings_file)"
  run set mode "$M144"
  rc_is "a mode at the old resolution is refused now" 1
}
t "remembered SDR and HDR rates follow a resolution change" test_resolution_remembered_rates

test_resolution_rate_missing() {
  run set mode "$M98"
  at_1440
  run set sdrbrightness 1.2
  rc_is "set" 0
  jqeq "no 98 Hz at 1440p: the pick is let go (the panel's mode runs)" '[.mode, .modeSdr, .modeAuto]' '["","",false]'
  # 59.94 at 4K finds 59.95 at 1440p, within 0.5 Hz.
  write_settings "output=$GIGA" enabled=0 "mode=$M60" "mode_sdr=3840x2160@59.94" mode_hdr=
  run set sdrsaturation 1.1
  jqeq "the nearest rate within 0.5 Hz" '.mode' '"2560x1440@59.95"'
}
t "a remembered rate the new resolution lacks is let go" test_resolution_rate_missing

test_resolution_limit() {
  run set hdr_max_refresh 98 enabled 1
  jqeq "4K: pinned" '[.mode, .modeAuto]' "[\"$M98\",true]"
  eq "fits for every resolution are saved for the Lua module" \
    "1024x768@75.03,1152x864@75.00,1280x1024@75.03,1280x720@60.00,1280x960@60.00,1440x480@59.94,1440x576@50.00,1440x900@59.89,1680x1050@59.95,1920x1080@60.00,2560x1440@59.95,3840x2160@97.98,640x480@75.00,720x480@59.94,720x576@50.00,800x600@75.00" \
    "$(setting hdr_limit_modes)"
  at_1440 144
  run set sdrbrightness 1.3
  jqeq "1440p at 144: the pin moves to 1440p under the limit" '[.mode, .modeAuto, .modeHdr]' '["2560x1440@59.95",true,""]'
  run set mode "2560x1440@144.00"
  jqeq "an HDR pick over the limit at 1440p is pinned but remembered" '[.mode, .modeAuto, .modeHdr]' \
    '["2560x1440@59.95",true,"2560x1440@144.00"]'
  run set hdr_max_refresh 0
  jqeq "no limit: the pick runs" '[.mode, .modeAuto]' '["2560x1440@144.00",false]'
  eq "and no fits are kept" "" "$(setting hdr_limit_modes)"
}
t "10-bit limit after a resolution change" test_resolution_limit

test_apply_reconciles() {
  set_up_hypr
  run set mode "$M144"
  local before; before=$(snapshot)
  run apply
  rc_is "apply at the same resolution" 0
  eq "nothing to bring up to date: nothing written" "$before" "$(snapshot)"
  at_1440
  : >"$STUB_LOG"
  run apply
  rc_is "apply after the panel changed the resolution" 0
  eq "the saved mode moved to 1440p" "2560x1440@144.00 2560x1440@144.00" "$(setting mode) $(setting mode_sdr)"
  eq "then the fixed eval" "hyprctl monitors all -j"$'\n'"$EVAL_LINE" "$(<"$STUB_LOG")"
  before=$(snapshot)
  run apply
  eq "a second apply writes nothing" "$before" "$(snapshot)"
}
t "apply brings a stale mode up to date before applying" test_apply_reconciles

# --- migration ------------------------------------------------------------------

section "hdrctl: migration from sugan-hdr"

old_settings() {
  mkdir -p "$XDG_STATE_HOME/sugan-hdr"
  printf '%s\n' "output=$GIGA" enabled=1 sdrbrightness=1.4 sdrsaturation=1.2 "mode=$M98" >"$XDG_STATE_HOME/sugan-hdr/settings"
  cp -p "$XDG_STATE_HOME/sugan-hdr/settings" "$SANDBOX/old.orig"
}

test_migration_read_only() {
  old_settings
  run state
  rc_is "state" 0
  jqeq "state reads the old file" '[.enabled, .sdrBrightness, .sdrSaturation, .mode, .modeHdr]' "[true,1.4,1.2,\"$M98\",\"$M98\"]"
  run status
  rc_is "status" 0
  run apply
  rc_is "apply (not set up)" 3
  run unsetup
  rc_is "unsetup (nothing to do)" 0
  ok "no new state dir from read-only commands" test ! -e "$XDG_STATE_HOME/omarchy-monitor-control"
  same_file "old file untouched" "$SANDBOX/old.orig" "$XDG_STATE_HOME/sugan-hdr/settings"
}
t "read-only commands read the old settings and create nothing" test_migration_read_only

test_migration_on_set() {
  old_settings
  run set sdrsaturation 1.3
  rc_is "set" 0
  jqeq "old values carried over" '[.enabled, .sdrBrightness, .sdrSaturation, .mode]' "[true,1.4,1.3,\"$M98\"]"
  ok "new file written" test -f "$(settings_file)"
  same_file "old file kept, unchanged" "$SANDBOX/old.orig" "$XDG_STATE_HOME/sugan-hdr/settings"
  # Copied once: a later change to the old file is not picked up again.
  printf '%s\n' "output=$GIGA" enabled=0 sdrbrightness=0.7 >"$XDG_STATE_HOME/sugan-hdr/settings"
  run set hdr_max_refresh 120
  jqeq "new file wins" '[.enabled, .sdrBrightness, .sdrSaturation, .hdrMaxRefresh]' '[true,1.4,1.3,120]'
  ok "old file still there" test -f "$XDG_STATE_HOME/sugan-hdr/settings"
}
t "set copies the old settings once and keeps the old file" test_migration_on_set

test_migration_on_toggle_and_setup() {
  old_settings
  run toggle
  rc_is "toggle" 0
  jqeq "toggled from the old state" '.enabled' false
  same_file "old file unchanged" "$SANDBOX/old.orig" "$XDG_STATE_HOME/sugan-hdr/settings"
  rm -rf "$XDG_STATE_HOME/omarchy-monitor-control"
  make_hypr
  run setup
  rc_is "setup" 0
  ok "setup migrates too" test -f "$(settings_file)"
  same_file "setup's copy is the old file" "$SANDBOX/old.orig" "$(settings_file)"
}
t "toggle and setup migrate too" test_migration_on_toggle_and_setup

test_migration_existing_new() {
  old_settings
  write_settings "output=$GIGA" enabled=0 sdrbrightness=0.8
  run set hdr_max_refresh 0
  jqeq "an existing new file is never overwritten" '[.enabled, .sdrBrightness]' '[false,0.8]'
}
t "migration leaves an existing new file alone" test_migration_existing_new

# --- apply -----------------------------------------------------------------

section "hdrctl apply"

test_apply_not_set_up() {
  run apply
  rc_is "apply without setup" 3
  contains "says setup is needed" "Setup needed" "$ERR"
  eq "no hyprctl call at all" "" "$(<"$STUB_LOG")"
  run set enabled 1
  rc_is "set without setup still saves" 0
  jqeq "reports setup-needed" '.applied' '"setup-needed"'
  ok "no eval" not_grep eval "$STUB_LOG"
}
not_grep() { ! grep -q "$@"; }
t "apply before setup: exit 3, no eval" test_apply_not_set_up

test_apply_fixed_eval() {
  set_up_hypr
  run apply
  rc_is "apply" 0
  eq "the monitor list, then exactly the fixed eval" "hyprctl monitors all -j"$'\n'"$EVAL_LINE" "$(<"$STUB_LOG")"
  : >"$STUB_LOG"
  run set sdrbrightness 1.5 output "$GIGA"
  jqeq "set applies" '.applied' '"ok"'
  eq "one fixed eval per set" 1 "$(count_lines "hyprctl eval" "$STUB_LOG")"
  run toggle
  jqeq "toggle applies" '.applied' '"ok"'
}
t "apply only runs the fixed hyprctl eval" test_apply_fixed_eval

test_apply_eval_errors() {
  set_up_hypr
  export STUB_EVAL_OUTPUT='error: [string "eval"]:1: monitor-control is not loaded'
  run apply
  rc_is "module not loaded in Hyprland" 1
  contains "says Hyprland did not apply" "did not apply" "$ERR"
  run set enabled 1
  rc_is "set still saves" 0
  jqeq "reports failed" '.applied' '"failed"'
  eq "saved anyway" 1 "$(setting enabled)"
  export STUB_EVAL_OUTPUT="" STUB_EVAL_EXIT=1
  run apply
  rc_is "hyprctl eval exits non-zero" 1
}
t "apply when Hyprland reports an error" test_apply_eval_errors

# --- the sandbox itself --------------------------------------------------------

section "test sandbox"

test_guard_refuses() {
  ( HOME=/tmp/not-the-sandbox; safe_env ) 2>/dev/null && fail "safe_env refuses a HOME outside the sandbox"
  ( XDG_STATE_HOME=/var/tmp; safe_env ) 2>/dev/null && fail "safe_env refuses XDG_STATE_HOME outside"
  ( XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR/../../.."; safe_env ) 2>/dev/null && fail "safe_env refuses a path climbing out with .."
  ( PATH=/usr/bin:/bin; safe_env ) 2>/dev/null && fail "safe_env refuses the real hyprctl"
  local bin="$SANDBOX/fake"
  mkdir -p "$bin"
  ln -s "$STUBS/hyprctl" "$bin/hyprctl"
  printf '#!/bin/sh\nexit 0\n' >"$bin/ddcutil"; chmod +x "$bin/ddcutil"
  ( PATH="$bin:$PATH"; safe_env ) 2>/dev/null && fail "safe_env refuses a ddcutil that is not the stub"
  ( safe_env ) || fail "safe_env accepts the sandbox"
}
t "hdrctl only runs inside the sandbox with the stubs" test_guard_refuses
