import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Rectangle {
  id: card
  objectName: "finarchyMediaCard"
  required property var entry
  property bool library: false
  property bool landscape: library
  property bool artworkActive:true
  property var service: null
  signal activated()
  readonly property var preferences: service ? service.clientSettings || ({}) : ({})
  readonly property bool showsUserIndicators: !library
    && ["Movie", "Episode", "Series", "Season"].indexOf(entry.type) !== -1
  readonly property bool showsFavoriteIndicator: !library
    && ["Movie", "Series"].indexOf(entry.type) !== -1
  readonly property real posterScale: preferences.posterSize === "Small" ? 0.85 : preferences.posterSize === "Large" ? 1.2 : 1
  width: Style.space(landscape ? 250 : 154 * posterScale)
  height: Style.space(landscape ? (library ? 180 : 198) : 284 * posterScale)
  color: hover.hovered ? Commons.Color.popups.background : "transparent"
  HoverHandler { id: hover }
  Artwork {
    id: artwork
    width: parent.width
    height: Style.space(card.landscape ? 141 : 231 * card.posterScale)
    requestedWidth:card.preferences.artQuality==="High" ? 600 : card.landscape ? 512 : Math.ceil(320*card.posterScale)
    candidates: !card.artworkActive ? [] : card.landscape && card.entry.landscapeImages && card.entry.landscapeImages.length
      ? card.entry.landscapeImages : card.entry.images || [card.entry.image || ""]
    Rectangle {
      anchors { left: parent.left; bottom: parent.bottom }
      width: parent.width * Math.min(1, Math.max(0, (card.entry.progress || 0) / 100))
      height: Style.space(4)
      color: Commons.Color.accent
    }
    Rectangle {
      objectName: "finarchyPosterWatched"
      anchors { right: parent.right; top: parent.top; margins: Style.space(5) }
      width: Style.space(26); height: width; radius: width / 2
      visible: card.showsUserIndicators && card.entry.played === true
      color: "#dd000000"
      border.color: "#bbffffff"
      Accessible.role: Accessible.StaticText
      Accessible.name: qsTr("Watched")
      Text {
        anchors.centerIn: parent
        text: "✓"; color: "white"; font.pixelSize: Style.space(18); font.bold: true
      }
    }
    Rectangle {
      objectName: "finarchyPosterFavorite"
      anchors { left: parent.left; top: parent.top; margins: Style.space(5) }
      width: Style.space(26); height: width; radius: width / 2
      visible: card.showsFavoriteIndicator && card.entry.favorite === true
      color: "#dd000000"
      border.color: "#bbffffff"
      Accessible.role: Accessible.StaticText
      Accessible.name: qsTr("Favorite")
      Text {
        anchors.centerIn: parent
        text: "♥"; color: "#ff4545"; font.pixelSize: Style.space(17)
      }
    }
  }
  Text {
    objectName: "finarchyCardTitle"
    anchors { left: parent.left; right: parent.right; top: artwork.bottom; topMargin: Style.space(7) }
    text: card.entry.type === "Episode"
      ? (card.entry.episodeCode ? card.entry.episodeCode + " · " : "") + (card.entry.name || card.entry.subtitle || card.entry.title || "")
      : card.entry.type === "Season" && card.entry.seriesName ? card.entry.seriesName : card.entry.name || card.entry.title || ""
    textFormat: Text.PlainText
    color: Commons.Color.foreground
    font.family: Style.fontFamily
    font.pixelSize: Style.space(13)
    font.bold: card.library
    elide: Text.ElideRight
  }
  Text {
    objectName: "finarchyCardSecondaryLabel"
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: Style.space(4) }
    visible: !card.library && card.preferences.showYears !== false
    text: card.entry.type === "Episode" ? card.entry.seriesName || "" : card.entry.subtitle || (card.entry.year ? String(card.entry.year) : "")
    textFormat: Text.PlainText
    color: Commons.Color.muted
    font.family: Style.fontFamily
    font.pixelSize: Style.space(11)
    elide: Text.ElideRight
  }
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: mouse => {
      if (mouse.button === Qt.RightButton) {
        if (card.service && !card.library) moreMenu.popup(mouse.x, mouse.y)
      } else card.activated()
    }
  }
  Controls.ToolButton {
    id: playButton
    objectName: "finarchyPosterPlay"
    anchors.centerIn: artwork
    width: Style.space(50)
    height: width
    z: 2
    visible: card.service !== null && !card.library && (["Season","Series"].indexOf(card.entry.type)!==-1 ||
      (card.entry.isFolder !== true && ["Movie", "Episode", "Video", "MusicVideo"].indexOf(card.entry.type) !== -1))
    hoverEnabled: true
    text: "▶"
    Accessible.name: card.entry.type === "Series" ? qsTr("Play / continue TV show") : card.entry.type === "Season" ? qsTr("Play season from first episode") : card.entry.positionTicks > 0 ? qsTr("Resume") : qsTr("Play")
    contentItem: DetailText {
      text: playButton.text
      color: playButton.hovered || playButton.visualFocus ? Commons.Color.background : "white"
      font.pixelSize: Style.space(23)
      leftPadding: Style.space(3)
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
      radius: width / 2
      color: playButton.hovered || playButton.visualFocus ? Commons.Color.accent : "#99000000"
      border.color: playButton.hovered || playButton.visualFocus ? Commons.Color.accent : "#bbffffff"
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Controls.ToolTip.visible: hovered
    Controls.ToolTip.text: Accessible.name
    Controls.ToolTip.delay: 600
    onClicked: card.service.play(card.entry, card.entry.type === "Season")
  }
  Controls.ToolButton {
    id: moreButton
    objectName: "finarchyPosterMore"
    anchors { right: artwork.right; bottom: artwork.bottom; margins: Style.space(5) }
    width: Style.space(32)
    height: Style.space(32)
    z: 2
    visible: !card.library && card.service !== null
    text: "⋮"
    Accessible.name: qsTr("More options")
    contentItem: DetailText { text: "⋮"; color: "white"; font.pixelSize: Style.space(25); horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter }
    background: Rectangle { color: parent.hovered ? "#dd000000" : "#99000000"; radius: Style.cornerRadius }
    onClicked: moreMenu.popup(moreButton.x, moreButton.y + moreButton.height)
  }
  PosterMenu { id: moreMenu; service: card.service; entry: card.entry; invoker: moreButton }
}
