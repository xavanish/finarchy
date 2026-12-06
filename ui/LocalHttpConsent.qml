import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

Column {
  id: root
  required property string address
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
  }
  DetailText {
    width: parent.width
    visible: optIn.checked || (!root.usesHttp && !root.normalizedAddress.startsWith("https://"))
    color: optIn.checked ? root.warningColor : root.mutedColor
    text: optIn.checked
      ? qsTr("HTTP does not protect your Jellyfin password or session on the network. Only enable this for a private IP you trust. HTTPS is recommended.")
      : qsTr("For a private HTTP server, enter the full address, such as http://192.168.1.10:8096.")
  }
}
