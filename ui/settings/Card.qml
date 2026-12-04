import QtQuick
import qs.Commons
import "../theme" as Commons

Rectangle {
  id: root
  default property alias contents: column.data
  property real padding: Style.space(24)
  property real spacing: Style.space(16)
  property bool inset: false
  implicitHeight: column.implicitHeight + padding * 2
  radius: Style.space(12)
  color: inset ? Commons.Color.settings.inset : Commons.Color.settings.surface
  border.color: Commons.Color.settings.border
  Column { id: column; x: root.padding; y: root.padding; width: Math.max(0,root.width-root.padding*2); spacing: root.spacing }
}
