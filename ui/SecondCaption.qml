import QtQuick
import qs.Commons

Rectangle {
  id: overlay
  required property var tools
  required property real positionMs
  required property bool primaryAtTop
  property real bottomInset: 0
  anchors.horizontalCenter: parent.horizontalCenter
  y: primaryAtTop ? Math.max(0,parent.height-height-bottomInset-Style.space(24)) : Style.space(24)
  width: Math.min(parent.width, label.implicitWidth + Style.space(24))
  height: label.implicitHeight + Style.space(12)
  color: "#99000000"
  visible: label.text.length > 0
  DetailText {
    id: label
    objectName: "secondCaptionText"
    anchors.centerIn: parent
    width: Math.max(0, parent.width - Style.space(24))
    text: overlay.tools.secondAt(overlay.positionMs - overlay.tools.secondDelay)
    horizontalAlignment: Text.AlignHCenter
    font.pixelSize: Style.space(overlay.tools.captionSize)
    color: "#80ffef"
    style: Text.Outline
    styleColor: "black"
  }
}
