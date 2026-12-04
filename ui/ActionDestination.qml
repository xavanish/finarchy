import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

Column {
  id: root
  required property var controller
  readonly property var service: controller.service
  readonly property var entries: service.actionData.items || []
  spacing: Style.space(12)
  DetailText { width: parent.width; text: qsTr("Choose an existing destination, or create a new one.") }
  Controls.ComboBox {
    id: destination
    width: parent.width
    model: [{id:"",name:qsTr("Create new…")}].concat(root.entries)
    textRole: "name"
    contentItem: DetailText { text: destination.currentText; elide: Text.ElideRight; wrapMode: Text.NoWrap; rightPadding: Style.space(24) }
    delegate: Controls.ItemDelegate { required property var modelData; width: destination.width; contentItem: DetailText { text: modelData.name } }
  }
  Controls.TextField { id: name; width: parent.width; visible: destination.currentIndex === 0; placeholderText: qsTr("New name") }
  Button {
    text: qsTr("Add")
    bordered: true
    enabled: !root.service.actionLoading && (destination.currentIndex > 0 || name.text.trim() !== "")
    onClicked: root.controller.mutate(root.controller.mode + ".add", {targetId: destination.model[destination.currentIndex].id, name:name.text}, false, "")
  }
}
