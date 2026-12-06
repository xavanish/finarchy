import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

ServerDialog {
  id: root
  objectName: "finarchyHttpPrompt"
  property string address: ""
  signal confirmed()
  signal declined()

  title: qsTr("Continue without encryption?")
  modal: true
  closePolicy: Controls.Popup.CloseOnEscape
  width: Math.min(Style.space(480), parent ? parent.width - Style.space(24) : Style.space(480))

  contentItem: Column {
    spacing: Style.space(10)
    DetailText {
      width: root.availableWidth
      color: root.textColor
      text: qsTr("Finarchy will connect to %1 using unencrypted HTTP. Anyone on the network could read your Jellyfin password and session.").arg(root.address)
    }
    DetailText {
      width: root.availableWidth
      color: root.mutedColor
      text: qsTr("Continue only for a private server you trust. HTTPS is recommended.")
    }
  }

  footer: Item {
    implicitHeight: actions.implicitHeight + Style.space(16)
    Row {
      id: actions
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(8)
      Controls.Button {
        objectName: "finarchyHttpDecline"
        text: qsTr("No")
        onClicked: { root.close(); root.declined() }
      }
      Controls.Button {
        objectName: "finarchyHttpAccept"
        text: qsTr("Yes")
        onClicked: { root.close(); root.confirmed() }
      }
    }
  }
}
