import QtQuick
import qs.Commons
import "theme" as Commons
import qs.Ui

Column {
  id: root
  property string heading: ""
  property var entries: []
  property bool libraries: false
  property bool landscape: false
  property var service: null
  property bool showResume: false
  readonly property var resumeEntry: showResume && service ? entries.find(entry =>
    entry.positionTicks > 0 && !entry.isFolder && ["Movie", "Episode", "Video", "MusicVideo"].includes(entry.type)) || null : null
  readonly property string posterSize: service && service.clientSettings ? service.clientSettings.posterSize || "Normal" : "Normal"
  readonly property real posterScale: posterSize === "Small" ? 0.85 : posterSize === "Large" ? 1.2 : 1
  signal selected(var entry)
  spacing: Style.space(10)
  Row {
    width: parent.width
    spacing: Style.space(8)
    Text {
      width: Math.max(0, parent.width - Style.space(120))
      text: root.heading
      textFormat: Text.PlainText
      color: Commons.Color.foreground
      font.family: Style.fontFamily
      font.pixelSize: Style.space(19)
      font.bold: true
      elide: Text.ElideRight
    }
    Button {
      text: "‹"
      bordered: true
      onClicked: strip.contentX = Math.max(0, strip.contentX - strip.width * 0.8)
    }
    Button {
      text: "›"
      bordered: true
      onClicked: strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX + strip.width * 0.8))
    }
  }
  Rectangle {
    objectName: "finarchyResumeCard"
    visible: !!root.resumeEntry
    width: parent.width
    height: Style.space(66)
    radius: Style.space(6)
    color: Qt.alpha(Commons.Color.accent, 0.12)
    Row {
      anchors { fill: parent; margins: Style.space(10) }
      spacing: Style.space(12)
      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, parent.width - resumeButton.width - parent.spacing)
        DetailText {
          width: parent.width
          text: root.resumeEntry ? root.resumeEntry.seriesName || root.resumeEntry.name || root.resumeEntry.title : ""
          font.bold: true
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }
        DetailText {
          objectName: "finarchyResumeInfo"
          width: parent.width
          readonly property var entry: root.resumeEntry || ({})
          readonly property string timeLeft: entry.minutesLeft === 1 ? qsTr("1 minute left")
            : entry.minutesLeft > 1 ? qsTr("%1 minutes left").arg(entry.minutesLeft) : ""
          text: [entry.episodeCode || "", timeLeft].filter(Boolean).join(" · ")
          color: Commons.Color.muted
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }
      }
      Button {
        id: resumeButton
        objectName: "finarchyResumeButton"
        anchors.verticalCenter: parent.verticalCenter
        text: qsTr("▶ Resume")
        bordered: true
        enabled: !!root.resumeEntry
        onClicked: root.service.play(root.resumeEntry, false)
      }
    }
  }
  Text {
    visible: root.entries.length === 0
    text: "Nothing recently added."
    color: Commons.Color.muted
    font.family: Style.fontFamily
    font.pixelSize: Style.space(13)
  }
  ListView {
    id: strip
    width: parent.width
    height: root.entries.length ? Style.space(root.libraries ? 180 : root.landscape ? 198 : 284 * root.posterScale) : 0
    orientation: ListView.Horizontal
    spacing: Style.space(16)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: root.entries
    delegate: MediaCard {
      required property var modelData
      entry: modelData
      library: root.libraries
      landscape: root.libraries || root.landscape
      service: root.service
      onActivated: root.selected(modelData)
    }
  }
}
