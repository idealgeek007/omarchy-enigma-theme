import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Treemap.js" as Treemap

// Everything is drawn in shades of the text color, with one thing in the accent:
// the biggest user, or whatever the pointer is on.
BarWidget {
  id: root
  moduleName: "enigma.usage"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property int samples: 40       // columns in the CPU graph
  readonly property real sampleSeconds: 3 // INTERVAL in usage.py

  property bool popupOpen: false
  // From usage.py; every `rows` is [{ name, value }], largest first.
  property var history: []  // [{ percent, rows }], oldest first
  property var ram: null    // { total, used, rows }
  property var storage: null // { total, used, rows, age, scanning }

  readonly property string helper: decodeURIComponent(String(Qt.resolvedUrl("usage.py")).replace(/^file:\/\//, ""))
  readonly property color ink: Commons.Color.popups.text
  readonly property var cpuRows: averageCpu(5)

  // The name under the pointer in each section, or "".
  property string cpuHover: ""
  property string storageHover: ""
  property string ramRowHover: ""
  readonly property string ramHover: ramRowHover !== "" ? ramRowHover : ramAt(ramGrid.hoverColumn, ramGrid.hoverRow)
  readonly property string cpuFocus: cpuHover !== "" ? cpuHover : (cpuRows.length > 0 ? cpuRows[0].name : "")
  readonly property string ramFocus: ramHover !== "" ? ramHover : (ram && ram.rows.length > 0 ? ram.rows[0].name : "")
  readonly property string storageFocus: storageHover !== "" ? storageHover
    : (storage && storage.rows.length > 0 ? storage.rows[0].name : "")

  function close() { popupOpen = false }

  function parse(line) {
    var data
    try { data = JSON.parse(line) } catch (e) { console.warn("enigma.usage: bad helper output"); return }
    if (data.cpu) history = history.concat([data.cpu]).slice(-samples)
    if (data.ram) ram = data.ram
    if (data.storage) storage = data.storage
  }

  // Averaged over the last few samples, so the list doesn't reshuffle each tick.
  function averageCpu(count) {
    var recent = history.slice(-count), sums = {}
    recent.forEach(function(s) { s.rows.forEach(function(r) { sums[r.name] = (sums[r.name] || 0) + r.value }) })
    return Object.keys(sums).map(function(n) { return { name: n, value: sums[n] / recent.length } })
      .sort(function(a, b) { return b.value - a.value }).slice(0, 5)
  }

  function cpuShade(column, row) {
    var s = history[history.length - samples + column]
    if (!s) return Qt.alpha(ink, 0.08)
    var app = s.rows.find(function(r) { return r.name === cpuFocus })
    var dots = function(p) { return Math.round(p / 100 * cpuGrid.rows) }
    var total = Math.max(1, dots(s.percent))
    // Round up, or an app that is on top of a quiet machine never shows.
    if (app && app.value >= 1 && row < Math.min(total, Math.max(1, dots(app.value)))) return Commons.Color.accent
    return Qt.alpha(ink, row < total ? 0.55 : 0.08)
  }

  // The dots fill column by column: each app in turn, everything else, then free.
  function ramSlot(column, row) {
    if (!ram) return -1
    var bytes = (column * ramGrid.rows + row + 0.5) * ram.total / (ramGrid.columns * ramGrid.rows)
    for (var i = 0; i < ram.rows.length; i++) {
      bytes -= ram.rows[i].value
      if (bytes < 0) return i
    }
    var listed = ram.rows.reduce(function(s, r) { return s + r.value }, 0)
    return bytes < ram.used - listed ? ram.rows.length : -1
  }
  function ramAt(column, row) {
    var slot = column < 0 ? -1 : ramSlot(column, row)
    return slot >= 0 && slot < ram.rows.length ? ram.rows[slot].name : ""
  }
  function rankShade(i) { return Qt.alpha(ink, [0.95, 0.75, 0.6, 0.48, 0.38][i] || 0.22) }
  function ramShade(column, row) {
    var slot = ramSlot(column, row)
    if (slot < 0) return Qt.alpha(ink, 0.08)
    return slot < ram.rows.length && ram.rows[slot].name === ramFocus ? Commons.Color.accent : rankShade(slot)
  }

  function storageItems() {
    if (!storage || storage.rows.length === 0) return []
    var listed = storage.rows.reduce(function(s, r) { return s + r.value }, 0)
    return storage.rows.map(function(r) { return { name: r.name, value: r.value, kind: "folder" } })
      .concat([{ name: strings.t("other"), value: Math.max(0, storage.used - listed), kind: "other" },
               { name: strings.t("free"), value: storage.total - storage.used, kind: "free" }])
  }

  // Folders get the main area; everything else and free space stack beside them.
  // Areas stay in proportion across both.
  function storageTiles(w, h) {
    var items = storageItems()
    var sum = function(list) { return list.reduce(function(s, i) { return s + i.value }, 0) }
    var folders = items.filter(function(i) { return i.kind === "folder" })
    var rest = items.filter(function(i) { return i.kind !== "folder" && i.value > 0 })
    if (folders.length === 0) return []
    var mainWidth = w * sum(folders) / sum(items), y = 0
    return Treemap.layout(folders, mainWidth, h).concat(rest.map(function(i) {
      var tile = { x: mainWidth, y: y, w: w - mainWidth, h: h * i.value / sum(rest), item: i }
      y += tile.h
      return tile
    }))
  }

  function percent(value) { return strings.t("percent").arg(Commons.I18n.formatNumber(value, value < 10 ? 1 : 0)) }

  // Disks are sold in powers of 1000, RAM in powers of 1024.
  function size(bytes, k) {
    var gb = bytes / (k * k * k)
    if (gb >= k) return strings.t("size.tb").arg(Commons.I18n.formatNumber(gb / k, 1))
    if (gb >= 1) return strings.t("size.gb").arg(Commons.I18n.formatNumber(gb, gb < 100 ? 1 : 0))
    return strings.t("size.mb").arg(Commons.I18n.formatNumber(bytes / (k * k), 0))
  }
  function ramSize(bytes) { return size(bytes, 1024) }
  function diskSize(bytes) { return size(bytes, 1000) }

  function cpuCaption() {
    var ago = samples - 1 - cpuGrid.hoverColumn
    var s = cpuGrid.hoverColumn < 0 ? null : history[history.length - 1 - ago]
    return s ? strings.t("cpu.at").arg(Commons.I18n.formatNumber(ago * sampleSeconds, 0)).arg(Commons.I18n.formatNumber(s.percent, 0))
             : strings.t("cpu.caption")
  }

  function storageCaption() {
    var hit = storageHover === "" ? null : storageItems().find(function(i) { return i.name === storageHover })
    return hit ? strings.t("storage.item").arg(hit.name).arg(diskSize(hit.value)) : ""
  }

  function scanStatus() {
    if (!storage) return ""
    if (storage.scanning) return strings.t("scanning")
    if (storage.age < 0) return strings.t("scanned.never")
    if (storage.age < 60) return strings.t("scanned.now")
    if (storage.age < 3600) return strings.t("scanned.minutes").arg(Commons.I18n.formatNumber(Math.floor(storage.age / 60), 0))
    return strings.t("scanned.hours").arg(Commons.I18n.formatNumber(Math.floor(storage.age / 3600), 0))
  }

  function sendOpen() { if (sampler.running) sampler.write(popupOpen ? "open\n" : "close\n") }
  onPopupOpenChanged: sendOpen()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // Always on, so the graph has a past when the card opens. Closed, it only
  // reads CPU counters: about 10 ms of work every 3 s.
  Process {
    id: sampler
    running: true
    stdinEnabled: true
    command: ["python3", root.helper, "stream"]
    stdout: SplitParser { onRead: function(line) { root.parse(line) } }
    onStarted: root.sendOpen()
    onExited: retry.start()
  }
  Timer { id: retry; interval: 10000; onTriggered: sampler.running = true }

  Process { id: scanProc; command: ["python3", root.helper, "scan"] }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰄨"
    tooltipText: strings.t("tooltip")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        scanProc.startDetached()
        root.popupOpen = true
      } else {
        root.popupOpen = !root.popupOpen
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.ink
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  component Heading: Item {
    property alias title: titleText.text
    property alias caption: captionText.text
    property alias value: valueText.text
    property bool high: false
    width: parent.width
    implicitHeight: valueText.implicitHeight
    Label {
      id: titleText
      anchors.left: parent.left
      anchors.baseline: valueText.baseline
      font.pixelSize: Style.font.body
      font.bold: true
    }
    Label {
      id: captionText
      anchors.left: titleText.right
      anchors.right: valueText.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.baseline: valueText.baseline
      elide: Text.ElideMiddle
      opacity: 0.55
      font.pixelSize: Style.font.caption
    }
    Label {
      id: valueText
      anchors.right: parent.right
      color: parent.high ? Commons.Color.urgent : root.ink
      font.family: "Doto"
      font.pixelSize: Style.font.body * 1.3
    }
  }

  // Names and values beside a dot grid; hovering one moves the accent to it.
  component Legend: Column {
    id: legend
    property var rows: []
    property string focused: ""
    property var format
    property var shade: null // swatch color by index, for rows that aren't focused
    signal hovered(string name)

    Repeater {
      model: legend.rows
      Item {
        id: entry
        required property var modelData
        required property int index
        readonly property bool on: modelData.name === legend.focused
        width: legend.width
        height: Style.space(84) / 5
        HoverHandler { onHoveredChanged: legend.hovered(hovered ? entry.modelData.name : "") }
        Rectangle {
          id: swatch
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(6)
          height: width
          radius: width / 2
          color: entry.on ? Commons.Color.accent : legend.shade ? legend.shade(entry.index) : Qt.alpha(root.ink, 0.25)
        }
        Label {
          anchors.left: swatch.right
          anchors.right: amount.left
          anchors.leftMargin: Style.space(8)
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          text: entry.modelData.name
          elide: Text.ElideMiddle
          opacity: entry.on ? 1 : 0.8
        }
        Label {
          id: amount
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          text: legend.format(entry.modelData.value)
          opacity: entry.on ? 1 : 0.6
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(500))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      Heading {
        readonly property real now: root.history.length > 0 ? root.history[root.history.length - 1].percent : 0
        title: strings.t("cpu")
        caption: root.cpuCaption()
        value: strings.t("cpu.now").arg(Commons.I18n.formatNumber(now, 0))
        high: now >= 85
      }
      Row {
        width: parent.width
        spacing: Style.space(18)
        DotGrid {
          id: cpuGrid
          columns: root.samples
          shade: root.cpuShade
          revision: [root.history, root.cpuFocus, root.ink, Commons.Color.accent]
        }
        Legend {
          width: parent.width - cpuGrid.width - parent.spacing
          rows: root.cpuRows
          focused: root.cpuFocus
          format: root.percent
          onHovered: function(name) { root.cpuHover = name }
        }
      }

      Item { width: 1; height: Style.space(4) }

      Heading {
        title: strings.t("ram")
        caption: root.ram ? strings.t("ram.caption").arg(root.ramSize(root.ram.total / (ramGrid.columns * ramGrid.rows))) : ""
        value: root.ram ? strings.t("of").arg(root.ramSize(root.ram.used)).arg(root.ramSize(root.ram.total)) : ""
        high: root.ram !== null && root.ram.used >= 0.85 * root.ram.total
      }
      Row {
        width: parent.width
        spacing: Style.space(18)
        DotGrid {
          id: ramGrid
          shade: root.ramShade
          revision: [root.ram, root.ramFocus, root.ink, Commons.Color.accent]
        }
        Legend {
          width: parent.width - ramGrid.width - parent.spacing
          rows: root.ram ? root.ram.rows : []
          focused: root.ramFocus
          format: root.ramSize
          shade: root.rankShade
          onHovered: function(name) { root.ramRowHover = name }
        }
      }

      Item { width: 1; height: Style.space(4) }

      Heading {
        title: strings.t("storage")
        caption: root.storageCaption()
        value: root.storage ? strings.t("of").arg(root.diskSize(root.storage.used)).arg(root.diskSize(root.storage.total)) : ""
        high: root.storage !== null && root.storage.used >= 0.9 * root.storage.total
      }
      Item {
        id: map
        width: parent.width
        height: Style.space(150)
        visible: root.storage !== null && root.storage.rows.length > 0

        Repeater {
          model: root.storageTiles(map.width, map.height)
          Rectangle {
            id: tile
            required property var modelData
            readonly property var item: modelData.item
            readonly property bool on: item.name === root.storageFocus
            readonly property real gap: Style.space(2)
            x: modelData.x
            y: modelData.y
            width: Math.max(1, modelData.w - gap)
            height: Math.max(1, modelData.h - gap)
            radius: Style.space(3)
            color: on ? Commons.Color.accent : Qt.alpha(root.ink, item.kind === "folder" ? 0.18 : item.kind === "other" ? 0.09 : 0)
            border.width: item.kind === "free" && !on ? 1 : 0
            border.color: Qt.alpha(root.ink, 0.25)
            HoverHandler {
              onHoveredChanged: {
                if (hovered) root.storageHover = tile.item.name
                else if (root.storageHover === tile.item.name) root.storageHover = ""
              }
            }
            Column {
              x: Style.space(6)
              y: Style.space(4)
              width: parent.width - Style.space(10)
              visible: tile.width >= Style.space(44) && tile.height >= implicitHeight + Style.space(6)
              Label {
                width: parent.width
                text: tile.item.name.replace(/^~\//, "") // hovering shows the full path
                elide: Text.ElideMiddle
                color: tile.on ? "white" : root.ink
              }
              Label {
                width: parent.width
                text: root.diskSize(tile.item.value)
                elide: Text.ElideRight
                color: tile.on ? "white" : root.ink
                opacity: tile.on ? 0.9 : 0.6
                font.pixelSize: Style.font.caption
              }
            }
          }
        }
      }

      Label {
        width: parent.width
        elide: Text.ElideRight
        text: root.scanStatus()
        opacity: 0.5
        font.pixelSize: Style.font.caption
      }
    }
  }
}
