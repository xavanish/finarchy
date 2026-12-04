import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Controls.Popup {
  id:root
  objectName:"finarchyInboxMenu"
  // Bind roles individually: assigning a shared Palette object snapshots its
  // colours in Qt and would stop following subsequent theme changes.
  palette.window:Commons.Color.popups.background
  palette.windowText:Commons.Color.foreground
  palette.base:Commons.Color.popups.background
  palette.text:Commons.Color.foreground
  palette.button:Commons.Color.popups.background
  palette.buttonText:Commons.Color.foreground
  palette.placeholderText:Commons.Color.muted
  palette.highlight:Commons.Color.accent
  palette.highlightedText:Commons.Color.onAccent
  palette.disabled.buttonText:Commons.Color.muted
  required property var service
  readonly property var unreadItems: service.inboxItems.filter(item => !item.read)
  signal itemSelected(var item)
  width:Math.min(Style.space(440),parent?parent.width-Style.space(24):Style.space(440))
  height:Math.min(Style.space(560),parent?parent.height-y-Style.space(16):Style.space(560))
  padding:Style.space(16)
  modal:true;closePolicy:Controls.Popup.CloseOnEscape|Controls.Popup.CloseOnPressOutside
  background:Rectangle{color:Commons.Color.popups.background;radius:Style.cornerRadius;border.color:Commons.Color.muted}
  onOpened:root.service.inboxRequest("refresh")
  contentItem:Column{
    spacing:Style.space(12)
    DetailText{objectName:"finarchyInboxHeading";text:qsTr("What's new");font.pixelSize:Style.space(20)}
    Row{
      spacing:Style.space(8)
      Controls.Button{text:qsTr("Mark all read");enabled:root.service.inboxUnread>0&&!root.service.inboxBusy;onClicked:root.service.inboxRequest("readAll")}
      Controls.Button{text:root.service.inboxBusy?qsTr("Checking…"):qsTr("Refresh");enabled:!root.service.inboxBusy;onClicked:root.service.inboxRequest("refresh")}
    }
    DetailText{width:parent.width;visible:!!root.service.inboxError;text:root.service.inboxError;color:Commons.Color.urgent}
    DetailText{width:parent.width;visible:root.service.inboxTruncated&&root.unreadItems.length>0;text:qsTr("Many items were added. This inbox shows a limited recent history; browse your libraries for everything.");color:Commons.Color.muted}
    DetailText{width:parent.width;visible:root.unreadItems.length===0;text:root.service.inboxBusy?qsTr("Checking for additions…"):qsTr("No unread notifications.");color:Commons.Color.muted}
    ListView{
      width:parent.width;height:Math.max(Style.space(60),root.availableHeight-y)
      clip:true;spacing:Style.space(8);cacheBuffer:0
      model:root.visible?root.unreadItems:[]
      Controls.ScrollBar.vertical:Controls.ScrollBar{}
      delegate:Controls.ItemDelegate{
        required property var modelData
        width:ListView.view.width
        enabled:!root.service.inboxBusy
        contentItem:Row{
          spacing:Style.space(12)
          Artwork{
            objectName:"finarchyNotificationPoster"
            width:Style.space(60);height:Style.space(90);requestedWidth:120
            candidates:modelData.images || (modelData.image?[modelData.image]:[])
            Accessible.ignored:true
          }
          Column{
            width:Math.max(1,parent.width-Style.space(72));spacing:Style.space(4)
            anchors.verticalCenter:parent.verticalCenter
            DetailText{width:parent.width;text:"● "+modelData.title;font.bold:true;elide:Text.ElideRight;wrapMode:Text.NoWrap}
            DetailText{width:parent.width;text:modelData.type==="Episode"?(modelData.series+" · S"+String(modelData.season || 0)+" E"+String(modelData.episode || 0)):modelData.type==="Series"?qsTr("New show"):qsTr("New movie");color:Commons.Color.muted;maximumLineCount:2;elide:Text.ElideRight}
            DetailText{width:parent.width;text:String(modelData.added || "").slice(0,10);color:Commons.Color.muted}
          }
        }
        onClicked:{var popup=root,item=modelData;popup.close();popup.itemSelected(item)}
      }
    }
  }
}
