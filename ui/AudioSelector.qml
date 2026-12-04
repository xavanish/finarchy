import QtQuick
import QtQuick.Controls as Controls

SubtitleSelector {
  id: root
  objectName: "finarchyAudioSelector"
  model: tracks || []
  displayText: qsTr("Audio: %1").arg(currentText || (model.length ? qsTr("Default") : qsTr("No selectable tracks")))
  delegate: Controls.ItemDelegate {
    required property var modelData
    required property int index
    highlighted: root.highlightedIndex === index
    enabled: modelData.available !== false
    width: root.width
    contentItem: DetailText { text: modelData.label; wrapMode: Text.WordWrap }
  }
}
