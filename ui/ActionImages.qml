import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import "settings"

Column {
  id: root
  objectName: "finarchyImageEditor"
  required property var controller
  readonly property var service: controller.service
  readonly property var images: service.actionData.images || []
  readonly property var imageTypes: ["Primary","Backdrop","Thumb","Logo","Banner","Art","Disc","Box","Screenshot","BoxRear"]
  readonly property var categories: {
    var rows=[]
    for (var type of imageTypes) {
      var matches=images.filter(image=>image.type===type)
      if(matches.length) for(var image of matches) rows.push(Object.assign({},image,{present:true}))
      else rows.push({type:type,index:0,present:false,url:""})
    }
    return rows
  }
  property var results: []
  property bool searched: false
  property string imageType: "Primary"
  property int searchGeneration: 0
  property bool searchPending: false
  property alias chooserDialog: chooser
  spacing: Style.space(16)
  function choose(type) {
    if(service.actionLoading) return
    imageType=type; results=[]; searched=false; url.text=""
    chooser.open()
    search()
  }
  function search() {
    if(service.actionLoading) return
    var generation=++searchGeneration, type=imageType
    var item=String(service.actionItem ? service.actionItem.id : "")
    results=[];searched=false;searchPending=true
    service.actionRequest("images.search",{imageType:type},function(result){
      if(generation!==root.searchGeneration || type!==root.imageType || item!==String(root.service.actionItem ? root.service.actionItem.id : "")) return
      root.results=result.images || [];root.searched=true;root.searchPending=false
    })
  }
  function selectUrl(value) {
    var args={imageType:imageType,url:value}
    chooser.close()
    controller.confirm(qsTr("Use this %1 image in Jellyfin? Existing artwork may be replaced; multi-image categories may add another image.").arg(imageType),function(){root.controller.mutate("images.set",args,true,"images.get")})
  }
  DetailText { width: parent.width; text: qsTr("Choose artwork by category. The magnifying glass opens that category's configured image providers."); color: Commons.Color.muted }
  Flow {
    width: parent.width; spacing: Style.space(16)
    Repeater {
      model: root.categories
      Column {
        required property var modelData
        width: Math.min(root.width,Style.space(330)); spacing: Style.space(8)
        DetailText { width: parent.width; text: modelData.type+(modelData.index>0 ? " · "+String(modelData.index+1) : ""); font.weight: Font.DemiBold; font.pixelSize: Style.space(16) }
        Rectangle {
          width: parent.width; height: Style.space(160); radius: Style.space(10)
          color: Qt.alpha(Commons.Color.foreground,0.04)
          Artwork { anchors.fill: parent; candidates: modelData.present ? [modelData.url] : []; fillMode: Image.PreserveAspectFit; visible: modelData.present }
          DetailText { anchors.centerIn: parent; visible: !modelData.present; text: qsTr("No image"); color: Commons.Color.muted }
        }
        DetailText { visible: modelData.present; text: (modelData.width || "?")+" × "+(modelData.height || "?"); color: Commons.Color.muted; font.pixelSize: Style.space(12) }
        Flow {
          width: parent.width; spacing: Style.space(8)
          Button {
            objectName: "imageDelete_"+modelData.type+"_"+modelData.index
            text: qsTr("Delete Image"); bordered: true
            enabled: modelData.present && !root.service.actionLoading
            onClicked: {
              var image=modelData
              root.controller.confirm(qsTr("Delete this %1 image from Jellyfin? This cannot be undone.").arg(image.type),function(){root.controller.mutate("images.delete",{imageType:image.type,index:image.index},true,"images.get")})
            }
          }
          Button {
            objectName: "imageChoose_"+modelData.type+"_"+modelData.index
            text: qsTr("🔍 Choose Image"); bordered: true
            enabled: !root.service.actionLoading
            onClicked: root.choose(modelData.type)
          }
        }
        Button { visible: modelData.index>0; text: qsTr("Move earlier"); bordered: true; enabled: !root.service.actionLoading; onClicked: root.controller.mutate("images.reorder",{imageType:modelData.type,index:modelData.index,newIndex:modelData.index-1},true,"images.get") }
      }
    }
  }
  Controls.Dialog {
    id: chooser
    objectName: "finarchyImageChooser"
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    width: Math.max(1,Math.min(Style.space(800),parent ? parent.width-Style.space(32) : Style.space(800)))
    modal: true; focus: true; padding: Style.space(20)
    title: ""
    background: Rectangle { color: Commons.Color.background; radius: Style.space(12); border.color: Qt.alpha(Commons.Color.foreground,0.16) }
    onClosed: { root.searchGeneration++;root.searchPending=false }
    contentItem: Column {
      spacing: Style.space(14)
      DetailText { width: parent.width; text: qsTr("Choose %1 image").arg(root.imageType); font.pixelSize: Style.space(24); font.weight: Font.DemiBold }
      Flow {
        width: parent.width; spacing: Style.space(8)
        Button { objectName:"imageChooserUpload"; text: qsTr("Upload image…"); bordered:true; enabled:!root.service.actionLoading; onClicked:{var type=root.imageType;chooser.close();root.controller.pickFile("images",{imageType:type})} }
        Button { text:qsTr("Refresh providers");bordered:true;enabled:!root.service.actionLoading;onClicked:root.search() }
      }
      DetailText { visible:root.service.actionLoading;text:qsTr("Searching configured providers…") }
      DetailText { width:parent.width;visible:!!root.service.actionError;text:root.service.actionError || "";color:Commons.Color.urgent }
      DetailText { width:parent.width;visible:root.searched&&!root.results.length&&!root.service.actionLoading;text:qsTr("No images were returned by the configured providers. You can upload an image or enter its URL instead.");color:Commons.Color.muted }
      Controls.ScrollView {
        width: parent.width
        height: Math.min(resultsLayout.implicitHeight,Math.max(Style.space(80),(chooser.parent ? chooser.parent.height : Style.space(760))-Style.space(360)))
        contentWidth: availableWidth; contentHeight: resultsLayout.implicitHeight; clip: true
        Flow {
          id: resultsLayout; width: parent.width; spacing: Style.space(14)
          Repeater {
            model: root.results
            Column {
              required property var modelData
              width: Math.min(resultsLayout.width,Style.space(220)); spacing: Style.space(8)
              Artwork { width: parent.width;height:Style.space(200);candidates:[modelData.Url];fillMode:Image.PreserveAspectFit }
              DetailText { width:parent.width;text:(modelData.ProviderName||"")+" · "+(modelData.Width||"?")+"×"+(modelData.Height||"?")+" · "+(modelData.Language||"");font.pixelSize:Style.space(12) }
              Button { objectName:"imageChooserUse";text:qsTr("Use Image");bordered:true;enabled:!root.service.actionLoading;onClicked:root.selectUrl(modelData.Url) }
            }
          }
        }
      }
      Controls.TextField { id:url;objectName:"imageChooserUrl";width:parent.width;placeholderText:qsTr("Or enter an image URL (https://…)");maximumLength:8192 }
      Flow {
        width:parent.width;spacing:Style.space(8)
        Button { text:qsTr("Use image URL");bordered:true;enabled:!root.service.actionLoading&&/^https?:\/\//i.test(url.text);onClicked:root.selectUrl(url.text) }
        Button { text:qsTr("Close");bordered:true;enabled:!root.service.actionLoading;onClicked:chooser.close() }
      }
    }
  }
}
