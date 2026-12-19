# Static checks of the QML: plain text everywhere dynamic text is shown, and
# translation keys in step with i18n/en.json. Sourced by run.sh.

section "QML static checks"

QML_FILES=("$REPO"/*.qml)
# Omarchy components the plugin hands text or tooltipText to. Each must
# render it as plain text; checked against the installed shell when it is
# there.
OMARCHY_TEXT_SINKS=(WidgetButton Button PanelSectionHeader PanelToolTip PopupMenuRow)
OMARCHY_UI="${OMARCHY_PATH:-/usr/share/omarchy}/shell/Ui"

test_qml_plaintext() {
  local out
  out=$(awk -v allow="${OMARCHY_TEXT_SINKS[*]}" -f "$REPO/tests/qml_plaintext.awk" "${QML_FILES[@]}" 2>&1) ||
    fail "every dynamic text is plain text" "${out//$REPO\//}"
  [[ -z ${VERBOSE:-} ]] || printf '    %s\n' "$out"
}
t "Text elements and text bindings use Text.PlainText" test_qml_plaintext

# The checker itself: markup-shaped sinks it must catch.
test_qml_checker_catches() {
  local f="$SANDBOX/Bad.qml" out
  cat >"$f" <<'QML'
Item {
  component Plain: Text { textFormat: Text.PlainText }
  component Loose: Text { color: "red" }
  Plain { text: model.name }
  Loose { text: model.name }
  Text { text: "<img src=x>" }
  Text {
    textFormat: Text.StyledText
    text: model.name
  }
  Rectangle { Text { textFormat: Text.PlainText; text: "ok" } }
  Mystery { text: model.name }
  Button { tooltipText: model.name }
  onClicked: { var t = { text: "x" } }
}
QML
  out=$(awk -v allow="Button" -f "$REPO/tests/qml_plaintext.awk" "$f" 2>/dev/null)
  local expect
  for expect in ":3: component Loose: Text does not set" ":5: Loose shows text without" ":6: Text does not set" \
    ":8: rich text format" ":7: Text sets a textFormat other" ":12: Mystery gets text"; do
    contains "checker reports $expect" "$expect" "$out"
  done
  eq "and nothing else" 7 "$(grep -c . <<<"$out")"
}
t "the plain-text checker catches what it should" test_qml_checker_catches

test_omarchy_sinks_plain() {
  [[ -d $OMARCHY_UI ]] || { echo "    (no Omarchy shell at $OMARCHY_UI: not verified)"; return; }
  local c f
  for c in "${OMARCHY_TEXT_SINKS[@]}"; do
    f="$OMARCHY_UI/$c.qml"
    [[ -f $f ]] || { fail "$c.qml exists in the Omarchy shell"; continue; }
    grep -q 'textFormat: Text.PlainText' "$f" || fail "Omarchy's $c renders plain text"
    ! grep -E 'textFormat:' "$f" | grep -vq 'Text.PlainText' || fail "Omarchy's $c uses only Text.PlainText"
  done
}
t "the Omarchy components given text render it plain" test_omarchy_sinks_plain

test_i18n_keys() {
  local used defined dynamic
  dynamic=$(grep -nE 'strings\.t\([^"]' "${QML_FILES[@]}" | grep -v '// i18n: ignore')
  [[ -z $dynamic ]] || fail "strings.t() only takes literal keys" "${dynamic//$REPO\//}"
  used=$(grep -ohE 'strings\.t\("[^"]*"\)' "${QML_FILES[@]}" | sed -E 's/^strings\.t\("(.*)"\)$/\1/' | LC_ALL=C sort -u)
  defined=$(jq -r 'keys[]' "$REPO/i18n/en.json" | LC_ALL=C sort -u)
  local missing unused
  missing=$(LC_ALL=C comm -23 <(printf '%s\n' "$used") <(printf '%s\n' "$defined"))
  unused=$(LC_ALL=C comm -13 <(printf '%s\n' "$used") <(printf '%s\n' "$defined"))
  eq "every key used in QML is in en.json" "" "$missing"
  eq "en.json has no unused keys" "" "$unused"
  ok "en.json values are all strings" jq -e 'to_entries | all(.value | type == "string")' "$REPO/i18n/en.json"
  local other
  for other in "$REPO"/i18n/*.json; do
    [[ $other == */en.json ]] && continue
    eq "$(basename "$other") has the same keys as en.json" "$defined" "$(jq -r 'keys[]' "$other" | LC_ALL=C sort -u)"
  done
}
t "translation keys match i18n/en.json" test_i18n_keys

# Every public call of the service has to end up in _run, or the panel shows a
# value nothing was told about.
test_service_calls_run() {
  local fn body
  for fn in refresh toggle setPairs runSetup reapply; do
    body=$(awk -v fn="  function $fn(" 'index($0, fn) == 1 { f = 1 } f { print } f && (/^  }$/ || /}$/ && NR && index($0, fn) == 1) { exit }' "$REPO/MonitorService.qml")
    contains "$fn() runs hdrctl" "_run(" "$body"
  done
}
t "the service's calls reach hdrctl" test_service_calls_run
