import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

Rectangle {
  id: root
  objectName: "finarchyPipControls"
  required property var player
  signal restore()
  signal stop()
  implicitHeight: Style.space(48)
  color: "#dc101010"
  opacity: player && (player.controlsShown || hover.hovered || activeFocus) ? 1 : 0
  enabled: opacity > 0
  Behavior on opacity { NumberAnimation { duration:Style.duration(120) } }
  HoverHandler { id:hover }
  component MiniButton: Controls.Button {
    id: button
    width: root.width/4
    height: root.height
    Accessible.name: text
    background: Rectangle { color: button.hovered || button.visualFocus ? "#505050" : "transparent" }
    contentItem: DetailText {
      text: button.text
      color: "white"
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
      wrapMode: Text.NoWrap
      fontSizeMode: Text.HorizontalFit
      minimumPixelSize: 10
    }
  }
  Row {
    MiniButton { objectName:"pipPause"; text:root.player?.paused ? qsTr("Play") : qsTr("Pause"); onClicked:root.player.togglePause() }
    MiniButton { objectName:"pipMute"; text:root.player?.muted ? qsTr("Unmute") : qsTr("Mute"); onClicked:root.player.toggleMute() }
    MiniButton { objectName:"pipRestore"; text:qsTr("Restore"); onClicked:root.restore() }
    MiniButton { objectName:"pipStop"; text:qsTr("Stop"); onClicked:root.stop() }
  }
}
