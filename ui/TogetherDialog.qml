import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  required property var service
  readonly property var room: service ? service.together || null : null
  property var titleItem: null
  anchors.centerIn: parent
  width: Math.min(Style.space(580),parent.width-Style.space(24))
  height: Math.min(Style.space(titleItem ? 310 : 490),parent.height-Style.space(24))
  padding: Style.space(20)
  modal: true
  focus: true
  closePolicy: Controls.Popup.CloseOnEscape
  background: Rectangle {
    color: Commons.Color.background
    radius: Style.space(12)
    border.color: Commons.Color.popups.border
  }
  Connections {
    target: root.room
    function onShow(item) {
      root.titleItem = item
      name.text = (root.service.userName || "Finarchy").slice(0,48) + qsTr("’s group")
      root.room.error = ""
      root.open()
      if (!item) root.room.list()
    }
    function onAccountChanged() { root.close() }
  }
  Connections {
    target:root.service
    function onPlayingChanged() { if (root.service.playing) root.close() }
  }
  onAboutToHide: if (room && room.active && !service.playing) service.stop()
  contentItem: ColumnLayout {
    spacing: Style.space(12)
    DetailText { text:qsTr("Watch Together"); font.pixelSize:Style.space(22); font.bold:true }
    DetailText {
      Layout.fillWidth:true
      text:root.titleItem ? qsTr("Start %1 from the beginning with a new Jellyfin SyncPlay group.").arg(root.titleItem.title || root.titleItem.name)
                          : qsTr("Join a group on this server, or open a movie or episode to start your own.")
    }
    TextField { id:name; objectName:"syncGroupName"; Layout.fillWidth:true; visible:!!root.titleItem; enabled:!root.room?.active; maximumLength:64; placeholderText:qsTr("Group name") }
    DetailText {
      Layout.fillWidth:true
      color:Commons.Color.accent
      text: !root.room ? "" : root.room.error || (root.room.active ? [root.room.groupName,root.room.status].filter(Boolean).join(" · ")
          : root.room.listing ? qsTr("Finding groups…") : !root.titleItem && !root.room.groups.length ? qsTr("No groups found.") : "")
      visible:!!text
    }
    ListView {
      Layout.fillWidth:true
      Layout.fillHeight:true
      clip:true
      spacing:Style.space(12)
      model:root.room && !root.titleItem && !root.room.active ? root.room.groups : []
      delegate: RowLayout {
        required property var modelData
        width:ListView.view.width
        DetailText {
          Layout.fillWidth:true
          text:String(modelData.GroupName || "SyncPlay").slice(0,64)+"  ·  "+(modelData.State || "")
             +"\n"+(modelData.Participants || []).join(", ").slice(0,200)
        }
        Button { text:qsTr("Join"); bordered:true; onClicked:root.room.start(null,"",modelData.GroupId) }
      }
    }
    Row {
      spacing:Style.space(8)
      Button {
        text:root.room?.active ? qsTr("Leave group") : qsTr("Cancel")
        bordered:true
        onClicked:root.close()
      }
      Button {
        objectName:"syncStart"
        visible:!root.room?.active
        text:root.titleItem ? qsTr("Start group") : qsTr("Refresh")
        enabled:!!root.room && root.room.allowed && !root.room.listing && (!root.titleItem || !!name.text.trim())
        bordered:true
        onClicked:root.titleItem ? root.room.start(root.titleItem,name.text.trim(),"") : root.room.list()
      }
    }
  }
}
