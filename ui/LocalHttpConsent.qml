import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Theme

Column {
  id: root
  required property string address
  property alias checked: optIn.checked
  visible: address.trim().toLowerCase().startsWith("http://")
  spacing: Style.space(4)

  Controls.CheckBox {
    id: optIn
    objectName: "finarchyAllowLocalHttp"
    text: qsTr("Allow HTTP for this address")
    palette.windowText: Theme.Color.foreground
  }
  DetailText {
    width: parent.width
    visible: optIn.checked
    color: Theme.Color.urgent
    text: qsTr("HTTP does not protect your Jellyfin password or session on the network. Only enable this for a private IP you trust. HTTPS is recommended.")
  }
}
