# Static check that no dynamic text in the plugin's QML can be read as rich
# text. Run with every QML file as an argument; prints one line per problem
# and exits 1 if there is any.
#
# It walks the QML by braces, telling elements ("Type {", "component Name:
# Type {", "prop: Type {") from JavaScript blocks, and for every element notes
# whether it sets text or tooltipText and whether it sets
# textFormat: Text.PlainText. Then:
#   - every Text element, and every component built on Text, sets PlainText
#     itself or inherits it from a local component that does;
#   - an element that sets text or tooltipText is either built on such a Text
#     or one of the Omarchy components in -v allow="A B" (checked by the
#     caller to render plain text);
#   - Text.RichText, StyledText, MarkdownText and AutoText appear nowhere.

function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }

function check_stmt(s) {
  s = trim(s)
  if (d == 0 || kind[d] != "elem" || s == "") return
  if (s ~ /^(text|tooltipText)[ \t]*:/) esink[d] = 1
  if (s ~ /^textFormat[ \t]*:[ \t]*Text\.PlainText[ \t]*$/) eplain[d] = 1
  else if (s ~ /^textFormat[ \t]*:/) eother[d] = 1
}

function open_brace(s,    m, type, comp) {
  s = trim(s)
  check_stmt(s)
  d++
  kind[d] = "js"
  if (d > 1 && kind[d - 1] != "elem") return
  if (s ~ /^component[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]*:[ \t]*[A-Z][A-Za-z0-9_.]*$/) {
    comp = s; sub(/^component[ \t]+/, "", comp); sub(/[ \t]*:.*$/, "", comp)
    type = s; sub(/^.*:[ \t]*/, "", type)
  } else if (s ~ /^([a-z][A-Za-z0-9_.]*[ \t]*:[ \t]*)?[A-Z][A-Za-z0-9_.]*$/) {
    comp = ""
    type = s; sub(/^.*:[ \t]*/, "", type)
  } else return
  kind[d] = "elem"; etype[d] = type; ecomp[d] = comp; eline[d] = FNR
  esink[d] = 0; eplain[d] = 0; eother[d] = 0
}

function close_brace() {
  if (d == 0) return
  if (kind[d] == "elem") {
    n++
    rfile[n] = FILENAME; rline[n] = eline[d]; rtype[n] = etype[d]; rcomp[n] = ecomp[d]
    rsink[n] = esink[d]; rplain[n] = eplain[d]; rother[n] = eother[d]
    if (ecomp[d] != "") { cbase[FILENAME, ecomp[d]] = etype[d]; cplain[FILENAME, ecomp[d]] = eplain[d] }
  }
  d--
}

# Built on Text, through local components.
function text_based(file, type,    guard) {
  for (guard = 0; guard < 20; guard++) {
    if (type == "Text") return 1
    if (!((file, type) in cbase)) return 0
    type = cbase[file, type]
  }
  return 0
}

# Some component in the chain from type down to Text sets PlainText.
function plain_type(file, type,    guard) {
  for (guard = 0; guard < 20; guard++) {
    if (!((file, type) in cbase)) return 0
    if (cplain[file, type]) return 1
    type = cbase[file, type]
  }
  return 0
}

function problem(file, line, msg) { printf "%s:%d: %s\n", file, line, msg; bad++ }

BEGIN { split(allow, a, " "); for (i in a) allowed[a[i]] = 1 }

FNR == 1 { d = 0; stmt = "" }

{
  if ($0 ~ /Text\.(RichText|StyledText|MarkdownText|AutoText)/)
    problem(FILENAME, FNR, "rich text format: " trim($0))
  line = $0; q = ""
  for (i = 1; i <= length(line); i++) {
    c = substr(line, i, 1)
    if (q != "") {
      stmt = stmt c
      if (c == "\\") { stmt = stmt substr(line, ++i, 1); continue }
      if (c == q) q = ""
      continue
    }
    if (c == "/" && substr(line, i + 1, 1) == "/") break
    if (c == "\"" || c == "'" || c == "`") { q = c; stmt = stmt c; continue }
    if (c == "{") { open_brace(stmt); stmt = ""; continue }
    if (c == "}") { check_stmt(stmt); stmt = ""; close_brace(); continue }
    if (c == ";") { check_stmt(stmt); stmt = ""; continue }
    stmt = stmt c
  }
  # A statement can run over lines (a long binding); its first line names
  # the property, which is all that is looked at.
  check_stmt(stmt); stmt = ""
}

END {
  for (r = 1; r <= n; r++) {
    f = rfile[r]; t = rtype[r]
    what = (rcomp[r] != "" ? "component " rcomp[r] ": " t : t)
    if (rother[r]) problem(f, rline[r], what " sets a textFormat other than Text.PlainText")
    if (t == "Text" && !rplain[r])
      problem(f, rline[r], what " does not set textFormat: Text.PlainText")
    if (!rsink[r]) continue
    sinks++
    if (text_based(f, t)) {
      if (!rplain[r] && t != "Text" && !plain_type(f, t))
        problem(f, rline[r], what " shows text without textFormat: Text.PlainText")
    } else if (!(t in allowed)) {
      problem(f, rline[r], what " gets text but is neither a plain Text nor a checked Omarchy component")
    }
  }
  printf "checked %d text bindings in %d elements\n", sinks, n > "/dev/stderr"
  exit (bad > 0 ? 1 : 0)
}
