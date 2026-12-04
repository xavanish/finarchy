import QtQuick
import QtQuick.Effects
import qs.Commons
import "theme" as Commons

Rectangle {
  id: root
  required property var service
  property string userId: ""
  property string imageTag: ""
  property string name: ""
  property bool active: true
  readonly property string cacheKey: "avatar-"+userId+"-"+imageTag
  readonly property string imageSource: service.userAvatarCache ? String(service.userAvatarCache[cacheKey]||"") : ""
  readonly property bool imageReady: photo.status === Image.Ready
  readonly property string initials: {
    var words=name.trim().split(/\s+/)
    return name.trim() ? (words[0].slice(0,1)+(words.length>1?words[words.length-1].slice(0,1):words[0].slice(1,2))).toUpperCase() : "?"
  }
  function request() { if(active && userId && imageTag && service.requestUserAvatar) service.requestUserAvatar(userId,imageTag) }
  onCacheKeyChanged: Qt.callLater(root.request)
  onActiveChanged: Qt.callLater(root.request)
  Component.onCompleted: Qt.callLater(root.request)
  implicitWidth: Style.space(64)
  implicitHeight: implicitWidth
  radius: width/2
  color: Qt.alpha(Commons.Color.foreground,0.08)
  border.color: Qt.alpha(Commons.Color.foreground,0.1)
  clip: true
  Accessible.ignored: true
  Image {
    id: photo
    anchors.fill: parent
    source: root.imageSource
    asynchronous: true
    sourceSize: Qt.size(192,192)
    fillMode: Image.PreserveAspectCrop
    visible: GraphicsInfo.api === GraphicsInfo.Software
  }
  Rectangle { id: mask; anchors.fill: parent; radius: width/2; layer.enabled: true; visible: false }
  MultiEffect { anchors.fill: parent; source: photo; maskEnabled: true; maskSource: mask; visible: photo.status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software }
  DetailText { anchors.centerIn: parent; visible: !root.imageReady; text: root.initials; font.pixelSize: root.width*0.3; font.bold: true; color: Commons.Color.muted }
}
