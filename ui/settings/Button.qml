import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "../theme" as Commons

Controls.Button {
  id: root
  property bool bordered: false
  property bool primary: false
  property bool selected: false
  property bool leftAlign: false
  property bool focusable: true
  property real fontSize: Style.space(14)
  property int fontWeight: Font.Normal
  property string tooltipText: ""
  implicitHeight: Math.max(Style.space(40), label.implicitHeight + Style.space(20))
  implicitWidth: label.implicitWidth + Style.space(28)
  padding: Style.space(14)
  hoverEnabled: true
  focusPolicy: focusable ? Qt.StrongFocus : Qt.NoFocus
  opacity: enabled ? 1 : 0.45
  Accessible.name: text
  Controls.ToolTip.visible: hovered && tooltipText !== ""
  Controls.ToolTip.text: tooltipText.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;")
  background: Rectangle {
    radius: Style.space(8)
    color: root.primary ? Commons.Color.accent : root.selected ? Commons.Color.settings.selected : root.hovered ? Qt.alpha(Commons.Color.foreground,0.08) : root.bordered ? Qt.alpha(Commons.Color.foreground,0.04) : "transparent"
    border.width: root.activeFocus || root.bordered ? 1 : 0
    border.color: root.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground,0.12)
    Rectangle {
      visible: root.selected && root.leftAlign
      anchors { left: parent.left; leftMargin: Style.space(3); verticalCenter: parent.verticalCenter }
      width: Style.space(3); height: parent.height - Style.space(14); radius: width/2
      color: Commons.Color.settings.action
    }
  }
  contentItem: DetailText {
    id: label
    text: root.text
    font.pixelSize: root.fontSize
    font.weight: root.primary || root.selected ? Font.DemiBold : root.fontWeight
    color: root.primary ? Commons.Color.settings.actionText : root.selected ? Commons.Color.settings.selectedText : Commons.Color.foreground
    verticalAlignment: Text.AlignVCenter
    horizontalAlignment: root.leftAlign ? Text.AlignLeft : Text.AlignHCenter
    elide: Text.ElideRight
    wrapMode: root.leftAlign ? Text.WordWrap : Text.NoWrap
  }
}
