import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  required property var service
  readonly property var store: service ? service.downloads || null : null
  property var confirm: null
  anchors.centerIn: parent
  width: Math.min(Style.space(780),parent.width-Style.space(24))
  height: Math.min(Style.space(650),parent.height-Style.space(24))
  padding: Style.space(20)
  modal:true
  focus:true
  background: Rectangle { radius:Style.space(12); color:Commons.Color.background; border.color:Commons.Color.popups.border }
  Connections {
    target:root.store
    function onShow() { root.store.refresh(false); root.open() }
    function onAccountChanged() { root.close() }
  }
  Connections {
    target:root.service
    function onPlayingChanged() { if (root.service.playing) root.close() }
  }
  onClosed: confirm=null
  function size(bytes) {
    return bytes>=1073741824 ? qsTr("%1 GiB").arg((bytes/1073741824).toFixed(2))
                             : qsTr("%1 MiB").arg((bytes/1048576).toFixed(1))
  }
  function time(ms) {
    var s=Math.floor(ms/1000)
    return Math.floor(s/60)+":"+String(s%60).padStart(2,"0")
  }
  function ask(item,action) {
    confirm={item:item,action:action}
  }
  component Action: Button {
    bordered:true
    enabled:!!root.store && !root.store.busy && !root.service.serverBusy
  }
  contentItem: ColumnLayout {
    spacing:Style.space(12)
    RowLayout {
      DetailText { text:qsTr("Downloads"); Layout.fillWidth:true; font.bold:true; font.pixelSize:Style.space(22) }
      Button { text:qsTr("Close"); onClicked:root.close() }
    }
    DetailText {
      Layout.fillWidth:true
      text:qsTr("Saved on this device · %1 · %2").arg(root.service?.userName || "")
          .arg(root.size(root.store ? root.store.items.reduce((sum,i)=>sum+i.bytes,0) : 0))
    }
    DetailText { Layout.fillWidth:true; color:Commons.Color.accent; visible:!!text; text:root.store?.message || "" }
    ListView {
      id:list
      Layout.fillWidth:true
      Layout.fillHeight:true
      clip:true
      spacing:Style.space(10)
      visible:!root.confirm
      model:root.store ? root.store.transfers.concat(root.store.items) : []
      Controls.ScrollBar.vertical:Controls.ScrollBar {}
      DetailText {
        anchors.centerIn:parent
        width:parent.width*0.86
        horizontalAlignment:Text.AlignHCenter
        visible:!list.count
        text:qsTr("Open a movie or episode and choose Save offline. Watch progress syncs when Jellyfin is reachable again.")
      }
      delegate: Rectangle {
        id:card
        required property var modelData
        readonly property bool transfer: modelData.total !== undefined
        width:list.width-Style.space(12)
        height:body.implicitHeight+Style.space(28)
        radius:Style.space(8)
        color:Qt.alpha(Commons.Color.foreground,0.06)
        Column {
          id:body
          anchors {left:parent.left; right:parent.right; top:parent.top; margins:Style.space(14)}
          spacing:Style.space(8)
          DetailText { width:parent.width; font.bold:true; text:card.modelData.title }
          DetailText {
            width:parent.width
            text:{
              var i=card.modelData
              if (card.transfer) return i.total ? qsTr("Downloading · %1% · %2 of %3").arg(Math.floor(100*i.bytes/i.total)).arg(root.size(i.bytes)).arg(root.size(i.total)) : qsTr("Preparing download…")
              var state=!i.intact ? qsTr("File missing or incomplete") : i.syncing ? qsTr("Syncing…")
                : i.conflict ? qsTr("Server position changed") : i.pending ? qsTr("Saved locally · Sync pending") : qsTr("Ready offline")
              return [root.size(i.bytes),i.completed ? qsTr("Watched") : root.time(i.positionMs)+" / "+root.time(i.durationMs),state].join(" · ")
            }
          }
          Controls.ProgressBar {
            width:parent.width
            visible:card.transfer || card.modelData.positionMs>0
            indeterminate:card.transfer && !card.modelData.total
            value:card.transfer ? card.modelData.bytes/(card.modelData.total || 1) : card.modelData.positionMs/(card.modelData.durationMs || 1)
          }
          DetailText {
            width:parent.width; visible:!!card.modelData.conflict
            text:!visible ? "" : qsTr("This device: %1 · Jellyfin: %2")
              .arg(card.modelData.completed ? qsTr("Watched") : root.time(card.modelData.positionMs))
              .arg(card.modelData.conflict.played ? qsTr("Watched") : root.time(card.modelData.conflict.ticks/10000))
          }
          Flow {
            width:parent.width; spacing:Style.space(8)
            enabled:!card.modelData.syncing
            Action { visible:card.transfer; text:qsTr("Cancel"); onClicked:root.store.act("cancel",card.modelData) }
            Action {
              objectName:"finarchyOfflinePlay"
              visible:!!card.modelData.intact
              text:card.modelData.positionMs>0 ? qsTr("Resume offline") : qsTr("Play offline")
              onClicked:root.service.play(card.modelData,false,{offline:true})
            }
            Action {
              visible:!!card.modelData.intact && card.modelData.positionMs>0
              text:qsTr("From start")
              onClicked:root.service.play(card.modelData,true,{offline:true})
            }
            Action { visible:!!card.modelData.pending && !card.modelData.conflict; text:qsTr("Sync now"); onClicked:root.store.act("sync",card.modelData) }
            Action { visible:!!card.modelData.conflict; text:qsTr("Keep local"); onClicked:root.ask(card.modelData,"keepLocal") }
            Action { visible:!!card.modelData.conflict; text:qsTr("Keep Jellyfin"); onClicked:root.ask(card.modelData,"keepServer") }
            Action { visible:!card.transfer && !card.modelData.pending; text:qsTr("Remove"); onClicked:root.ask(card.modelData,"remove") }
          }
        }
      }
    }
    ColumnLayout {
      visible:!!root.confirm
      Layout.fillHeight:true
      Layout.fillWidth:true
      DetailText { Layout.fillWidth:true; font.bold:true; text:root.confirm?.item.title || "" }
      DetailText {
        Layout.fillWidth:true
        text:root.confirm?.action==="remove" ? qsTr("Remove this download from this device? The original stays on Jellyfin.")
          : root.confirm?.action==="keepLocal" ? qsTr("Replace Jellyfin’s watch progress with this device’s position?")
          : qsTr("Discard this device’s watch position and use Jellyfin’s progress?")
      }
      Row {
        spacing:Style.space(8)
        Action { text:qsTr("Cancel"); onClicked:root.confirm=null }
        Action { text:qsTr("Confirm"); onClicked:{root.store.act(root.confirm.action,root.confirm.item);root.confirm=null} }
      }
    }
  }
}
