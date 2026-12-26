import QtQuick
import QtQuick.Window
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "enigma.ports"
  implicitWidth: shown ? button.implicitWidth : 0
  implicitHeight: button.implicitHeight

  // Hidden until the pointer is anywhere over the bar (per-widget setting
  // "hideUntilHover", on by default). The HoverHandler sits on the bar
  // window's root item, so hovering any part of the bar reveals it.
  readonly property bool hideUntilHover: setting("hideUntilHover", true) === true
  readonly property bool revealed: !hideUntilHover || barHover.hovered || popupOpen || false
  property bool shown: revealed
  onRevealedChanged: {
    if (revealed) { hideDelay.stop(); shown = true }
    else hideDelay.restart()
  }
  Timer { id: hideDelay; interval: 400; onTriggered: root.shown = root.revealed }

  HoverHandler {
    id: barHover
    parent: root.Window.window ? root.Window.window.contentItem : root
    onHoveredChanged: console.log('PORTSDBG hovered', hovered)
    onParentChanged: console.log('PORTSDBG parent', parent, parent ? parent.width + 'x' + parent.height : '')
  }

  opacity: shown ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.OutCubic } }
  Behavior on implicitWidth { NumberAnimation { duration: Style.duration(root.shown ? 180 : 120); easing.type: Easing.OutCubic } }


  // Ports outside this range are system services or ephemeral tool ports.
  property int minPort: 1024
  property int maxPort: 32767
  // Process names never listed.
  property var hiddenProcesses: ["kdeconnectd"]
  readonly property int maxRows: 12

  // { port, name, pid (0 for Docker), docker }, sorted by port.
  property var ports: []
  property var processPorts: []
  property var dockerPorts: []
  property bool popupOpen: false
  // A stop needs a second click on the same row within a few seconds.
  property int armedPid: 0

  function close() { popupOpen = false; armedPid = 0 }

  function refresh() {
    if (!ssProc.running) ssProc.running = true
    if (!dockerProc.running) dockerProc.running = true
  }

  function inRange(port) {
    return port >= minPort && port <= maxPort
  }

  function merge() {
    var byPort = {}
    var all = processPorts.concat(dockerPorts)
    for (var i = 0; i < all.length; i++) {
      if (!byPort[all[i].port]) byPort[all[i].port] = all[i]
    }
    var list = Object.keys(byPort).map(function(k) { return byPort[k] })
    list.sort(function(a, b) { return a.port - b.port })
    ports = list
  }

  // ss -ltnpH prints process info only for the user's own processes, which
  // are the ones worth listing (and the only ones a stop could touch).
  function parseSs(raw) {
    var lines = String(raw || "").split("\n")
    var list = []
    var seen = {}
    for (var i = 0; i < lines.length && i < 500; i++) {
      var m = /^LISTEN\s+\d+\s+\d+\s+\S+:(\d+)\s+\S+\s+users:\(\("(.{1,64}?)",pid=(\d+),/.exec(lines[i].trim())
      if (!m) continue
      var port = Number(m[1])
      var pid = Number(m[3])
      if (!inRange(port) || seen[port] || pid <= 1) continue
      if (hiddenProcesses.indexOf(m[2]) !== -1) continue
      seen[port] = true
      list.push({ port: port, name: m[2], pid: pid, docker: false })
    }
    processPorts = list
    merge()
  }

  // Docker publishes ports through its own NAT rules, so they don't show in ss.
  function parseDocker(raw) {
    var lines = String(raw || "").split("\n")
    var list = []
    var seen = {}
    for (var i = 0; i < lines.length && i < 500; i++) {
      var f = lines[i].split("\t")
      if (f.length < 2 || !/^[A-Za-z0-9][A-Za-z0-9_.-]{0,127}$/.test(f[0])) continue
      var re = /:(\d+)->\d+\/tcp/g
      var m
      while ((m = re.exec(f[1])) !== null) {
        var port = Number(m[1])
        if (!inRange(port) || seen[port]) continue
        seen[port] = true
        list.push({ port: port, name: f[0], pid: 0, docker: true })
      }
    }
    dockerPorts = list
    merge()
  }

  function open(port) {
    if (port > 0 && port < 65536) Qt.openUrlExternally("http://localhost:" + port)
  }

  function stop(entry) {
    if (entry.docker || entry.pid <= 1 || killProc.running) return
    if (armedPid !== entry.pid) {
      armedPid = entry.pid
      disarm.restart()
      return
    }
    armedPid = 0
    killProc.command = ["kill", String(entry.pid)]
    killProc.running = true
  }

  onPopupOpenChanged: if (popupOpen) refresh()
  Component.onCompleted: refresh()

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Timer {
    interval: 15000
    running: true
    repeat: true
    onTriggered: root.refresh()
  }

  Timer {
    id: disarm
    interval: 3000
    onTriggered: root.armedPid = 0
  }

  Timer {
    id: afterKill
    interval: 600
    onTriggered: root.refresh()
  }

  Process {
    id: ssProc
    command: ["ss", "-ltnpH"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseSs(text)
    }
  }

  Process {
    id: dockerProc
    command: ["docker", "ps", "--format", "{{.Names}}\t{{.Ports}}"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.parseDocker(text)
    }
  }

  Process {
    id: killProc
    onExited: afterKill.restart()
  }

  WidgetButton {
    id: button
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    visible: root.opacity > 0
    bar: root.bar
    opacity: root.ports.length > 0 ? 1 : 0.5
    text: "󰒍 " + Commons.I18n.formatNumber(root.ports.length)
    tooltipText: strings.tn("tooltip", root.ports.length).arg(Commons.I18n.formatNumber(root.ports.length))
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
    contentWidth: popup.fittedContentWidth(Style.space(320))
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
        visible: root.ports.length === 0
        text: strings.t("empty")
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Repeater {
        model: root.ports.slice(0, root.maxRows)

        Item {
          required property var modelData
          readonly property bool armed: !modelData.docker && root.armedPid === modelData.pid
          width: column.width
          implicitHeight: Math.max(portText.implicitHeight, openButton.implicitHeight)

          Text {
            id: portText
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(64)
            text: ":" + modelData.port
            color: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            textFormat: Text.PlainText
            anchors.left: portText.right
            anchors.right: buttons.left
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: armed ? strings.t("confirm")
              : modelData.docker ? strings.t("docker").arg(modelData.name) : modelData.name
            elide: Text.ElideRight
            color: armed ? Commons.Color.urgent : Commons.Color.popups.text
            opacity: armed ? 1 : 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.bodySmall
          }

          Row {
            id: buttons
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            Button {
              id: openButton
              iconText: "󰏌"
              tooltipText: strings.t("open")
              foreground: Commons.Color.popups.text
              onClicked: root.open(modelData.port)
            }

            Button {
              visible: !modelData.docker
              iconText: "󰅖"
              tooltipText: armed ? strings.t("confirm") : strings.t("stop")
              foreground: armed ? Commons.Color.urgent : Commons.Color.popups.text
              active: armed
              onClicked: root.stop(modelData)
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
