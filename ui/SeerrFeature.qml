import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "theme" as Commons

FocusScope {
  id: feature
  objectName: "seerrFeature"
  required property var view
  required property var card
  required property string artSource
  readonly property var panel: view.panel
  readonly property bool compact: view.compact
  readonly property int inset: Math.min(Style.space(52), Math.round(width * 0.045))
  readonly property bool canPlay: ["Available","Partially available"].includes(card.status)
  readonly property bool paging: !view.selected && view.featured.length > 1
  function timeLeft(seconds) {
    var mins = Math.ceil(seconds / 60)
    if (mins < 60) return qsTr("About %1 min left").arg(mins)
    return qsTr("About %1 h %2 min left").arg(Math.floor(mins/60)).arg(mins%60)
  }
  height: Math.max(copy.implicitHeight + Style.space(42),
                   Math.min(Style.space(470), Math.max(Style.space(238), view.height * 0.40), width * 0.5))
  clip: true

  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "#101119" }
      GradientStop { position: 1; color: Qt.tint("#192639", Qt.alpha(Commons.Color.accent,0.28)) }
    }
  }
  Image {
    id: backdrop
    objectName: "seerrBackdrop"
    anchors.fill: parent
    source: feature.artSource
    sourceSize: Qt.size(1280,720)
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    opacity: status === Image.Ready ? 1 : 0
    Behavior on opacity { NumberAnimation { duration:Style.duration(200); easing.type:Easing.Bezier; easing.bezierCurve: Style.easeOut } }
  }
  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "#fb0b0c13" }
      GradientStop { position: 0.48; color: "#ce0b0c13" }
      GradientStop { position: 0.79; color: feature.compact ? "#be0b0c13" : "#360b0c13" }
      GradientStop { position: 1; color: feature.compact ? "#990b0c13" : "#100b0c13" }
    }
  }
  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0.55; color: "transparent" }
      GradientStop { position: 1; color: "#980b0c13" }
    }
  }
  component Action: Button {
    bordered: true
    foreground: "white"
    background: "#ad20212a"
    focusable: true
    enabled: !feature.panel.busy
    opacity: enabled ? 1 : 0.5
    verticalPadding: Style.space(7)
  }
  component Primary: Action {
    background: Commons.Color.accent
    color: hot || activeFocus ? Qt.lighter(Commons.Color.accent,1.12) : Commons.Color.accent
    foreground: Commons.Color.settings.actionText
  }
  Column {
    id: copy
    anchors.left: parent.left
    anchors.leftMargin: feature.inset
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width - 2*feature.inset
    spacing: Style.space(10)
    RowLayout {
      width: parent.width
      spacing: Style.space(9)
      Rectangle { width: Style.space(24); height: Style.space(3); color: Commons.Color.accent }
      DetailText {
        Layout.fillWidth:true
        text: feature.view.selected ? qsTr("TITLE DETAILS") : feature.view.discover ? qsTr("FEATURED") : qsTr("SEERR")
        font.bold: true
        font.letterSpacing: Style.space(2)
        font.pixelSize: Style.space(12)
        color: "white"
      }
      Action {
        objectName: "seerrBackToRow"
        visible: !!feature.view.selected
        text: qsTr("‹ Back")
        onClicked: feature.view.back()
      }
      Action {
        text: "‹"
        visible: feature.paging
        Accessible.name:qsTr("Previous title")
        onClicked:feature.view.move(-1)
      }
      DetailText {
        visible: feature.paging
        text: (feature.view.index+1)+" / "+feature.view.featured.length
        color: "white"
      }
      Action {
        objectName: "seerrNextFeatured"
        text: "›"
        visible: feature.paging
        Accessible.name:qsTr("Next title")
        onClicked:feature.view.move(1)
      }
    }
    DetailText {
      objectName: "seerrFeaturedTitle"
      width: feature.compact ? parent.width : parent.width * 0.71
      text: feature.card.title || ""
      color: "white"
      font.weight: Font.ExtraBold
      font.pixelSize: Math.floor(Math.min(Style.space(54),Math.max(Style.space(24),feature.width*0.044)))
      maximumLineCount: 2
      elide: Text.ElideRight
    }
    Flow {
      width: parent.width
      spacing: Style.space(10)
      DetailText {
        height: Style.space(24)
        verticalAlignment: Text.AlignVCenter
        color: "#ececf5"
        text: [feature.card.kind === "tv" ? qsTr("Series") : qsTr("Movie"),feature.card.date,
               feature.card.rating ? "★ "+feature.card.rating+" / 10" : ""].filter(Boolean).join("   ·   ")
      }
      SeerrBadge { label: feature.card.status || "" }
    }
    DetailText {
      visible: !!feature.card.rid
      width: parent.width
      text: ["#"+(feature.card.rid || ""),feature.card.owner,feature.card.overview].filter(Boolean).join("   ·   ")
      color: "white"
      font.bold: true
      maximumLineCount: 2
      elide: Text.ElideRight
    }
    Column {
      width: Math.min(parent.width, Style.space(490))
      visible: !!feature.card.transfers
      spacing: Style.space(7)
      DetailText {
        objectName: "seerrTransferSummary"
        width: parent.width
        color: "white"
        text: [Number.isInteger(feature.card.percent) ? qsTr("Transfer progress: %1%").arg(feature.card.percent) : qsTr("Progress unavailable"),
               feature.card.transfers > 1 ? qsTr("%1 transfers").arg(feature.card.transfers) : "",
               feature.card.eta ? feature.timeLeft(feature.card.eta) : ""].filter(Boolean).join("  ·  ")
      }
      Rectangle {
        width: parent.width
        height: Style.space(6)
        radius: height/2
        color: "#55ffffff"
        visible: Number.isInteger(feature.card.percent)
        Rectangle {
          objectName: "seerrTransferProgress"
          width: parent.width * (feature.card.percent || 0) / 100
          height: parent.height
          radius: height/2
          color: Commons.Color.accent
        }
      }
    }
    DetailText {
      width: feature.compact ? parent.width : Math.min(Style.space(710),parent.width * 0.61)
      visible: !!text
      color: "#e1e3ee"
      text: feature.card.synopsis || ""
      font.pixelSize: Style.space(feature.compact ? 14 : 16)
      lineHeight: 1.14
      maximumLineCount: feature.view.selected ? 24 : 3
      elide: Text.ElideRight
    }
    Flow {
      width: parent.width
      spacing: Style.space(9)
      Primary {
        objectName: "seerrPlay"
        visible: feature.canPlay
        text: qsTr("▶  Play now")
        onClicked: feature.panel.playAvailable(feature.card)
      }
      Primary {
        objectName: "seerrRequest"
        visible: !!feature.card.canRequest
        text: feature.card.kind === "tv" ? qsTr("Request seasons…") : qsTr("Request movie…")
        onClicked: feature.panel.send({op:"select",kind:feature.card.kind,mid:feature.card.mid})
      }
      Primary {
        objectName: "seerrApprove"
        visible: !!feature.card.canManage
        text: qsTr("Approve…")
        onClicked: feature.panel.review = Object.assign({action:"approve"},feature.card)
      }
      Action {
        visible: !!feature.card.canManage
        text: qsTr("Decline…")
        onClicked: feature.panel.review = Object.assign({action:"decline"},feature.card)
      }
      Action {
        objectName:"seerrWatchlist"
        visible:!!feature.card.mid && !feature.card.rid && (!feature.card.unavailable || saved)
        readonly property bool saved:feature.panel.saved("watchlist",feature.card)
        text:saved ? qsTr("Remove from watchlist") : qsTr("+ Watchlist")
        onClicked:feature.panel.toggleTitle("watchlist",feature.card)
      }
      Action {
        objectName:"seerrFavorite"
        visible:!!feature.card.mid && !feature.card.rid && (!feature.card.unavailable || saved)
        readonly property bool saved:feature.panel.saved("favorites",feature.card)
        text:saved ? qsTr("★ Favorited") : qsTr("☆ Favorite")
        onClicked:feature.panel.toggleTitle("favorites",feature.card)
      }
      Action {
        visible: !feature.view.selected
        text: qsTr("Details")
        onClicked: feature.view.selectCard(feature.card)
      }
    }
  }
}
