import QtQuick
import Quickshell
import Quickshell.Io

// Talks to ./hdrctl, which owns the settings file and asks Hyprland to apply
// it (see hypr/monitor-control.lua). Every call returns the full state as JSON,
// so the widget only ever shows what hdrctl reports. Arguments are passed as
// an argv array, never through a shell.
//
// New features: add a key to hdrctl (KEYS, DEFAULTS, validate, state) and to
// monitor-control.lua's add_hdr(), then a control that calls set(key, value).
Item {
  id: root

  readonly property string ctlPath: String(Qt.resolvedUrl("hdrctl")).replace(/^file:\/\//, "")

  property var info: null
  property string lastError: ""
  readonly property bool busy: ctl.running
  readonly property bool ready: monitor !== null

  readonly property bool hdrOn: ready && info.enabled
  readonly property bool autoHdr: ready && info.autoHdr
  readonly property bool tenBit: hdrOn || autoHdr
  // Saved values: what HDR uses. monitor-control.lua keeps SDR at 1.0 for accurate color.
  readonly property real sdrBrightness: ready ? info.sdrBrightness : 1
  readonly property real sdrSaturation: ready ? info.sdrSaturation : 1
  // What Hyprland runs the monitor with right now.
  readonly property real liveSdrBrightness: ready && monitor.sdrBrightness !== undefined ? monitor.sdrBrightness : 1
  readonly property real liveSdrSaturation: ready && monitor.sdrSaturation !== undefined ? monitor.sdrSaturation : 1
  readonly property real hdrMaxRefresh: ready ? info.hdrMaxRefresh : 98
  readonly property string mode: ready ? info.mode : ""
  readonly property bool modeAuto: ready && info.modeAuto
  readonly property var monitor: info && info.monitor ? info.monitor : null
  readonly property var rates: ready ? info.rates : []

  // Calls made while one runs wait here, in order; the last word wins anyway
  // since each one is applied in full.
  property var _queue: []

  function refresh() { _run(["state"]) }
  function toggle() { _run(["toggle"]) }
  function set(key, value) { _run(["set", String(key), String(value)]) }

  function _run(args) {
    if (ctl.running) {
      _queue = _queue.concat([args])
      return
    }
    ctl.command = [ctlPath].concat(args)
    if (args[0] !== "state") settle.restart()
    ctl.running = true
  }

  // A monitor rule can land a moment after hdrctl returns, so read the live
  // state once more after a change.
  Timer {
    id: settle
    interval: 900
    onTriggered: if (ctl.running) restart(); else root.refresh()
  }

  // The brightness keys run omarchy-brightness-display, which rewrites this
  // cache file on every step it applies. Re-read the level once the keys go
  // quiet, so the bar follows them.
  FileView {
    path: root.monitor
      ? (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omarchy-brightness-display-ddc/"
        + String(root.monitor.name).replace(/[^A-Za-z0-9_.-]/g, "_") + ".bus"
      : ""
    watchChanges: true
    printErrors: false
    onFileChanged: { reload(); keyRead.restart() }
  }

  Timer {
    id: keyRead
    interval: 500
    onTriggered: root.refreshBrightness()
  }

  Process {
    id: ctl
    running: false
    command: []
    stdout: StdioCollector { id: out; waitForEnd: true }
    stderr: StdioCollector { id: err; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          root.info = JSON.parse(String(out.text || ""))
          root.lastError = ""
        } catch (e) {
          root.lastError = "hdrctl returned bad JSON"  // i18n: ignore
        }
      } else {
        root.lastError = String(err.text || "").trim().slice(0, 200)
      }
      if (root._queue.length > 0) {
        var next = root._queue[0]
        root._queue = root._queue.slice(1)
        root._run(next)
      }
    }
  }

  // --- Monitor brightness (DDC/CI, `hdrctl brightness`) ---------------------
  // A process of its own: a DDC read takes a fraction of a second and should
  // never hold up an HDR switch. While one call runs, later ones collapse into
  // a single pending target, so a burst of scroll steps sends only the last.

  property bool brightnessAvailable: false
  property string brightnessReason: ""
  property int brightness: -1
  property int brightnessMax: 100
  readonly property int brightnessPercent: brightness < 0 ? -1
    : Math.round(brightness * 100 / Math.max(1, brightnessMax))
  readonly property bool brightnessBusy: ddc.running

  property int _brightnessTarget: -1
  property bool _brightnessReadPending: false

  function refreshBrightness() {
    if (ddc.running) { _brightnessReadPending = true; return }
    _runDdc([])
  }

  function setBrightness(value) {
    var v = Math.max(0, Math.min(brightnessMax, Math.round(value)))
    brightness = v  // show it now; the reply confirms it
    if (ddc.running) { _brightnessTarget = v; return }
    _runDdc([String(v)])
  }

  function stepBrightness(delta) {
    if (!brightnessAvailable || brightness < 0) return
    setBrightness(brightness + delta)
  }

  function _runDdc(args) {
    ddc.command = [ctlPath, "brightness"].concat(args)
    ddc.running = true
  }

  Process {
    id: ddc
    running: false
    command: []
    stdout: StdioCollector { id: ddcOut; waitForEnd: true }
    stderr: StdioCollector { id: ddcErr; waitForEnd: true }
    onExited: function(exitCode) {
      var waiting = root._brightnessTarget >= 0
      if (exitCode === 0) {
        try {
          var b = JSON.parse(String(ddcOut.text || ""))
          root.brightnessAvailable = b.available === true
          root.brightnessReason = b.available ? "" : String(b.reason || "").slice(0, 200)
          if (b.available) {
            root.brightnessMax = Math.max(1, b.max | 0)
            if (!waiting) root.brightness = b.value | 0
          }
        } catch (e) {
          root.brightnessReason = "hdrctl returned bad JSON"  // i18n: ignore
        }
      } else {
        root.brightnessReason = String(ddcErr.text || "").trim().slice(0, 200)
        if (!waiting) root._brightnessReadPending = true  // show the real value again
      }

      if (waiting) {
        var target = root._brightnessTarget
        root._brightnessTarget = -1
        root._runDdc([String(target)])
      } else if (root._brightnessReadPending) {
        root._brightnessReadPending = false
        root._runDdc([])
      }
    }
  }

  Component.onCompleted: {
    refresh()
    refreshBrightness()
  }
}
