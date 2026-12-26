import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// Third-party bar widgets aren't handed the notifications service, so read
// the state file it writes and toggle through its IPC instead.
BarIndicator {
  id: root

  property bool dnd: false

  // Pinned: always reported active so it sits in the always-visible block.
  // The real mute state shows through dimming and the tooltip instead.
  active: true
  dimmed: !dnd
  activeText: "󰂛"
  inactiveText: "󰂛"
  activeTooltipText: dnd ? I18n.t("bar.allowNotifications") : I18n.t("bar.silenceNotifications")
  inactiveTooltipText: activeTooltipText

  function parse(text) {
    try { root.dnd = JSON.parse(String(text || "{}")).dnd === true } catch (e) { root.dnd = false }
  }

  FileView {
    id: quietFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/quiet.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.parse(text())
    onLoadFailed: root.dnd = false
    onFileChanged: reload()
  }

  // The service saves quiet.json by writing a new file and renaming it over
  // the old one, which drops the file watch after the first change, so a
  // toggle from anywhere else (keybind, notification center, IPC) never
  // reached the bar. Re-read the 14-byte file every second instead.
  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: quietFile.reload()
  }

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { quietFile.reload() }
  }

  Process {
    id: toggleProc
    command: ["omarchy-shell", "notifications", "toggleDnd"]
    onExited: quietFile.reload()
  }

  onPressed: function() { if (!toggleProc.running) toggleProc.running = true }
}
