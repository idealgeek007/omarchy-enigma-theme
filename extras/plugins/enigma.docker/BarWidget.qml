import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "enigma.docker"
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  // Hidden until the pointer is anywhere over the bar (per-widget setting
  // "hideUntilHover", on by default). The HoverHandler sits on the bar
  // window's root item, so hovering any part of the bar reveals it.
  readonly property bool hideUntilHover: setting("hideUntilHover", true) === true
  readonly property bool revealed: !hideUntilHover || barHover.hovered || popupOpen || attentionCount > 0
  property bool shown: revealed
  onRevealedChanged: {
    if (revealed) { hideDelay.stop(); shown = true }
    else hideDelay.restart()
  }
  Timer { id: hideDelay; interval: 400; onTriggered: root.shown = root.revealed }

  HoverHandler {
    id: barHover
    parent: root.Window.window ? root.Window.window.contentItem : root
  }

  opacity: shown ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.OutCubic } }
  Behavior on implicitWidth { NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.OutCubic } }


  readonly property int maxRows: 12

  // { id, name, running, attention, status }, running first.
  property var containers: []
  property bool reachable: true
  property bool popupOpen: false
  // Container id with a start or stop in flight.
  property string busyId: ""

  readonly property int runningCount: containers.filter(function(c) { return c.running }).length
  readonly property int attentionCount: containers.filter(function(c) { return c.attention }).length

  function close() { popupOpen = false }

  function refresh() {
    if (!psProc.running) psProc.running = true
  }

  function parse(raw) {
    var lines = String(raw || "").split("\n")
    var list = []
    for (var i = 0; i < lines.length && i < 500; i++) {
      var f = lines[i].split("\t")
      if (f.length < 4) continue
      var id = f[0]
      var name = f[1]
      var stateName = f[2]
      if (!/^[0-9a-f]{12,64}$/.test(id) || !/^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(name)) continue
      var status = f.slice(3).join(" ").slice(0, 80)
      list.push({
        id: id,
        name: name,
        running: stateName === "running",
        attention: stateName === "restarting" || /\(unhealthy\)/.test(status),
        status: status
      })
    }
    list.sort(function(a, b) {
      if (a.running !== b.running) return a.running ? -1 : 1
      return a.name < b.name ? -1 : (a.name > b.name ? 1 : 0)
    })
    containers = list
  }

  function toggle(container) {
    if (actionProc.running || !/^[0-9a-f]{12,64}$/.test(container.id)) return
    busyId = container.id
    actionProc.command = ["docker", container.running ? "stop" : "start", container.id]
    actionProc.running = true
  }

  onPopupOpenChanged: if (popupOpen) refresh()
  Component.onCompleted: {
    refresh()
    eventsProc.running = true
  }

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: psProc
    command: ["docker", "ps", "-a", "--no-trunc", "--format", "{{.ID}}\t{{.Names}}\t{{.State}}\t{{.Status}}"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parse(text)
    }
    onExited: function(exitCode) {
      root.reachable = exitCode === 0
      if (exitCode !== 0) root.containers = []
    }
  }

  Process {
    id: actionProc
    onExited: {
      root.busyId = ""
      root.refresh()
    }
  }

  // Docker pushes container lifecycle events, so the widget refreshes when
  // something changes instead of polling. Bursts are coalesced.
  Process {
    id: eventsProc
    command: ["docker", "events", "--filter", "type=container",
              "--filter", "event=create", "--filter", "event=start", "--filter", "event=stop",
              "--filter", "event=die", "--filter", "event=destroy", "--filter", "event=restart",
              "--filter", "event=pause", "--filter", "event=unpause", "--filter", "event=rename",
              "--filter", "event=health_status", "--format", "{{.Action}}"]
    stdout: SplitParser {
      onRead: debounce.restart()
    }
    // The daemon stopped or isn't up yet: check again in a while.
    onExited: {
      root.refresh()
      reconnect.start()
    }
  }

  Timer {
    id: debounce
    interval: 400
    onTriggered: root.refresh()
  }

  Timer {
    id: reconnect
    interval: 30000
    onTriggered: {
      root.refresh()
      if (!eventsProc.running) eventsProc.running = true
    }
  }

  WidgetButton {
    id: button
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    visible: root.opacity > 0
    bar: root.bar
    active: root.attentionCount > 0
    opacity: root.reachable && root.runningCount > 0 ? 1 : 0.5
    text: root.reachable ? "󰡨 " + Commons.I18n.formatNumber(root.runningCount) : "󰡨"
    tooltipText: !root.reachable
      ? strings.t("tooltip.down")
      : root.attentionCount > 0
        ? strings.tn("tooltip.unhealthy", root.attentionCount).arg(Commons.I18n.formatNumber(root.attentionCount))
        : strings.tn("tooltip", root.runningCount).arg(Commons.I18n.formatNumber(root.runningCount))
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
    contentWidth: popup.fittedContentWidth(Style.space(340))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(8)

      Text {
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        textFormat: Text.PlainText
        visible: !root.reachable || root.containers.length === 0
        text: root.reachable ? strings.t("empty") : strings.t("down")
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.containers.slice(0, root.maxRows)

        Item {
          required property var modelData
          width: column.width
          implicitHeight: Math.max(info.implicitHeight, action.implicitHeight)

          Text {
            id: dot
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "󰧞"
            color: modelData.attention ? Commons.Color.urgent
              : modelData.running ? Commons.Color.accent : Commons.Color.popups.text
            opacity: modelData.running || modelData.attention ? 1 : 0.4
            font.family: Style.font.family
            font.pixelSize: Style.font.icon
          }

          Column {
            id: info
            anchors.left: dot.right
            anchors.leftMargin: Style.space(6)
            anchors.right: action.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: modelData.name
              elide: Text.ElideRight
              color: Commons.Color.popups.text
              font.family: Style.font.family
              font.pixelSize: Style.font.body
              font.bold: true
            }

            Text {
              textFormat: Text.PlainText
              width: parent.width
              text: modelData.status
              elide: Text.ElideRight
              color: modelData.attention ? Commons.Color.urgent : Commons.Color.popups.text
              opacity: modelData.attention ? 1 : 0.6
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
            }
          }

          Button {
            id: action
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            iconText: root.busyId === modelData.id ? "󰜉" : (modelData.running ? "󰓛" : "󰐊")
            iconSpinning: root.busyId === modelData.id
            tooltipText: modelData.running ? strings.t("stop") : strings.t("start")
            foreground: Commons.Color.popups.text
            enabled: root.busyId === ""
            opacity: enabled || root.busyId === modelData.id ? 1 : 0.4
            onClicked: root.toggle(modelData)
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        visible: root.containers.length > root.maxRows
        text: strings.tn("more", root.containers.length - root.maxRows)
          .arg(Commons.I18n.formatNumber(root.containers.length - root.maxRows))
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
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
