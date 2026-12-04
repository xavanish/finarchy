import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Column {
  id:root
  required property var controller
  readonly property var service:controller.service
  readonly property string mode:controller.mode
  spacing:Style.space(12)
  Column {
    width:parent.width
    visible:root.mode==="delete"
    spacing:Style.space(12)
    DetailText { width:parent.width; color:Commons.Color.urgent; font.bold:true; text:qsTr("This deletes the media and its files from the Jellyfin server. For a series or season, contained items may also be deleted. This cannot be undone.") }
    DetailText { width:parent.width; text:qsTr("Nothing is deleted until you confirm below.") }
    Button {
      text:qsTr("Delete media…")
      bordered:true
      enabled:!root.service.actionLoading
      onClicked:root.controller.confirm(qsTr("Permanently delete “%1” and its media files from Jellyfin?").arg(root.controller.entry.name||root.controller.entry.title||""),function(){root.controller.mutate("delete",{},false,"")})
    }
  }
  Column {
    width:parent.width
    visible:root.mode==="refresh"
    spacing:Style.space(8)
    Controls.RadioButton { id:missing; text:qsTr("Search for missing metadata and images"); checked:true }
    Controls.RadioButton { id:full; text:qsTr("Replace all metadata") }
    Controls.CheckBox { id:images; text:qsTr("Replace existing images too"); checked:false }
    DetailText { width:parent.width; text:qsTr("Jellyfin runs the refresh in the background. Refresh the home screen after it completes.") }
    Button {
      text:qsTr("Refresh metadata")
      bordered:true
      enabled:!root.service.actionLoading
      onClicked:{
        var args={full:full.checked||images.checked,replaceMetadata:full.checked,replaceImages:images.checked}
        if(full.checked||images.checked) root.controller.confirm(qsTr("Replace the selected metadata/images with newly fetched data from Jellyfin's providers?"),function(){root.controller.mutate("refresh",args,false,"")})
        else root.controller.mutate("refresh",args,false,"")
      }
    }
  }
  Column {
    width:parent.width
    visible:root.mode==="info"
    spacing:Style.space(12)
    MetadataLine { width:parent.width; label:qsTr("Title"); value:root.service.actionData.title||"" }
    MetadataLine { width:parent.width; label:qsTr("Container"); value:root.service.actionData.container||"" }
    Repeater {
      model:root.service.actionData.streams||[]
      Column {
        required property var modelData
        width:parent.width
        spacing:Style.space(4)
        DetailText { width:parent.width; font.bold:true; text:(modelData.Type||"")+" · "+(modelData.DisplayTitle||"") }
        DetailText { width:parent.width; text:Object.keys(modelData).filter(k=>modelData[k]!==null&&modelData[k]!==undefined&&k!=="DisplayTitle").map(k=>k+": "+String(modelData[k])).join("\n") }
      }
    }
  }
}
