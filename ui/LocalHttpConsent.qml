import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

Column {
  id: root
  required property string address
  required property color surfaceColor
  required property color textColor
  required property color mutedColor
  required property color warningColor
  property alias checked: optIn.checked
  readonly property string normalizedAddress: address.trim().toLowerCase()
  readonly property bool usesHttp: normalizedAddress.startsWith("http://")
  spacing: Style.space(4)

  Controls.CheckBox {
    id: optIn
    objectName: "finarchyAllowLocalHttp"
    text: qsTr("Allow HTTP for this address")
    enabled: root.usesHttp
    palette.windowText: root.usesHttp ? root.textColor : root.mutedColor
    indicator: Rectangle {
      implicitWidth: Style.space(16)
      implicitHeight: implicitWidth
      x: optIn.mirrored ? optIn.width - width - optIn.rightPadding : optIn.leftPadding
      y: (optIn.height - height) / 2
      radius: Style.space(2)
      color: optIn.checked ? root.textColor : "transparent"
      border.color: optIn.visualFocus ? root.textColor : root.mutedColor
      border.width: optIn.visualFocus ? 2 : 1
      DetailText {
        anchors.centerIn: parent
        visible: optIn.checked
        text: "✓"
        color: root.surfaceColor
        font.bold: true
      }
    }
  }
  DetailText {
    width: parent.width
    visible: optIn.checked || !root.normalizedAddress.startsWith("https://")
    color: optIn.checked ? root.warningColor : root.mutedColor
    text: optIn.checked
      ? qsTr("HTTP does not protect your Jellyfin password or session on the network. Only enable this for a private IP you trust. HTTPS is recommended.")
      : root.usesHttp
        ? qsTr("This server uses unencrypted HTTP. Allow it to continue.")
        : qsTr("For a private HTTP server, enter the full address, such as http://192.168.1.10:8096.")
  }
}
