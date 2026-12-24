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
  property var requests: null
  readonly property var seerrItems: requests ? requests.tracking.unread : []
  readonly property var unreadItems: seerrItems.concat(service.inboxItems.filter(item => !item.read))
  readonly property int unreadCount: Number(service?.inboxUnread || 0) + seerrItems.length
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
      Controls.Button{
        objectName:"finarchyReadAll"
        text:qsTr("Mark all read")
        enabled:root.unreadCount>0&&!root.service.inboxBusy
        onClicked:{
          if (root.requests) root.requests.tracking.markRead()
          if (root.service.inboxUnread) root.service.inboxRequest("readAll")
        }
      }
      Controls.Button{
        text:root.service.inboxBusy?qsTr("Checking…"):qsTr("Refresh")
        enabled:!root.service.inboxBusy
        onClicked:{
          root.service.inboxRequest("refresh")
          if (root.requests && root.requests.alerts) root.requests.tracking.poll()
        }
      }
    }
    DetailText{width:parent.width;visible:!!root.service.inboxError;text:root.service.inboxError;color:Commons.Color.urgent}
    DetailText{width:parent.width;visible:!!text;text:root.requests?.tracking.error || "";color:Commons.Color.urgent}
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
        objectName: modelData.seerr ? "seerrNotification_"+modelData.rid : "finarchyInboxEntry"
        enabled:modelData.seerr ? !!root.requests && !root.requests.busy && !root.service.playing && !root.service.serverBusy : !root.service.inboxBusy
        contentItem:Row{
          spacing:Style.space(12)
          Artwork{
            visible:!modelData.seerr
            objectName:"finarchyNotificationPoster"
            width:Style.space(60);height:Style.space(90);requestedWidth:120
            candidates:modelData.images || (modelData.image?[modelData.image]:[])
            Accessible.ignored:true
          }
          Rectangle {
            visible: !!modelData.seerr
            width:Style.space(60);height:Style.space(62)
            radius:Style.space(6);color:Qt.alpha(Commons.Color.accent,0.12)
            DetailText{anchors.centerIn:parent;text:"Seerr";font.bold:true;color:Commons.Color.accent}
          }
          Column{
            width:Math.max(1,parent.width-Style.space(72));spacing:Style.space(4)
            anchors.verticalCenter:parent.verticalCenter
            DetailText{width:parent.width;text:"● "+modelData.title;font.bold:true;elide:Text.ElideRight;wrapMode:Text.NoWrap}
            DetailText{width:parent.width;text:modelData.seerr ? modelData.status + (Number.isInteger(modelData.percent) ? " · "+modelData.percent+"%" : "") : modelData.type==="Episode"?(modelData.series+" · S"+String(modelData.season || 0)+" E"+String(modelData.episode || 0)):modelData.type==="Series"?qsTr("New show"):qsTr("New movie");color:Commons.Color.muted;maximumLineCount:2;elide:Text.ElideRight}
            DetailText{width:parent.width;text:modelData.seerr ? "#"+modelData.rid+" · "+modelData.added : String(modelData.added || "").slice(0,10);color:Commons.Color.muted}
          }
        }
        onClicked:{var popup=root,item=modelData;popup.close();popup.itemSelected(item)}
      }
    }
  }
}
