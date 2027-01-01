import QtQuick
import qs.Commons

// Downsample the existing scene texture on the GPU. No CPU frame grabs,
// image files or additional decoder. The original surface stays visible.
Loader {
  id: root
  objectName:"finarchyAmbient"
  required property Item video
  required property bool requested
  active: requested && GraphicsInfo.api !== GraphicsInfo.Software && width>0 && height>0
  readonly property real inset:active ? Math.min(Style.space(24),height*0.045) : 0
  sourceComponent: ShaderEffectSource {
    sourceItem:root.video
    textureSize:Qt.size(12,7)
    live:true
    smooth:true
    opacity:0.55
  }
}
