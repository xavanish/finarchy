import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Controls.ComboBox {
  id: root
  objectName: "finarchySubtitleSelector"
  property var tracks: []
  property int selectedTrack: -1
  property bool prefix: true
  signal chosen(int trackIndex)
  model: [{index: -1, label: qsTr("Off")}].concat(tracks || [])
  textRole: "label"
  currentIndex: {
    for (var i = 0; i < model.length; i++) if (model[i].index === selectedTrack) return i
    return 0
  }
  displayText: (tracks || []).length === 0 ? qsTr("No subtitles available") : prefix ? qsTr("Subtitles: %1").arg(currentText) : currentText
  enabled: (tracks || []).length > 0
  palette.window: Commons.Color.popups.background
  palette.base: Commons.Color.popups.background
  palette.button: Commons.Color.popups.background
  palette.text: Commons.Color.foreground
  palette.buttonText: Commons.Color.foreground
  palette.highlight: Commons.Color.accent
  palette.highlightedText: Commons.Color.background
  background: Rectangle {
    implicitHeight: Style.space(34)
    color: Commons.Color.popups.background
    border.width: 1
    border.color: root.activeFocus ? Commons.Color.accent : Commons.Color.muted
    radius: Style.cornerRadius
    opacity: root.enabled ? 1 : 0.5
  }
  contentItem: DetailText {
    leftPadding: Style.space(8)
    rightPadding: Style.space(24)
    text: root.displayText
    elide: Text.ElideRight
    wrapMode: Text.NoWrap
    verticalAlignment: Text.AlignVCenter
  }
  delegate: Controls.ItemDelegate {
    required property var modelData
    required property int index
    highlighted: root.highlightedIndex === index
    width: root.width
    contentItem: DetailText {
      text: modelData.label
      wrapMode: Text.WordWrap
    }
  }
  onActivated: index => chosen(model[index].index)
}
