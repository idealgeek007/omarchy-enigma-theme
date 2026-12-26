import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "enigma.disk-space"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Turn the widget urgent when / has less than this share free...
  property real warnBelowPercent: 10
  // ...or less than this many bytes free, whichever trips first.
  property real warnBelowBytes: 10e9

  // One entry per filesystem: { target, size, avail }. / comes first.
  property var mounts: []
  property bool popupOpen: false

  readonly property var rootMount: mounts.length > 0 && mounts[0].target === "/" ? mounts[0] : null
  readonly property real rootFreePercent: rootMount ? 100 * rootMount.avail / rootMount.size : -1
  readonly property bool low: rootMount !== null
    && (rootFreePercent < warnBelowPercent || rootMount.avail < warnBelowBytes)

  function close() { popupOpen = false }

  function refresh() {
    if (!dfProc.running) dfProc.running = true
  }

  function formatBytes(bytes) {
    if (bytes >= 1e12) return strings.t("size.tb").arg(Commons.I18n.formatNumber(bytes / 1e12, 1))
    if (bytes >= 1e9) {
      var gb = bytes / 1e9
      return strings.t("size.gb").arg(Commons.I18n.formatNumber(gb, gb < 100 ? 1 : 0))
    }
    return strings.t("size.mb").arg(Commons.I18n.formatNumber(bytes / 1e6, 0))
  }

  // df prints: source size avail target. The target goes last so a mount
  // path with spaces still parses. Btrfs subvolumes share one source and the
  // same numbers, so keep one row per source, preferring /.
  function parse(raw) {
    var lines = String(raw || "").split("\n")
    var bySource = {}
    var order = []
    for (var i = 1; i < lines.length && i < 200; i++) {
      var m = /^(\S+)\s+(\d+)\s+(\d+)\s+(.+)$/.exec(lines[i].trim())
      if (!m) continue
      var size = Number(m[2])
      var avail = Number(m[3])
      if (!isFinite(size) || !isFinite(avail) || size <= 0 || avail < 0) continue
      var entry = { target: m[4].slice(0, 200), size: size, avail: Math.min(avail, size) }
      var existing = bySource[m[1]]
      if (!existing) {
        bySource[m[1]] = entry
        order.push(m[1])
      } else if (entry.target === "/" || (existing.target !== "/" && entry.target.length < existing.target.length)) {
        bySource[m[1]] = entry
      }
    }
    var list = order.map(function(s) { return bySource[s] })
    list.sort(function(a, b) {
      if (a.target === "/") return -1
      if (b.target === "/") return 1
      return a.target < b.target ? -1 : (a.target > b.target ? 1 : 0)
    })
    mounts = list.slice(0, 5)
  }

  onPopupOpenChanged: if (popupOpen) refresh()
  Component.onCompleted: refresh()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Process {
    id: dfProc
    command: ["df", "-B1", "--output=source,size,avail,target",
              "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs", "-x", "overlay",
              "-x", "squashfs", "-x", "fuse.portal", "-x", "fuse.gvfsd-fuse"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parse(text)
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.low
    text: root.rootMount ? "󰋊 " + root.formatBytes(root.rootMount.avail) : "󰋊"
    tooltipText: !root.rootMount
      ? strings.t("tooltip.unknown")
      : strings.t(root.low ? "tooltip.low" : "tooltip")
          .arg(root.formatBytes(root.rootMount.avail))
          .arg(Commons.I18n.formatNumber(root.rootFreePercent, 0))
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.refresh()
      else root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(280))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Repeater {
        model: root.mounts

        Column {
          required property var modelData
          readonly property real usedFraction: 1 - modelData.avail / modelData.size
          readonly property bool rowLow: modelData.target === "/" && root.low
          width: column.width
          spacing: Style.space(4)

          Item {
            width: parent.width
            implicitHeight: Math.max(pathText.implicitHeight, freeText.implicitHeight)

            Text {
              id: pathText
              textFormat: Text.PlainText
              anchors.left: parent.left
              width: parent.width - freeText.implicitWidth - Style.space(12)
              text: modelData.target
              elide: Text.ElideMiddle
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Text {
              id: freeText
              textFormat: Text.PlainText
              anchors.right: parent.right
              text: strings.t("row.free").arg(root.formatBytes(modelData.avail)).arg(root.formatBytes(modelData.size))
              color: Commons.Color.popups.text
              opacity: 0.7
              font.family: Style.font.family
              font.pixelSize: Style.font.bodySmall
            }
          }

          Rectangle {
            width: parent.width
            height: Style.space(6)
            radius: height / 2
            color: Qt.alpha(Commons.Color.popups.text, 0.15)

            Rectangle {
              width: parent.width * Math.max(0, Math.min(1, usedFraction))
              height: parent.height
              radius: parent.radius
              color: rowLow ? Commons.Color.urgent : Commons.Color.accent
            }
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: strings.t("hint")
        color: Commons.Color.popups.text
        opacity: 0.5
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }
  }
}
