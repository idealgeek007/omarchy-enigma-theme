import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Ui
import qs.Commons

Panel {
  id: root
  moduleName: "enigma.running-apps"
  ipcTarget: "enigma.running-apps"
  // Owns the IPC target so it can expose state() alongside open/close.
  manageIpc: false

  readonly property string pluginDir: Quickshell.env("HOME") + "/.config/omarchy/plugins/enigma.running-apps"

  property var apps: []
  // User processes with no window (dev servers, daemons, wrappers), heaviest
  // first. Rows after the apps in the shared keyboard cursor.
  property var background: []
  readonly property int rowCount: apps.length + background.length
  property int selectedIndex: 0
  property bool cursorActive: false

  // Kill is two-step: the first press arms it for one app, the second press
  // (within armTimeout) sends the signal. Guards against killing a shared
  // process like the terminal that hosts every terminal window.
  property int armedPid: -1

  IpcHandler {
    target: "enigma.running-apps"

    function state(): string {
      return JSON.stringify({ apps: root.apps, background: root.background })
    }
    function refresh() { root.refresh() }
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function show() { root.open() }
    function hide() { root.close() }
  }

  function refresh() {
    if (!stateProc.running) stateProc.running = true
  }

  function formatMemory(kb) {
    var mb = Number(kb) / 1024
    if (!isFinite(mb) || mb <= 0) return ""
    if (mb >= 1024) return (mb / 1024).toFixed(1) + " GB"
    return Math.round(mb) + " MB"
  }

  function prettyClass(cls) {
    var name = String(cls || "")
    var parts = name.split(".")
    name = parts[parts.length - 1] || name
    return name.charAt(0).toUpperCase() + name.slice(1)
  }

  function runDetached(command) {
    Quickshell.execDetached(command)
    refreshSoon.restart()
  }

  function focusApp(app) {
    if (!app || !app.addresses.length) return
    runDetached(["hyprctl", "dispatch", "hl.dsp.focus({ window = \"address:" + app.addresses[0] + "\" })"])
    root.close()
  }

  function closeApp(app) {
    if (!app) return
    for (var i = 0; i < app.addresses.length; i++)
      runDetached(["hyprctl", "dispatch", "hl.dsp.window.close({ window = \"address:" + app.addresses[i] + "\" })"])
  }

  // Background entries are killed with their whole process tree, so a
  // wrapper script does not leave its children running.
  function killApp(app, tree) {
    if (!app) return
    if (armedPid !== app.pid) {
      armedPid = app.pid
      armTimeout.restart()
      return
    }
    armedPid = -1
    runDetached(tree
      ? [pluginDir + "/apps-kill", "--tree", String(app.pid)]
      : [pluginDir + "/apps-kill", String(app.pid)])
  }

  function isBackgroundRow(index) { return index >= apps.length }
  function rowAt(index) {
    return isBackgroundRow(index) ? background[index - apps.length] : apps[index]
  }

  function clampCursor() {
    if (selectedIndex > rowCount - 1) selectedIndex = Math.max(0, rowCount - 1)
  }

  onRowCountChanged: clampCursor()

  onOpenedChanged: {
    if (opened) {
      refresh()
      selectedIndex = 0
      cursorActive = false
      armedPid = -1
    }
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refresh()

  Timer {
    interval: 3000
    running: root.opened
    repeat: true
    onTriggered: root.refresh()
  }

  // Windows take a moment to unmap after close/kill; re-read once they have.
  Timer {
    id: refreshSoon
    interval: 600
    onTriggered: root.refresh()
  }

  Timer {
    id: armTimeout
    interval: 3000
    onTriggered: root.armedPid = -1
  }

  Process {
    id: stateProc
    command: [root.pluginDir + "/apps-state"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        try {
          var parsed = JSON.parse(String(text || "{}"))
          root.apps = Array.isArray(parsed.apps) ? parsed.apps : []
          root.background = Array.isArray(parsed.background) ? parsed.background : []
        } catch (e) {
          root.apps = []
          root.background = []
        }
      }
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰕰"
    tooltipText: root.apps.length + (root.apps.length === 1 ? " running app" : " running apps")
    onPressed: function(b) { root.toggle() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(panelColumn.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onMoveRequested: function(dx, dy) {
        if (!root.cursorActive) { root.cursorActive = true; return }
        if (dy === 0) return
        var next = root.selectedIndex + dy
        root.selectedIndex = Math.max(0, Math.min(root.rowCount - 1, next))
      }
      onActivateRequested: {
        if (root.cursorActive && !root.isBackgroundRow(root.selectedIndex))
          root.focusApp(root.apps[root.selectedIndex])
      }
      onDeleteRequested: {
        if (root.cursorActive)
          root.killApp(root.rowAt(root.selectedIndex), root.isBackgroundRow(root.selectedIndex))
      }
      onTextKey: function(t) {
        if (t === "c" && root.cursorActive && !root.isBackgroundRow(root.selectedIndex))
          root.closeApp(root.apps[root.selectedIndex])
        else if (t === "r") root.refresh()
      }
      onCloseRequested: root.close()
      onTabRequested: function(direction) { root.switchPanel(direction) }

      ScrollView {
        id: scrollArea
        anchors.fill: parent
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ScrollBar.vertical.policy: panelColumn.implicitHeight > height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff

        Column {
          id: panelColumn
          width: scrollArea.availableWidth
          spacing: Style.space(10)

          Item {
            width: parent.width
            implicitHeight: Math.max(header.implicitHeight, hint.implicitHeight)

            PanelSectionHeader {
              id: header
              text: "RUNNING APPS · " + root.apps.length
              foreground: root.bar.foreground
              fontFamily: root.bar.fontFamily
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              textFormat: Text.PlainText
              id: hint
              text: "⏎ focus · c close · x kill"
              color: Qt.darker(root.bar.foreground, 1.6)
              font.family: root.bar.fontFamily
              font.pixelSize: Style.font.caption
              anchors.right: parent.right
              anchors.rightMargin: Style.space(6)
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Text {
            textFormat: Text.PlainText
            visible: root.apps.length === 0
            text: "No apps running"
            color: Qt.darker(root.bar.foreground, 1.4)
            font.family: root.bar.fontFamily
            font.pixelSize: Style.font.body
          }

          Repeater {
            model: root.apps

            AppRow {
              required property var modelData
              required property int index

              width: panelColumn.width
              app: modelData
              rowIndex: index
            }
          }

          PanelSeparator {
            visible: root.background.length > 0
            foreground: root.bar.foreground
          }

          PanelSectionHeader {
            visible: root.background.length > 0
            text: "BACKGROUND · " + root.background.length
            foreground: root.bar.foreground
            fontFamily: root.bar.fontFamily
          }

          Repeater {
            model: root.background

            BackgroundRow {
              required property var modelData
              required property int index

              width: panelColumn.width
              proc: modelData
              rowIndex: root.apps.length + index
            }
          }
        }
      }
    }
  }

  component AppRow: CursorSurface {
    id: row
    required property var app
    required property int rowIndex

    readonly property bool armed: root.armedPid === app.pid

    hasCursor: root.cursorActive && root.selectedIndex === rowIndex
    current: app.focused
    foreground: root.bar.foreground
    fill: Style.hoverFillFor(root.bar.foreground, Color.accent)
    currentFill: Style.selectedFillFor(root.bar.foreground, Color.accent)
    implicitHeight: Math.max(labels.implicitHeight, actions.implicitHeight) + Style.spacing.xl

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.selectedIndex = row.rowIndex
      }
      onClicked: root.focusApp(row.app)
    }

    Column {
      id: labels
      anchors.left: parent.left
      anchors.right: actions.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: root.prettyClass(row.app.class)
          + (row.app.windows > 1 ? "  ×" + row.app.windows : "")
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: "WS " + row.app.workspace
          + (root.formatMemory(row.app.memoryKb) ? " · " + root.formatMemory(row.app.memoryKb) : "")
          + " · " + row.app.title
        color: Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Row {
      id: actions
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.spacing.xs

      Button {
        text: "Close"
        tooltipText: "Close " + (row.app.windows > 1 ? "all " + row.app.windows + " windows" : "window")
        fontSize: Style.font.caption
        foreground: root.bar.foreground
        fontFamily: root.bar.fontFamily
        bordered: true
        onClicked: root.closeApp(row.app)
      }

      Button {
        text: row.armed ? "Confirm" : "Kill"
        tooltipText: "Kill process " + row.app.pid + " (SIGTERM, then SIGKILL)"
        fontSize: Style.font.caption
        foreground: row.armed ? Color.accent : root.bar.foreground
        fontFamily: root.bar.fontFamily
        bordered: true
        active: row.armed
        onClicked: root.killApp(row.app, false)
      }
    }
  }

  component BackgroundRow: CursorSurface {
    id: bgRow
    required property var proc
    required property int rowIndex

    readonly property bool armed: root.armedPid === proc.pid

    hasCursor: root.cursorActive && root.selectedIndex === rowIndex
    foreground: root.bar.foreground
    fill: Style.hoverFillFor(root.bar.foreground, Color.accent)
    implicitHeight: Math.max(bgLabels.implicitHeight, bgKill.implicitHeight) + Style.spacing.xl

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onContainsMouseChanged: if (containsMouse) {
        root.cursorActive = true
        root.selectedIndex = bgRow.rowIndex
      }
    }

    Column {
      id: bgLabels
      anchors.left: parent.left
      anchors.right: bgKill.left
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(2)

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: bgRow.proc.name
          + (bgRow.proc.processes > 1 ? "  ×" + bgRow.proc.processes : "")
        color: root.bar.foreground
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
        elide: Text.ElideRight
      }

      Text {
        textFormat: Text.PlainText
        width: parent.width
        text: root.formatMemory(bgRow.proc.memoryKb)
          + (bgRow.proc.cwd && bgRow.proc.cwd !== "~" ? " · " + bgRow.proc.cwd : "")
          + " · " + bgRow.proc.command
        color: Qt.darker(root.bar.foreground, 1.4)
        font.family: root.bar.fontFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
      }
    }

    Button {
      id: bgKill
      anchors.right: parent.right
      anchors.rightMargin: Style.space(6)
      anchors.verticalCenter: parent.verticalCenter
      text: bgRow.armed ? "Confirm" : "Kill"
      tooltipText: "Kill " + bgRow.proc.name + " and its " + bgRow.proc.processes + " process(es) (SIGTERM, then SIGKILL)"
      fontSize: Style.font.caption
      foreground: bgRow.armed ? Color.accent : root.bar.foreground
      fontFamily: root.bar.fontFamily
      bordered: true
      active: bgRow.armed
      onClicked: root.killApp(bgRow.proc, true)
    }
  }
}
