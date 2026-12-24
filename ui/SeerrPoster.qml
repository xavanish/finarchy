import QtQuick
import qs.Commons
import "theme" as Commons

Item {
  id: tile
  required property var card
  required property string artSource
  required property bool selected
  property bool showRequestable: false
  signal activated()
  objectName: "seerrPoster_" + card.kind + "_" + card.mid
  readonly property bool highlighted: activeFocus || mouse.containsMouse
  height: poster.height + Style.space(56)
  activeFocusOnTab: true
  Accessible.role: Accessible.Button
  Accessible.name: [card.title,card.year,card.status,Number.isInteger(card.percent) ? card.percent+"%" : ""].filter(Boolean).join(", ")
  Accessible.onPressAction: activated()
  Keys.onReturnPressed: activated()
  Keys.onEnterPressed: activated()
  Keys.onSpacePressed: activated()
  Rectangle {
    id: poster
    width: parent.width
    height: Math.ceil(width * 1.5)
    radius: Style.space(8)
    gradient: Gradient {
      GradientStop { position: 0; color: Qt.tint("#182332",Qt.alpha(Commons.Color.accent,0.22)) }
      GradientStop { position: 1; color: "#101119" }
    }
    Column {
      visible: art.status !== Image.Ready
      width: parent.width * 0.82
      anchors.centerIn: parent
      spacing: Style.space(10)
      DetailText {
        width: parent.width
        text: tile.card.title || ""
        color: "white"
        font.bold: true
        font.pixelSize: Style.space(18)
        horizontalAlignment: Text.AlignHCenter
        maximumLineCount: 4
        elide: Text.ElideRight
      }
      Rectangle { width: Style.space(28); height: Style.space(2); anchors.horizontalCenter: parent.horizontalCenter; color: Commons.Color.accent }
    }
    Image {
      id: art
      objectName: "seerrPosterArtwork"
      anchors.fill: parent
      source: tile.artSource
      sourceSize.width: 342
      sourceSize.height: 513
      fillMode: Image.PreserveAspectCrop
      clip: true
      asynchronous: true
      opacity: status === Image.Ready ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: Style.duration(170); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut } }
    }
    SeerrBadge {
      objectName: "seerrPosterBadge"
      anchors { left:parent.left; bottom:parent.bottom; margins:Style.space(7) }
      limit: parent.width - Style.space(14)
      label: tile.card.status || (tile.showRequestable && tile.card.canRequest ? qsTr("Requestable") : "")
    }
    Rectangle {
      visible: Number.isInteger(tile.card.percent)
      anchors.bottom: parent.bottom
      width: parent.width
      height: Style.space(4)
      color: "#99000000"
      Rectangle { width: parent.width * (tile.card.percent || 0)/100; height: parent.height; color: Commons.Color.accent }
    }
    Rectangle {
      anchors.fill: parent
      color: "transparent"
      border.color: Commons.Color.accent
      border.width: tile.highlighted ? Style.space(3) : tile.selected ? Style.space(2) : 0
    }
  }
  DetailText {
    id: name
    y: poster.height + Style.space(7)
    width: parent.width
    text: tile.card.title || ""
    font.bold: true
    maximumLineCount: 1
    elide: Text.ElideRight
    color: tile.highlighted ? Commons.Color.settings.action : Commons.Color.foreground
  }
  DetailText {
    y: name.y + name.height + Style.space(3)
    width: parent.width
    text: tile.card.rid ? [Number.isInteger(tile.card.percent) ? tile.card.percent+"%" : "", "#"+tile.card.rid,tile.card.owner,tile.card.overview].filter(Boolean).join(" · ")
         : [tile.card.kind === "tv" ? qsTr("Series") : qsTr("Movie"),tile.card.year,tile.card.rating ? "★ "+tile.card.rating : ""].filter(Boolean).join(" · ")
    maximumLineCount: 1
    font.pixelSize: Style.space(12)
    color: Commons.Color.muted
    elide: Text.ElideRight
  }
  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: tile.activated()
  }
}
