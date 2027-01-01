import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id:root
  required property var service
  readonly property var store:service.downloads
  property string owner:""
  property string seasonId:""
  property var selected:[]
  readonly property var choices:visible && owner && owner===store?.account && seasonId===service.detail?.id ?
    store.candidates(service.detail) : []
  readonly property bool valid:selected.length>0 && selected.length<=store.slots &&
    selected.every(id=>choices.some(item=>item.id===id))
  anchors.centerIn:parent
  width:Math.min(Style.space(680),parent.width-Style.space(16))
  height:Math.min(Style.space(620),parent.height-Style.space(16))
  padding:Style.space(16)
  modal:true;focus:true
  background:Rectangle {color:Commons.Color.background;radius:Style.space(12);border.color:Commons.Color.popups.border}
  onOpened:{owner=store.account;seasonId=service.detail.id;list.positionViewAtBeginning()}
  onAboutToHide:{owner="";seasonId="";selected=[]}
  Connections {
    target:root.service
    ignoreUnknownSignals:true
    function onBrowsingScopeChanged(){root.close()}
    function onDetailChanged(){root.close()}
    function onServerBusyChanged(){if(root.service.serverBusy)root.close()}
    function onPlayingChanged(){if(root.service.playing)root.close()}
    function onWindowOpenChanged(){if(!root.service.windowOpen)root.close()}
  }
  function commit() {
    if(valid && store.enqueueEpisodes(owner,seasonId,selected)) {
      close()
      store.show()
    }
  }
  contentItem:ColumnLayout {
    spacing:Style.space(10)
    DetailText {Layout.fillWidth:true;font.bold:true;font.pixelSize:Style.space(20);text:qsTr("Save episodes offline")}
    DetailText {Layout.fillWidth:true;text:root.service.detail?.title || ""}
    DetailText {
      Layout.fillWidth:true;color:Commons.Color.muted
      text:qsTr("Original videos download one at a time in season order, using each episode’s subtitle preferences. Permissions and storage are checked for each download.")
    }
    Flow {
      Layout.fillWidth:true;spacing:Style.space(8)
      Button {
        objectName:"selectUnwatched";bordered:true;text:qsTr("Select unwatched")
        onClicked:root.selected=root.choices.filter(i=>!i.played).slice(0,root.store.slots).map(i=>i.id)
      }
      Button {bordered:true;text:qsTr("Clear");onClicked:root.selected=[]}
    }
    DetailText {
      Layout.fillWidth:true
      text:!root.choices.length ? qsTr("No additional eligible episodes in this season.") :
        root.selected.length && !root.valid ? qsTr("The queue changed. Clear the selection and choose again.") :
        qsTr("%1 selected · %2 queue slots available").arg(root.selected.length).arg(root.store?.slots || 0)
    }
    ListView {
      id:list;Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:Style.space(5)
      model:root.choices
      Controls.ScrollBar.vertical:Controls.ScrollBar {}
      delegate:Rectangle {
        id:card
        required property var modelData
        readonly property bool picked:root.selected.includes(modelData.id)
        width:list.width-Style.space(12);height:line.implicitHeight+Style.space(16)
        color:picked?Qt.tint(Commons.Color.settings.surface,Qt.alpha(Commons.Color.accent,0.18)):Commons.Color.settings.surface
        radius:Style.space(6)
        RowLayout {
          id:line;anchors.centerIn:parent;width:parent.width-Style.space(16)
          DetailText {
            Layout.fillWidth:true
            text:[card.modelData.title,card.modelData.name!==card.modelData.title?card.modelData.name:"",
              card.modelData.played?qsTr("Watched"):""].filter(Boolean).join(" · ")
          }
          Button {
            objectName:"pickEpisode"+card.modelData.id
            enabled:card.picked || root.selected.length<root.store.slots
            text:card.picked?qsTr("Deselect"):qsTr("Select");bordered:!card.picked
            onClicked:root.selected=card.picked?root.selected.filter(id=>id!==card.modelData.id):root.selected.concat([card.modelData.id])
          }
        }
      }
    }
    RowLayout {
      Button {text:qsTr("Cancel");bordered:true;onClicked:root.close()}
      Item {Layout.fillWidth:true}
      Button {
        objectName:"confirmEpisodes";enabled:root.valid && !root.service.backendActionPending && !root.service.detailLoading
        text:qsTr("Queue %1").arg(root.selected.length);onClicked:root.commit()
      }
    }
  }
}
