import QtQuick
import QtQuick.Controls as Controls
import QtMultimedia
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  required property var service
  readonly property string route: service?.automaticPreview ? "" : service?.previewUrl || ""
  onRouteChanged: if (route) open(); else close()
  objectName: "finarchyTrailer"
  anchors.centerIn: parent
  width: Math.min(parent.width-Style.space(16),Style.space(1080))
  height: Math.min(parent.height-Style.space(16),width*9/16+Style.space(80))
  modal: true
  focus: true
  padding: Style.space(10)
  background: Rectangle { color: "#090a0d"; radius: Style.cornerRadius }
  onClosed: {
    media.stop()
    if (route) service.closePreview()
  }
  contentItem: Item {
    VideoOutput {
      id: output
      anchors { top: parent.top; left: parent.left; right: parent.right; bottom: controls.top }
    }
    MediaPlayer {
      id: media
      objectName: "finarchyTrailerMedia"
      source: root.route
      videoOutput: output
      audioOutput: AudioOutput { volume: (root.service?.clientSettings?.defaultVolume ?? 80)/100 }
      onMediaStatusChanged: {
        if (mediaStatus===MediaPlayer.LoadedMedia && root.route) play()
        if (mediaStatus===MediaPlayer.EndOfMedia) root.close()
      }
      onErrorOccurred: if (root.route) {
        root.service.lastError=qsTr("The local trailer could not be played.")
        root.close()
      }
    }
    Row {
      id: controls
      anchors { bottom: parent.bottom; left: parent.left; right: parent.right }
      spacing: Style.space(10)
      Button {
        id: pause
        text: media.playbackState===MediaPlayer.PlayingState ? qsTr("Pause") : qsTr("Play")
        onClicked: media.playbackState===MediaPlayer.PlayingState ? media.pause() : media.play()
      }
      Controls.Slider {
        width: Math.max(0,controls.width-pause.width-done.width-2*controls.spacing)
        enabled: media.seekable
        to: media.duration
        value: media.position
        onMoved: media.setPosition(value)
      }
      Button { id: done; text: qsTr("Close"); bordered:true; onClicked: root.close() }
    }
  }
}
