import QtQuick
import qs.Commons
import qs.Ui
import "theme" as Commons
import "HomeLayout.js" as HomeLayout

Column {
  id: root
  objectName:"finarchyHomeOrder"
  required property var original
  property var rows: HomeLayout.order(original)
  readonly property bool dirty: JSON.stringify(rows)!==JSON.stringify(HomeLayout.order(original))
  spacing:Style.space(8)
  onOriginalChanged: reset()
  function reset() { rows=HomeLayout.order(original) }
  function move(index,step) {
    var next=index+step
    if(index<0 || index>=rows.length || next<0 || next>=rows.length)return
    var values=rows.slice(),key=values[index];values.splice(index,1);values.splice(next,0,key);rows=values
  }
  DetailText {text:qsTr("Home row order");font.weight:Font.DemiBold}
  DetailText {width:parent.width;text:qsTr("Use the switches above to show or hide rows. Move rows below, then save your Home settings. Hidden rows keep their position.");color:Commons.Color.muted}
  Repeater {
    model:root.rows
    Row {
      required property string modelData
      required property int index
      width:root.width
      spacing:Style.space(8)
      DetailText {width:Math.max(40,parent.width-Style.space(230));text:HomeLayout.title(parent.modelData);anchors.verticalCenter:parent.verticalCenter}
      Button {objectName:"homeMoveUp_"+parent.modelData;text:qsTr("Move up");bordered:true;enabled:parent.index>0;onClicked:root.move(parent.index,-1)}
      Button {objectName:"homeMoveDown_"+parent.modelData;text:qsTr("Move down");bordered:true;enabled:parent.index<root.rows.length-1;onClicked:root.move(parent.index,1)}
    }
  }
}
