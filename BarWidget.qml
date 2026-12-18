import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// HDR switch for the bar. Left click opens the settings card, right click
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

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  MonitorService { id: hdr }

  // Re-read on open: the monitor or the panel may have changed it meanwhile.
  onPopupOpenChanged: if (popupOpen) { hdr.refresh(); hdr.refreshBrightness() }

  readonly property string brightnessText: hdr.brightnessPercent < 0 ? ""
    : strings.t("percent").arg(Commons.I18n.formatNumber(hdr.brightnessPercent, 0))

  // One scroll notch steps brightness by 5%.
  readonly property int brightnessStep: Math.max(1, Math.round(hdr.brightnessMax * 0.05))

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Icon only; brightness is in the tooltip and the card.
    text: hdr.hdrOn ? "\u{F0D7D}" : "\u{F0D7E}"
    tooltipText: !hdr.monitor ? strings.t("tooltip.none")
      : (hdr.hdrOn ? strings.t("tooltip.on") : strings.t("tooltip.off")).arg(hdr.monitor.name)
        + (hdr.brightnessAvailable ? "\n" + strings.t("tooltip.brightness").arg(root.brightnessText) : "")
        + "\n" + strings.t("tooltip.hint")
        + (hdr.brightnessAvailable ? "\n" + strings.t("tooltip.scroll") : "")

    // Hovering re-reads brightness, to catch changes made on the monitor.
    onTooltipHoveredChanged: if (tooltipHovered) hdr.refreshBrightness()
    onWheelMoved: function(delta) {
      hdr.stepBrightness(delta > 0 ? root.brightnessStep : -root.brightnessStep)
    }
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        if (hdr.ready) hdr.toggle()
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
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
          text: !hdr.monitor ? strings.t("noMonitor")
            : hdr.busy ? strings.t("busy")
            : strings.t("status")
                .arg(hdr.monitor.name)
                .arg(hdr.monitor.format)
                .arg(Commons.I18n.formatNumber(hdr.monitor.refreshRate, 0))
        }
        Detail {
          width: parent.width
          text: hdr.lastError
          visible: text !== ""
          color: Commons.Color.urgent !== undefined ? Commons.Color.urgent : root.textColor
          opacity: 1
        }
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: hdr.ready }

      // The monitor's own backlight, over DDC/CI.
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
          visible: hdr.brightnessReason !== ""
          text: hdr.brightnessReason !== "" ? hdr.brightnessReason : ""
        }
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: hdr.ready }

      SwitchRow {
        visible: hdr.ready
        label: strings.t("hdr")
        detail: strings.t("hdr.detail")
        checked: hdr.hdrOn
        onToggled: hdr.set("enabled", hdr.hdrOn ? 0 : 1)
      }

      SwitchRow {
        visible: hdr.ready
        label: strings.t("autoHdr")
        detail: strings.t("autoHdr.detail")
        checked: hdr.autoHdr
        onToggled: hdr.set("auto_hdr", hdr.autoHdr ? 0 : 1)
      }

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: hdr.ready }

      Column {
        visible: hdr.ready
        width: parent.width
        spacing: Style.space(8)

        // Live values. Outside HDR hdr.lua holds both at 1.0, so the sliders
        // are greyed out there and the saved HDR values are named below.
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

      PanelSeparator { width: parent.width; foreground: root.textColor; visible: hdr.ready }

      // Refresh rate: one chip per whole rate at the current resolution, from
      // 48 Hz up; while 10-bit is on, only the rates the connection carries.
      Column {
        visible: hdr.ready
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

        // A ButtonGroup is one row and can't wrap, and a row wider than the
        // card draws its last chip, and that chip's hover ring, over the
        // card's edge. So the chips are kept small, and if they still don't
        // fit, the slowest rates are dropped until they do.
        ButtonGroup {
          id: rateGroup

          property int maxChips: 99
          readonly property real available: parent ? parent.width : 0

          readonly property var allChips: {
            var seen = {}
            var list = [{ value: "", label: strings.t("refresh.auto") }]
            for (var i = 0; i < hdr.rates.length; i++) {
              var r = hdr.rates[i]  // fastest first
              var whole = Math.round(r.rate)
              if (whole < 48 || seen[whole]) continue
              if (hdr.tenBit && r.rate > hdr.hdrMaxRefresh + 0.5) continue
              seen[whole] = true
              list.push({
                value: r.mode,
                label: Commons.I18n.formatNumber(whole, 0),
                tooltip: strings.t("refresh.hz").arg(Commons.I18n.formatNumber(whole, 0))
              })
            }
            return list
          }

          options: allChips.slice(0, Math.max(2, maxChips))
          value: hdr.modeAuto ? "" : hdr.mode
          foreground: root.textColor
          fontSize: Style.font.caption
          spacing: Style.spacing.sm
          onChanged: function(v) { hdr.set("mode", v) }

          // Only ever shrinks while laid out, so it settles; a new list of
          // rates or a new width starts over from all of them.
          function refit() {
            if (available > 0 && implicitWidth > available && options.length > 2)
              maxChips = options.length - 1
          }
          onImplicitWidthChanged: Qt.callLater(refit)
          onAllChipsChanged: maxChips = 99
          onAvailableChanged: maxChips = 99
        }

        Detail {
          width: parent.width
          visible: hdr.tenBit
          text: strings.t("refresh.limited").arg(Commons.I18n.formatNumber(hdr.hdrMaxRefresh, 0))
        }
      }
    }
  }
}
