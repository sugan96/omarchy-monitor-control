import QtQuick
import Quickshell
import Quickshell.Io

// Talks to ./hdrctl, which owns the HDR settings file and asks Hyprland to
// apply it (see hypr/monitor-control.lua). Every call returns the full state
// as JSON, so the panel only ever shows what hdrctl reports. Arguments are
// passed as an argv array, never through a shell.
//
// Brightness, scale, resolution and the rest go through Omarchy's own
// commands in BarWidget.qml; this is only the HDR side.
Item {
  id: root

  readonly property string ctlPath: String(Qt.resolvedUrl("hdrctl")).replace(/^file:\/\//, "")

  property var info: null
  // hdrctl's own message (English, for diagnosis) when a call failed.
  property string lastError: ""
  // The last change was saved but Hyprland did not take it.
  property bool applyFailed: false
  readonly property bool loaded: info !== null
  readonly property bool busy: ctl.running
  // The controlled monitor is connected.
  readonly property bool ready: monitor !== null

  readonly property bool hdrOn: ready && info.enabled === true
  // Saved values: what HDR uses. monitor-control.lua keeps SDR at 1.0 outside it.
  readonly property real sdrBrightness: loaded ? Number(info.sdrBrightness) || 1 : 1
  readonly property real sdrSaturation: loaded ? Number(info.sdrSaturation) || 1 : 1
  // What Hyprland runs the controlled monitor with right now.
  // A value just picked stands in until hdrctl has applied it, so a slider
  // stays where it was let go.
  readonly property real liveSdrBrightness: _held.sdrbrightness !== undefined ? _held.sdrbrightness
    : ready && monitor.sdrBrightness !== undefined ? Number(monitor.sdrBrightness) : 1
  readonly property real liveSdrSaturation: _held.sdrsaturation !== undefined ? _held.sdrsaturation
    : ready && monitor.sdrSaturation !== undefined ? Number(monitor.sdrSaturation) : 1
  property var _held: ({})
  // The controlled monitor ignores backlight changes in HDR (./backlight
  // found out; hdrctl remembers it).
  readonly property bool backlightLocked: loaded && info.backlightLocked === true
  // The fastest rate 10-bit may run at; 0 = no limit.
  readonly property real hdrMaxRefresh: loaded ? Number(info.hdrMaxRefresh) || 0 : 0
  readonly property bool limited: hdrMaxRefresh > 0
  // The controlled monitor ({ name, description, ... }), or null.
  readonly property var monitor: info && info.monitor ? info.monitor : null
  // Connected HDR-capable monitors, each { name, description, selected }.
  readonly property var monitors: info && Array.isArray(info.monitors) ? info.monitors : []

  // The Hyprland side (hdrctl status): whether monitors.lua loads the module.
  readonly property var setup: info && info.setup ? info.setup : null
  readonly property bool setupInstalled: setup !== null && setup.installed === true
  readonly property bool setupCurrent: setupInstalled && setup.current === true
  readonly property bool canSetup: setup !== null && setup.canSetup === true
  // "", "no-lua-config", "no-monitors-lua" or "unsafe-path".
  readonly property string setupReason: setup ? String(setup.reason || "") : ""

  // The HDR-capable monitor on a connector, or null.
  function hdrMonitor(name) {
    for (var i = 0; i < monitors.length; i++)
      if (monitors[i] && monitors[i].name === name) return monitors[i]
    return null
  }

  // Calls made while one runs wait here, in order; the last word wins anyway
  // since each one is applied in full. The queue is capped (see _run), so a
  // stalled hdrctl can't make calls pile up behind it.
  readonly property int _maxQueue: 8
  property var _queue: []
  property var _current: []
  // The state read the settle timer asked for, after a change.
  property bool _settleRead: false

  // A change went through (or its settle read came back): what Hyprland runs
  // may have moved, so the panel reads the displays again.
  signal applied()

  function refresh() { _run(["state"]) }
  function toggle() { _run(["toggle"]) }
  function set(key, value) { setPairs([key, value]) }
  // [key, value, key, value, ...], applied together.
  function setPairs(pairs) {
    var args = ["set"]
    var held = { sdrbrightness: _held.sdrbrightness, sdrsaturation: _held.sdrsaturation }
    for (var i = 0; i < pairs.length; i++) {
      args.push(String(pairs[i]))
      if (i % 2 === 0 && (pairs[i] === "sdrbrightness" || pairs[i] === "sdrsaturation")) held[pairs[i]] = Number(pairs[i + 1])
    }
    _held = held
    // A drag sends many: one still waiting for the same single setting is
    // replaced, not followed.
    var last = _queue.length > 0 ? _queue[_queue.length - 1] : null
    if (ctl.running && args.length === 3 && last && last.length === 3 && last[0] === "set" && last[1] === args[1]) {
      _queue = _queue.slice(0, -1).concat([args])
      return
    }
    _run(args)
  }
  // Writes the load and apply blocks into hypr/monitors.lua; only ever run
  // from the panel's button.
  function runSetup() { _run(["setup"]) }
  // After the display panel changed the controlled monitor's resolution:
  // hdrctl re-fits the remembered rate and the 10-bit pin to it, saves and
  // re-applies; then the state is read again.
  function reapply() { if (setupInstalled) _run(["apply"]) }

  function _run(args) {
    if (ctl.running) {
      // A call that is already waiting, word for word, would only repeat it.
      // Not a toggle: two of them cancel out.
      var key = JSON.stringify(args)
      if (args[0] !== "toggle" && _queue.some(function(q) { return JSON.stringify(q) === key })) return
      var queue = _queue
      if (queue.length >= _maxQueue) {
        // Full: a state read waiting is the one to let go, since any later
        // call prints the state too. Otherwise this call is dropped.
        var i = -1
        for (var j = 0; j < queue.length; j++) if (queue[j][0] === "state") { i = j; break }
        if (i < 0) {
          lastError = "hdrctl is not answering; a change was dropped"  // i18n: ignore
          return
        }
        queue = queue.slice(0, i).concat(queue.slice(i + 1))
      }
      _queue = queue.concat([args])
      return
    }
    _current = args
    _timedOut = false
    ctl.command = [ctlPath].concat(args)
    if (args[0] === "set" || args[0] === "toggle" || args[0] === "apply") settle.restart()
    ctl.running = true
    deadline.restart()
  }

  // hdrctl gives every hyprctl call a time limit, so a run ends on its own
  // well inside this; past it the call is stopped, so the controls can't stay
  // busy for good.
  property bool _timedOut: false
  Timer {
    id: deadline
    interval: 45000
    onTriggered: {
      if (!ctl.running) return
      root._timedOut = true
      ctl.running = false
    }
  }

  // A monitor rule can land a moment after hdrctl returns, so read the live
  // state once more after a change.
  Timer {
    id: settle
    interval: 900
    onTriggered: {
      if (ctl.running) { restart(); return }
      root._settleRead = true
      root.refresh()
    }
  }

  // The settings file changes from outside too (a keybinding running
  // `hdrctl toggle`, the terminal): read the state again when it does.
  readonly property string settingsPath: {
    var base = Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")
    return base + "/omarchy-monitor-control/settings"
  }

  FileView {
    path: root.settingsPath
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); external.restart() }
  }

  Timer {
    id: external
    interval: 400
    onTriggered: {
      if (ctl.running) { restart(); return }
      // Read as a settle read, so the panel re-reads the displays too: the
      // rate may have changed with it.
      root._settleRead = true
      root.refresh()
    }
  }

  Process {
    id: ctl
    running: false
    command: []
    stdout: StdioCollector { id: out; waitForEnd: true }
    stderr: StdioCollector { id: err; waitForEnd: true }
    onExited: function(exitCode) {
      deadline.stop()
      var verb = root._current.length > 0 ? root._current[0] : ""
      var settled = root._settleRead && verb === "state"
      if (settled) root._settleRead = false
      if (root._timedOut) {
        root._timedOut = false
        root.lastError = "hdrctl did not finish in time and was stopped"  // i18n: ignore
        // Hyprland is likely not answering: keep the changes still waiting,
        // but drop the extra state reads, and read the state once at the end.
        root._queue = root._queue.filter(function(args) { return args[0] !== "state" }).concat([["state"]])
      } else if (verb === "apply") {
        // apply prints nothing to parse; 3 (setup needed) is not an error here.
        if (exitCode !== 0 && exitCode !== 3) root.lastError = String(err.text || "").trim().slice(0, 200)
        root._queue = [["state"]].concat(root._queue)
      } else if (exitCode === 0 && verb === "setup") {
        // setup prints its status, not the whole state: read that next.
        root.lastError = ""
        root._queue = [["state"]].concat(root._queue)
      } else if (exitCode === 0) {
        try {
          var parsed = JSON.parse(String(out.text || ""))
          if (parsed && typeof parsed === "object") {
            root.info = parsed
            root.lastError = ""
            if (verb === "set" || verb === "toggle") root.applyFailed = parsed.applied === "failed"
            if (verb === "set" || verb === "toggle" || settled) root.applied()
          }
        } catch (e) {
          root.lastError = "hdrctl returned bad JSON"  // i18n: ignore
        }
      } else {
        root.lastError = String(err.text || "").trim().slice(0, 200)
      }
      if (!root._queue.some(function(args) { return args[0] === "set" })) root._held = ({})
      if (root._queue.length > 0) {
        var next = root._queue[0]
        root._queue = root._queue.slice(1)
        root._run(next)
      }
    }
  }

  Component.onCompleted: refresh()
}
