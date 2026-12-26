import QtQuick
import qs.Commons

// A dot matrix. shade(column, row) gives each dot's color, row 0 at the bottom.
// Repaints when `revision` changes.
Canvas {
  id: root
  property int columns: 40
  property int rows: 14
  property var shade: function(column, row) { return "transparent" }
  property var revision
  readonly property real pitch: Style.space(6)
  readonly property int hoverColumn: hover.hovered ? Math.max(0, Math.min(columns - 1, Math.floor(hover.point.position.x / pitch))) : -1
  readonly property int hoverRow: hover.hovered ? Math.max(0, Math.min(rows - 1, rows - 1 - Math.floor(hover.point.position.y / pitch))) : -1

  width: columns * pitch
  height: rows * pitch
  onRevisionChanged: requestPaint()
  onPitchChanged: requestPaint()

  HoverHandler { id: hover }

  onPaint: {
    var ctx = getContext("2d")
    ctx.reset()
    var d = pitch * 0.7
    for (var c = 0; c < columns; c++) {
      for (var r = 0; r < rows; r++) {
        ctx.fillStyle = shade(c, r)
        ctx.beginPath()
        ctx.ellipse(c * pitch, (rows - 1 - r) * pitch, d, d)
        ctx.fill()
      }
    }
  }
}
