import QtQuick
import qs.Commons
import "theme" as Commons

Row {
  id: root
  property string label: ""
  property string value: ""
  spacing: Style.space(12)
  visible: value !== ""
  DetailText {
    width: Math.min(Style.space(105), root.width * 0.25)
    text: root.label
    color: Commons.Color.muted
  }
  DetailText {
    width: Math.max(0, root.width - parent.children[0].width - parent.spacing)
    text: root.value
  }
}
