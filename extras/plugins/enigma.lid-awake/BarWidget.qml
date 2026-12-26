import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "enigma.lid-awake"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  property bool awake: false
  property string action: "status"

  Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function runAction(a) {
    if (proc.running) return
    root.action = a
    proc.running = true
  }

  Process {
    id: proc
    command: [decodeURIComponent(String(Qt.resolvedUrl("lid-awake")).replace(/^file:\/\//, "")), root.action]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.awake = text.trim() === "on"
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.awake ? "\u{F0176}" : "\u{F06CA}"
    active: root.awake
    tooltipText: root.awake ? strings.t("tooltip.on") : strings.t("tooltip.off")
    onPressed: function(mouseButton) { root.runAction("toggle") }
  }

  Component.onCompleted: runAction("status")
}
