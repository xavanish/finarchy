import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Rectangle {
  id:root
  required property var entry
  property int number:0
  signal edited(string field,string value)
  signal removed()
  readonly property var kinds:["DailyTrigger","WeeklyTrigger","IntervalTrigger","StartupTrigger"]
  readonly property var days:["Sunday","Monday","Tuesday","Wednesday","Thursday","Friday","Saturday"]
  color:Commons.Color.popups.background
  radius:Style.cornerRadius
  implicitHeight:fields.height+Style.space(20)
  Column {
    id:fields
    anchors {left:parent.left;right:parent.right;top:parent.top;margins:Style.space(10)}
    spacing:Style.space(8)
    Flow {
      width:parent.width
      spacing:Style.space(10)
      DetailText {text:qsTr("Trigger %1").arg(root.number+1)}
      Controls.ComboBox {
        objectName:"taskTriggerType_"+root.number
        width:Style.space(210)
        model:[qsTr("Daily"),qsTr("Weekly"),qsTr("Interval"),qsTr("Server startup")]
        currentIndex:root.kinds.indexOf(root.entry.kind)
        onActivated:index=>root.edited("kind",root.kinds[index])
      }
      Button {objectName:"taskTriggerRemove_"+root.number;text:qsTr("Remove trigger");bordered:true;onClicked:root.removed()}
    }
    Column {
      width:parent.width
      spacing:Style.space(6)
      visible:root.entry.kind==="DailyTrigger"||root.entry.kind==="WeeklyTrigger"
      DetailText {text:qsTr("Server-local clock time (HH:MM:SS)")}
      TextField {objectName:"taskTriggerTime_"+root.number;width:Style.space(180);text:root.entry.clock;placeholderText:"02:00:00";onTextEdited:root.edited("clock",text)}
    }
    Controls.ComboBox {
      objectName:"taskTriggerDay_"+root.number
      visible:root.entry.kind==="WeeklyTrigger"
      width:Style.space(210)
      model:root.days
      currentIndex:root.days.indexOf(root.entry.day)
      onActivated:index=>root.edited("day",root.days[index])
    }
    Column {
      spacing:Style.space(6)
      visible:root.entry.kind==="IntervalTrigger"
      DetailText {text:qsTr("Interval in seconds (60–31536000)")}
      TextField {objectName:"taskTriggerInterval_"+root.number;width:Style.space(240);text:root.entry.interval;onTextEdited:root.edited("interval",text)}
    }
    DetailText {text:qsTr("Maximum runtime in seconds (0 = no limit; up to 31536000)")}
    TextField {objectName:"taskTriggerRuntime_"+root.number;width:Style.space(240);text:root.entry.runtime;onTextEdited:root.edited("runtime",text)}
  }
}
