import QtQuick
import qs.Commons
import qs.Ui

Rectangle {
  id:root
  objectName:"finarchyNextUp"
  required property var service
  readonly property var state:service || ({transitioningNext:false,transitionMessage:"",playbackSyncError:"",playbackRecoveryCount:0,playbackSyncPending:false,nextUpBusy:false,nextUpError:"",nextUpItem:null,nextUpCountdown:-1,playing:null})
  implicitHeight:contents.implicitHeight+Style.space(28)
  color:"#ee151515"
  radius:Style.space(8)
  border.width:1;border.color:"#55ffffff"
  // Independent of the three-second transport HUD; only Cancel, navigation or
  // the completed fifteen-second autoplay transition removes this card.
  Column {
    id:contents
    anchors{left:parent.left;right:parent.right;top:parent.top;margins:Style.space(14)}
    spacing:Style.space(10)
    DetailText {width:parent.width;text:root.state.transitioningNext?qsTr("Preparing playback"):qsTr("Next episode");color:"white";font.pixelSize:Style.space(20);font.bold:true}
    Row {
      width:parent.width;spacing:Style.space(12)
      Artwork {
        id:poster
        objectName:"finarchyNextUpPoster"
        width:Style.space(72);height:Style.space(108)
        requestedWidth:144
        visible:!!root.state.nextUpItem && !root.state.transitioningNext
        candidates:visible?(root.state.nextUpItem.images || (root.state.nextUpItem.image?[root.state.nextUpItem.image]:[])):[]
        Accessible.ignored:true
      }
      DetailText {
        width:Math.max(1,parent.width-(poster.visible?poster.width+parent.spacing:0));color:"white"
        maximumLineCount:5;elide:Text.ElideRight
        text:root.state.transitioningNext?root.state.transitionMessage:root.state.playbackSyncError || (root.state.playbackRecoveryCount>0?qsTr("Resolve recovered watch progress before continuing."):root.state.playbackSyncPending?qsTr("Saving the episode’s watch progress…"):root.state.nextUpBusy?qsTr("Finding the next episode…"):root.state.nextUpError || (root.state.nextUpItem?root.state.nextUpItem.title:qsTr("Preparing Next Up…")))
      }
    }
    DetailText {
      objectName:"finarchyNextUpCountdown"
      width:parent.width;color:"white"
      visible:!root.state.transitioningNext && !root.state.nextUpError
      text:root.state.nextUpCountdown>0?qsTr("Playing automatically in %1 seconds.").arg(root.state.nextUpCountdown):root.state.nextUpCountdown===0?(root.state.playing?qsTr("Continuing when this episode ends…"):qsTr("Waiting for saved progress…")):qsTr("Autoplay is off. Play the next episode when you’re ready.")
    }
    Flow {
      width:parent.width;spacing:Style.space(10)
      Button {objectName:"finarchyPlayNext";visible:!root.state.transitioningNext;text:qsTr("Play next");bordered:true;enabled:!!root.state.nextUpItem&&!root.state.playbackSyncPending&&!root.state.playbackSyncError&&root.state.playbackRecoveryCount===0;onClicked:if(root.service)root.service.playNext()}
      Button {objectName:"finarchyCancelNext";text:qsTr("Cancel");bordered:true;onClicked:if(root.service)root.service.cancelNextUp()}
    }
  }
}
