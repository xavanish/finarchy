import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Item {
  id: root
  objectName: "dashboardDeviceCard"
  required property var session
  readonly property bool watching: session.playing === true
  readonly property bool hasPosition: watching && Number.isFinite(session.positionMs) && session.positionMs >= 0
  readonly property bool hasDuration: watching && Number.isFinite(session.durationMs) && session.durationMs > 0
  readonly property bool hasProgress: hasPosition && hasDuration && session.positionMs <= session.durationMs
  readonly property bool artworkReady: artwork.status === Image.Ready
  readonly property var candidates: watching ? session.artwork || [] : []
  property int candidateIndex: 0
  onCandidatesChanged: candidateIndex = 0
  implicitHeight: parts.height

  function playbackDetails() {
    if (!watching) return ""
    if (session.method==="DirectPlay") return qsTr("Direct Play")
    if (session.method==="DirectStream") return qsTr("Direct Stream")
    if (session.method!=="Transcode") return qsTr("Playback method unavailable")
    const info=session.transcode
    const output=[qsTr("Transcoding")]
    if (!info) return output[0]
    if (info.width && info.height) output.push(info.width+"×"+info.height)
    if (info.bitrate) output.push(qsTr("%1 Mb/s").arg((info.bitrate/1000000).toFixed(2)))
    const tracks=[]
    if (typeof info.videoDirect==="boolean") tracks.push(info.videoDirect ? qsTr("Video copied") : qsTr("Video converted"))
    if (typeof info.audioDirect==="boolean") tracks.push(info.audioDirect ? qsTr("Audio copied") : qsTr("Audio converted"))
    const labels={container:qsTr("container format"),video:qsTr("video compatibility"),
      audio:qsTr("audio compatibility"),subtitles:qsTr("subtitle compatibility"),
      bitrate:qsTr("bitrate limit"),directPlay:qsTr("Direct Play failed")}
    const reasons=(info.reasons || []).map(key=>labels[key]).filter(Boolean)
    return [output.join(" · "),tracks.join(" · "),reasons.length ? qsTr("Reasons: %1").arg(reasons.join(", ")) : ""]
      .filter(Boolean).join("\n")
  }

  function time(ms) {
    var seconds = Math.floor(ms / 1000), hours = Math.floor(seconds / 3600), minutes = Math.floor(seconds / 60) % 60
    return (hours ? hours + ":" + String(minutes).padStart(2,"0") : String(minutes)) + ":" + String(seconds % 60).padStart(2,"0")
  }
  function activityLabel(value) {
    var ms = Date.parse(value || "")
    return Number.isFinite(ms) ? new Date(ms).toLocaleString(Qt.locale(),Locale.ShortFormat) : String(value || "")
  }

  Rectangle { anchors.fill: parent; radius: Style.space(10); color: Commons.Color.settings.surface }
  Column {
    id: parts
    width: parent.width
    Item {
      width: parent.width
      height: Math.max(Style.space(156), info.height + Style.space(28))
      clip: true
      Rectangle { anchors.fill: parent; color: Commons.Color.settings.selected }
      Image {
        id: artwork
        objectName: "dashboardDeviceArtwork"
        anchors.fill: parent
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(640,360)
        source: root.candidates[root.candidateIndex] || ""
        visible: root.artworkReady
        onStatusChanged: if (status === Image.Error && root.candidateIndex + 1 < root.candidates.length) ++root.candidateIndex
      }
      Rectangle { anchors.fill: parent; visible: root.artworkReady; color: "#be000000" }
      Column {
        id: info
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(14) }
        spacing: Style.space(12)
        Row {
          width: parent.width
          spacing: Style.space(10)
          Rectangle {
            width: Style.space(34); height: width; radius: width/2; color: Commons.Color.accent
            Rectangle {
              anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: Style.space(10) }
              width: Style.space(16); height: Style.space(11); radius: 2
              color: "transparent"; border.color: Commons.Color.settings.actionText
            }
            Rectangle {
              anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: Style.space(10) }
              width: Style.space(8); height: 1; color: Commons.Color.settings.actionText
            }
          }
          Column {
            width: Math.max(1,parent.width-Style.space(44)); spacing: Style.space(3)
            CardText { text: String(root.session.device || root.session.client || qsTr("Unknown device")); font.weight: Font.DemiBold }
            CardText {
              visible: !!text
              text: [root.session.device ? root.session.client : "",root.session.clientVersion].filter(Boolean).join(" ")
              font.pixelSize: Style.space(12)
            }
          }
        }
        Column {
          width: parent.width; spacing: Style.space(4)
          CardText {
            objectName: "dashboardDeviceState"
            text: root.watching ? (root.session.paused ? qsTr("Paused") : qsTr("Playing")) : qsTr("Not playing")
            font.pixelSize: Style.space(12); font.weight: Font.DemiBold
          }
          CardText {
            visible: root.watching && !!root.session.series
            text: String(root.session.series || "")
            font.pixelSize: Style.space(12)
          }
          CardText {
            objectName: "dashboardDeviceTitle"
            visible: root.watching
            text: (Number.isInteger(root.session.season) && Number.isInteger(root.session.episode)
              ? "S" + String(root.session.season).padStart(2,"0") + "E" + String(root.session.episode).padStart(2,"0") + " · " : "")
              + String(root.session.title || qsTr("Unknown title"))
            font.weight: Font.DemiBold
          }
          CardText {
            objectName: "dashboardDeviceTime"
            visible: root.hasPosition || root.hasDuration
            text: root.hasProgress ? qsTr("%1 / %2").arg(root.time(root.session.positionMs)).arg(root.time(root.session.durationMs))
              : root.hasPosition ? qsTr("%1 elapsed").arg(root.time(root.session.positionMs))
              : root.hasDuration ? qsTr("%1 total").arg(root.time(root.session.durationMs)) : ""
            font.pixelSize: Style.space(12)
          }
          CardText {
            visible: !root.watching && !!root.session.lastActivity
            text: qsTr("Last active: %1").arg(root.activityLabel(root.session.lastActivity))
            font.pixelSize: Style.space(12)
          }
        }
      }
    }
    Controls.ProgressBar {
      id: progress
      objectName: "dashboardDeviceProgress"
      width: parent.width
      visible: root.hasProgress
      from: 0; to: 1; value: root.hasProgress ? root.session.positionMs/root.session.durationMs : 0
      Accessible.name: qsTr("Playback position")
      implicitHeight: Style.space(4)
      background: Rectangle { color: Commons.Color.settings.inset }
      contentItem: Item {
        Rectangle {
          width: parent.width * progress.visualPosition
          height: parent.height
          color: Commons.Color.accent
        }
      }
    }
    DetailText {
      objectName: "dashboardDeviceUser"
      width: parent.width
      padding: Style.space(14)
      color: Commons.Color.settings.text
      text: String(root.session.user || qsTr("Unknown user"))
      font.weight: Font.DemiBold
      wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
    }
    DetailText {
      objectName: "dashboardDeviceMethod"
      width: parent.width
      visible: root.watching
      leftPadding: Style.space(14); rightPadding: leftPadding; bottomPadding: leftPadding
      text: root.playbackDetails()
      font.pixelSize: Style.space(13)
      color: Commons.Color.settings.subtle
      wrapMode: Text.Wrap
    }
  }
  Rectangle { anchors.fill: parent; radius: Style.space(10); color: "transparent"; border.color: Commons.Color.settings.border }

  component CardText: DetailText {
    width: parent.width
    color: root.artworkReady ? "white" : Commons.Color.settings.selectedText
    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
  }
}
