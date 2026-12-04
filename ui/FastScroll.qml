import QtQuick
import qs.Commons

// Keep the speed change local to Finarchy, not the long-lived shell's style hints.
WheelHandler {
  id: root
  required property Flickable flickable
  property real wheelStep: Style.space(120)
  property real touchpadScale: 1.5
  parent: flickable
  target: null
  orientation: Qt.Vertical
  acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

  function scroll(pixelDeltaY, angleDeltaY, pixelDeltaX, angleDeltaX) {
    var pixels = pixelDeltaX || pixelDeltaY
    var x = pixels ? (pixelDeltaX || 0) : (angleDeltaX || 0)
    var y = pixels ? pixelDeltaY : angleDeltaY
    // Let sideways gestures continue scrolling the poster rows normally.
    if (Math.abs(x) > Math.abs(y)) return false
    var delta = pixelDeltaY ? pixelDeltaY * touchpadScale : angleDeltaY / 120 * wheelStep
    if (!delta) return false
    var top = flickable.originY
    var bottom = top + Math.max(0, flickable.contentHeight - flickable.height)
    flickable.cancelFlick()
    flickable.contentY = Math.max(top, Math.min(bottom, flickable.contentY - delta))
    return true
  }

  onWheel: event => { event.accepted = scroll(event.pixelDelta.y, event.angleDelta.y, event.pixelDelta.x, event.angleDelta.x) }
}
