import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Monitor Control for the bar. Left click opens the settings card, right click
// switches HDR on or off. The work is done by MonitorService (./hdrctl), which
// writes the settings that hypr/monitor-control.lua applies.
BarWidget {
  id: root
  moduleName: "sugan.monitor-control"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool popupOpen: false
  function close() { popupOpen = false }

  readonly property color textColor: Commons.Color.popups.text
  readonly property color urgentColor: Commons.Color.urgent !== undefined ? Commons.Color.urgent : textColor

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  MonitorService { id: hdr }

  // Re-read on open: the monitor or the panel may have changed it meanwhile.
  onPopupOpenChanged: if (popupOpen) { hdr.refresh(); hdr.refreshBrightness() }

  readonly property string brightnessText: hdr.brightnessPercent < 0 ? ""
    : strings.t("percent").arg(Commons.I18n.formatNumber(hdr.brightnessPercent, 0))

  // One scroll notch steps brightness by 5%.
  readonly property int brightnessStep: Math.max(1, Math.round(hdr.brightnessMax * 0.05))

  // HDR controls need the module loaded from hypr/monitors.lua.
  readonly property bool controlsShown: hdr.ready && hdr.setupInstalled

  // Why brightness can't be set, in the user's language when hdrctl said why.
  readonly property string brightnessMessage: {
    switch (hdr.brightnessCode) {
    case "": return ""
    case "no-ddcutil": return strings.t("brightness.noDdcutil")
    case "no-ddc": return strings.t("brightness.noDdc")
    case "no-monitor": return strings.t("brightness.noMonitor")
    default: return hdr.brightnessReason !== "" ? hdr.brightnessReason : strings.t("brightness.failed")
    }
  }

  readonly property string setupMessage: {
    if (!hdr.setup || hdr.setupInstalled) return ""
    switch (hdr.setupReason) {
    case "no-lua-config": return strings.t("setup.noLua")
    case "no-monitors-lua": return strings.t("setup.noMonitorsLua").arg(String(hdr.setup.monitorsLua || ""))
    case "unsafe-path": return strings.t("setup.unsafePath")
    default: return strings.t("setup.needed")
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Icon only (md-desktop-mac, so it differs from Omarchy's own display icon); brightness is in the tooltip and the card.
    // While HDR is on, "HDR" is written inside the screen (hdrBadge below).
    text: "\u{F01C4}"
    tooltipText: (!hdr.monitor ? strings.t("tooltip.none")
      : (hdr.hdrOn ? strings.t("tooltip.on") : strings.t("tooltip.off")).arg(hdr.monitor.name))
        + (hdr.loaded && !hdr.setupInstalled ? "\n" + strings.t("tooltip.setup") : "")
        + (hdr.brightnessAvailable ? "\n" + strings.t("tooltip.brightness").arg(root.brightnessText) : "")
        + "\n" + (root.controlsShown ? strings.t("tooltip.hint") : strings.t("tooltip.hintOpen"))
        + (hdr.brightnessAvailable ? "\n" + strings.t("tooltip.scroll") : "")

    // Hovering re-reads brightness, to catch changes made on the monitor.
    onTooltipHoveredChanged: if (tooltipHovered) hdr.refreshBrightness()
    onWheelMoved: function(delta) {
      hdr.stepBrightness(delta > 0 ? root.brightnessStep : -root.brightnessStep)
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton && root.controlsShown) {
        hdr.toggle()
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  // "HDR" inside the monitor glyph's screen. Sized and placed from the glyph
  // as painted, so it follows the bar's icon size; the screen sits above the
  // glyph's middle because the stand takes the bottom.
  Text {
    id: hdrBadge
    visible: hdr.hdrOn && button.iconPaintedHeight > 0
    textFormat: Text.PlainText
    text: "HDR"  // i18n: ignore (a format name, the same in every language)
    color: button.foreground
    font.family: Style.font.family
    font.bold: true
    font.pixelSize: Math.max(5, Math.round(button.iconPaintedHeight * 0.26))
    font.letterSpacing: -0.3
    renderType: Text.NativeRendering
    anchors.centerIn: button
    anchors.horizontalCenterOffset: button.iconCenterErrorX - 0.5
    anchors.verticalCenterOffset: button.iconCenterErrorY - button.iconPaintedHeight * 0.07
    scale: button.pressScale
  }


  component Label: Text {
    textFormat: Text.PlainText
    color: root.textColor
    font.family: Style.font.family
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  component Detail: Label {
    opacity: 0.6
    font.pixelSize: Style.font.caption
    wrapMode: Text.WordWrap
    elide: Text.ElideNone
  }

  // A label and detail line with a switch at the end.
  component SwitchRow: Item {
    id: row
    property string label: ""
    property string detail: ""
    property bool checked: false
    signal toggled()

    width: parent ? parent.width : 0
    implicitHeight: Math.max(texts.implicitHeight, toggle.implicitHeight)

    Column {
      id: texts
      anchors.left: parent.left
      anchors.right: toggle.left
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)
      Label { width: parent.width; text: row.label }
      Detail { width: parent.width; text: row.detail; visible: text !== "" }
    }

    ToggleSwitch {
      id: toggle
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      checked: row.checked
      busy: hdr.busy
      foreground: root.textColor
      onToggled: row.toggled()
    }
  }

  // A label with the value at the end and a slider below, applied on release.
  component SliderRow: Column {
    id: srow
    property string label: ""
    property real value: 1
    property real minimum: 0
    property real maximum: 1
    property real step: 0.05
    // Show the value as a percentage of maximum instead of as a number.
    property bool percent: false
    // Greyed out and not draggable when false.
    property bool active: true
    signal released(real value)

    // After a release the knob holds where it was let go until the new value
    // comes back, instead of jumping to the old one and then to the new one.
    property bool holding: false
    property real held: 0
    onValueChanged: holding = false

    // Values land on the step: 1.35, not 1.3372.
    function snap(v) {
      var s = minimum + Math.round((v - minimum) / step) * step
      return Math.max(minimum, Math.min(maximum, Number(s.toFixed(4))))
    }
    readonly property real shown: snap(slider.liveValue)

    width: parent ? parent.width : 0
    spacing: Style.space(4)
    enabled: active
    opacity: active ? 1 : 0.45

    Timer { id: holdTimer; interval: 3000; onTriggered: srow.holding = false }

    Item {
      width: parent.width
      implicitHeight: name.implicitHeight
      Label { id: name; anchors.left: parent.left; text: srow.label }
      Label {
        anchors.right: parent.right
        text: srow.percent
          ? strings.t("percent").arg(Commons.I18n.formatNumber(Math.round(srow.shown * 100 / Math.max(1, srow.maximum)), 0))
          : Commons.I18n.formatNumber(srow.shown, 2)
        opacity: 0.7
      }
    }

    PanelSlider {
      id: slider
      bar: root.bar
      width: parent.width
      height: Style.space(20)
      minimum: srow.minimum
      maximum: srow.maximum
      step: srow.step
      integer: srow.step >= 1
      value: srow.holding ? srow.held : srow.value
      onReleased: function(v) {
        var s = srow.snap(v)
        srow.held = s
        srow.holding = true
        holdTimer.restart()
        srow.released(s)
      }
    }
  }


  // A row of chips for a list that can be long. A ButtonGroup is one row and
  // can't wrap, and a row wider than the card draws its last chip, and that
  // chip's hover ring, over the card's edge. So the chips are kept small, and
  // if they still don't fit, the last ones (the slowest rates) are dropped
  // until they do.
  component RateChips: ButtonGroup {
    id: group
    property var chips: []
    property int maxChips: 99
    readonly property real available: parent ? parent.width : 0
    signal picked(string value)

    options: chips.slice(0, Math.max(2, maxChips))
    foreground: root.textColor
    fontSize: Style.font.caption
    spacing: Style.spacing.sm
    onChanged: function(v) { if (v !== group.value) group.picked(v) }

    // Only ever shrinks while laid out, so it settles; a new list or a new
    // width starts over from all of them.
    function refit() {
      if (available > 0 && implicitWidth > available && options.length > 2)
        maxChips = options.length - 1
    }
    onImplicitWidthChanged: Qt.callLater(refit)
    onChipsChanged: maxChips = 99
    onAvailableChanged: maxChips = 99
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(330))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(12)

      // Header: title, monitor, what it runs at now.
      Column {
        width: parent.width
        spacing: Style.space(2)

        Label {
          width: parent.width
          text: strings.t("title")
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
        Detail {
          width: parent.width
          text: !hdr.loaded ? strings.t("loading")
            : hdr.savedMissing ? strings.t("savedMissing")
            : !hdr.monitor ? strings.t("noMonitor")
            : hdr.busy ? strings.t("busy")
            : strings.t("status")
                .arg(hdr.monitor.name)
                .arg(hdr.monitor.format)
                .arg(Commons.I18n.formatNumber(hdr.monitor.refreshRate, 0))
        }
        Detail {
          width: parent.width
          text: hdr.applyFailed ? strings.t("applyFailed") : hdr.lastError
          visible: text !== ""
          color: root.urgentColor
          opacity: 1
        }
      }

      // Which monitor to control, when there is a choice to make.
      Column {
        visible: hdr.monitors.length > 1 || (hdr.savedMissing && hdr.monitors.length > 0)
        width: parent.width
        spacing: Style.space(6)

        Label { width: parent.width; text: strings.t("monitor") }

        ButtonGroup {
          options: hdr.monitors.map(function(m) {
            return { value: String(m.description), label: String(m.name), tooltip: String(m.description) }
          })
          value: hdr.monitor ? String(hdr.monitor.description) : ""
          foreground: root.textColor
          fontSize: Style.font.caption
          spacing: Style.spacing.sm
          onChanged: function(v) { if (!hdr.monitor || v !== hdr.monitor.description) hdr.set("output", v) }
        }
      }

      // The Hyprland side isn't set up: say so, and offer to do it. Nothing
      // edits the config until the button is pressed.
      Column {
        visible: hdr.loaded && !hdr.setupInstalled && hdr.monitors.length > 0
        width: parent.width
        spacing: Style.space(6)

        PanelSeparator { width: parent.width; foreground: root.textColor }
        Label { width: parent.width; text: strings.t("setup.title") }
        Detail { width: parent.width; text: root.setupMessage }
        Button {
          visible: hdr.canSetup
          text: hdr.busy ? strings.t("busy") : strings.t("setup.button")
          tooltipText: strings.t("setup.tooltip")
          bordered: true
          enabled: !hdr.busy
          foreground: root.textColor
          fontSize: Style.font.caption
          onClicked: hdr.runSetup()
        }
      }

      // Set up from another copy of the plugin, or beside the hand-made
      // hypr.hdr setup this plugin started as.
      Detail {
        width: parent.width
        visible: text !== ""
        text: hdr.legacyModule ? strings.t("setup.legacy")
          : hdr.setupInstalled && !hdr.setupCurrent ? strings.t("setup.otherCopy")
          : ""
      }
      Button {
        visible: hdr.setupInstalled && !hdr.setupCurrent && hdr.canSetup
        text: strings.t("setup.repoint")
        bordered: true
        enabled: !hdr.busy
        foreground: root.textColor
        fontSize: Style.font.caption
        onClicked: hdr.runSetup()
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: hdr.ready }

      // The monitor's own backlight, over DDC/CI. Works without the Hyprland
      // side, so it shows whenever there is a monitor.
      Column {
        visible: hdr.ready
        width: parent.width
        spacing: Style.space(4)

        SliderRow {
          visible: hdr.brightnessAvailable
          label: strings.t("brightness")
          minimum: 0
          maximum: hdr.brightnessMax
          step: 1
          percent: true
          value: Math.max(0, hdr.brightness)
          onReleased: function(v) { hdr.setBrightness(v) }
        }

        Label {
          visible: !hdr.brightnessAvailable
          width: parent.width
          text: strings.t("brightness")
        }
        Detail {
          width: parent.width
          visible: text !== ""
          text: root.brightnessMessage
        }
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: root.controlsShown }

      SwitchRow {
        visible: root.controlsShown
        label: strings.t("hdr")
        detail: strings.t("hdr.detail")
        checked: hdr.hdrOn
        onToggled: hdr.set("enabled", hdr.hdrOn ? 0 : 1)
      }

      SwitchRow {
        visible: root.controlsShown
        label: strings.t("autoHdr")
        detail: strings.t("autoHdr.detail")
        checked: hdr.autoHdr
        onToggled: hdr.set("auto_hdr", hdr.autoHdr ? 0 : 1)
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: root.controlsShown }

      Column {
        visible: root.controlsShown
        width: parent.width
        spacing: Style.space(8)

        // Live values. Outside HDR monitor-control.lua holds both at 1.0, so
        // the sliders are greyed out there and the saved HDR values are named
        // below.
        SliderRow {
          label: strings.t("sdrBrightness")
          minimum: 0.5
          maximum: 2.0
          active: hdr.hdrOn
          value: hdr.liveSdrBrightness
          onReleased: function(v) { hdr.set("sdrbrightness", v.toFixed(2)) }
        }

        SliderRow {
          label: strings.t("sdrSaturation")
          minimum: 0.5
          maximum: 1.5
          active: hdr.hdrOn
          value: hdr.liveSdrSaturation
          onReleased: function(v) { hdr.set("sdrsaturation", v.toFixed(2)) }
        }

        Detail {
          width: parent.width
          text: hdr.hdrOn ? strings.t("sdr.detail")
            : strings.t("sdr.fixed")
                .arg(Commons.I18n.formatNumber(hdr.sdrBrightness, 2))
                .arg(Commons.I18n.formatNumber(hdr.sdrSaturation, 2))
        }
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: root.controlsShown }

      // Refresh rate: one chip per whole rate at the current resolution, from
      // 48 Hz up; while 10-bit is on under a limit, only the rates under it.
      Column {
        visible: root.controlsShown
        width: parent.width
        spacing: Style.space(6)

        // The chips are bare numbers, so the heading carries the unit; with
        // Auto selected it shows what the monitor actually runs at.
        Label {
          width: parent.width
          text: (hdr.modeAuto || hdr.mode === "") && hdr.monitor
            ? strings.t("refresh.current")
                .arg(strings.t("refresh"))
                .arg(strings.t("refresh.hz").arg(Commons.I18n.formatNumber(Math.round(hdr.monitor.refreshRate), 0)))
            : strings.t("refresh.unit").arg(strings.t("refresh"))
        }

        RateChips {
          chips: {
            var seen = {}
            var list = [{ value: "", label: strings.t("refresh.auto") }]
            for (var i = 0; i < hdr.rates.length; i++) {
              var r = hdr.rates[i]  // fastest first
              var whole = Math.round(r.rate)
              if (whole < 48 || seen[whole]) continue
              if (hdr.tenBit && hdr.limited && r.rate > hdr.hdrMaxRefresh + 0.5) continue
              seen[whole] = true
              list.push({
                value: String(r.mode),
                label: Commons.I18n.formatNumber(whole, 0),
                tooltip: strings.t("refresh.hz").arg(Commons.I18n.formatNumber(whole, 0))
              })
            }
            return list
          }
          value: hdr.modeAuto ? "" : hdr.mode
          onPicked: function(v) { hdr.set("mode", v) }
        }

        Detail {
          width: parent.width
          visible: hdr.tenBit && hdr.limited
          text: strings.t("refresh.limited").arg(Commons.I18n.formatNumber(hdr.hdrMaxRefresh, 0))
        }
      }

      // The fastest rate 10-bit may run at. Some connections (a 4K monitor on
      // DisplayPort 1.4 without DSC) can't carry 10-bit at the top rates, and
      // the monitor goes blank or falls back; off by default.
      Column {
        visible: root.controlsShown
        width: parent.width
        spacing: Style.space(6)

        Label { width: parent.width; text: strings.t("limit") }

        RateChips {
          chips: {
            var seen = {}
            var list = [{ value: "0", label: strings.t("limit.off") }]
            // The fastest rate is the same as no limit, so it is left out.
            for (var i = 1; i < hdr.rates.length; i++) {
              var whole = Math.round(hdr.rates[i].rate)
              if (whole < 48 || seen[whole] || whole >= Math.round(hdr.rates[0].rate)) continue
              seen[whole] = true
              list.push({
                value: String(whole),
                label: Commons.I18n.formatNumber(whole, 0),
                tooltip: strings.t("refresh.hz").arg(Commons.I18n.formatNumber(whole, 0))
              })
            }
            return list
          }
          value: hdr.limited ? String(Math.round(hdr.hdrMaxRefresh)) : "0"
          onPicked: function(v) { hdr.set("hdr_max_refresh", v) }
        }

        Detail {
          width: parent.width
          text: strings.t("limit.detail")
        }
      }
    }
  }
}
