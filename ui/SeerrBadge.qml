import QtQuick
import qs.Commons

Rectangle {
  id: badge
  required property string label
  property real limit: Style.space(190)
  visible: !!label
  radius: height / 2
  color: "#ed121721"
  height: Style.space(24)
  width: Math.min(limit, Math.ceil(measure.advanceWidth) + Style.space(22))
  TextMetrics { id: measure; text: badge.label; font: caption.font }
  DetailText {
    id: caption
    anchors.centerIn: parent
    width: Math.max(0, parent.width - Style.space(14))
    horizontalAlignment: Text.AlignHCenter
    text: badge.label
    font.bold: true
    font.pixelSize: Style.space(11)
    maximumLineCount: 1
    elide: Text.ElideRight
    color: {
      switch (badge.label) {
      case "Available": return "#72efb1"
      case "Partially available": return "#9be9dd"
      case "Approved": case "Downloading": case "Processing": return "#8dccff"
      case "Awaiting import": return "#9be9dd"
      case "Pending": case "Paused": case "Queued": return "#ffce75"
      case "Declined": case "Blocked": case "Failed": case "Needs attention": case "Deleted": return "#ff9f9f"
      default: return "#e8eaf3"
      }
    }
  }
}
