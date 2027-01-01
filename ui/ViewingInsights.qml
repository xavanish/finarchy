import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id:root
  required property var service
  property int generation:0
  property int period:1
  property var snapshot:null
  property bool busy:false
  property bool failed:false
  readonly property var stats:snapshot?.periods[period] || null
  readonly property int total:stats ? stats.movies+stats.episodes : 0
  readonly property int peak:stats ? Math.max(1,...stats.activity) : 1
  anchors.centerIn:parent
  width:Math.min(Style.space(820),parent.width-Style.space(16))
  height:Math.min(Style.space(740),parent.height-Style.space(16))
  padding:Style.space(16)
  modal:true
  focus:true
  background:Rectangle {color:Commons.Color.background; radius:Style.space(12); border.color:Commons.Color.popups.border}
  function load() {
    if (!visible || busy || !service.configured || service.serverBusy || service.playing)return
    const token=++generation, scope=service.browsingScope
    busy=true
    failed=false
    snapshot=null
    service.call("viewingInsights",{},function(result,error) {
      if (!root || !root.visible || root.generation!==token || root.service.browsingScope!==scope)return
      root.busy=false
      root.failed=!!error || result?.periods?.length!==3
      if (!root.failed)root.snapshot=result
    })
  }
  function age(days) {
    return days===0 ? qsTr("Today") : days===1 ? qsTr("Yesterday") : qsTr("%1 days ago").arg(days)
  }
  function openTitle(item) {
    const row=stats?.recent.find(entry=>entry.id===item?.id)
    if (!visible || !row || service.playing || service.serverBusy)return
    const selected={id:row.id,type:row.type,title:row.title}
    close()
    service.inspect(selected)
  }
  onOpened:load()
  onAboutToHide:{ generation++; snapshot=null; busy=false; failed=false; period=1; scroll.contentY=0 }
  onPeriodChanged:scroll.contentY=0
  Connections {
    target:root.service
    ignoreUnknownSignals:true
    function onBrowsingScopeChanged(){root.close()}
    function onWindowOpenChanged(){if(!root.service.windowOpen)root.close()}
    function onServerBusyChanged(){if(root.service.serverBusy)root.close()}
    function onPlayingChanged(){if(root.service.playing)root.close()}
  }
  component Heading:DetailText {
    font.bold:true; font.pixelSize:Style.space(17)
    Layout.fillWidth:true
  }
  component Ranking:ColumnLayout {
    required property string heading
    required property var entries
    Layout.fillWidth:true; Layout.preferredWidth:1; Layout.alignment:Qt.AlignTop
    spacing:Style.space(6)
    Heading {text:parent.heading}
    DetailText {visible:!parent.entries.length; text:qsTr("No matching metadata"); color:Commons.Color.muted}
    Repeater {
      model:parent.entries
      delegate:Rectangle {
        required property var modelData
        Layout.fillWidth:true; implicitHeight:Style.space(30); radius:Style.space(5)
        color:Commons.Color.settings.inset
        Rectangle {
          height:parent.height; radius:parent.radius
          width:parent.width*parent.modelData.count/Math.max(1,root.total)
          color:Qt.alpha(Commons.Color.accent,0.18)
        }
        DetailText {
          anchors {left:parent.left;right:countText.left;verticalCenter:parent.verticalCenter;margins:Style.space(7)}
          text:parent.modelData.name; maximumLineCount:1;elide:Text.ElideRight
        }
        DetailText {
          id:countText;anchors {right:parent.right;rightMargin:Style.space(7);verticalCenter:parent.verticalCenter}
          text:parent.modelData.count; font.bold:true
        }
      }
    }
  }
  contentItem:ColumnLayout {
    spacing:Style.space(12)
    RowLayout {
      Heading {text:qsTr("My viewing"); font.pixelSize:Style.space(22)}
      Button {text:root.failed?qsTr("Retry"):qsTr("Refresh"); bordered:true; enabled:!root.busy;onClicked:root.load()}
      Button {text:qsTr("Close"); bordered:true;onClicked:root.close()}
    }
    RowLayout {
      Repeater {
        model:[7,30,90]
        Button {
          required property int index
          required property int modelData
          objectName:"viewingDays"+modelData
          text:qsTr("%1 days").arg(modelData); bordered:root.period!==index
          onClicked:root.period=index
        }
      }
    }
    DetailText {
      Layout.fillWidth:true
      text:root.busy ? qsTr("Loading viewing history…") : root.failed ?
        qsTr("Could not load viewing history. Check your connection and account access.") :
        !root.total ? qsTr("No dated, watched movies or episodes in this period.") :
        qsTr("%1 distinct titles · %2 in favorites · UTC calendar days").arg(root.total).arg(root.stats.favorites)
    }
    Flickable {
      id:scroll
      Layout.fillWidth:true; Layout.fillHeight:true
      clip:true; contentWidth:width; contentHeight:body.implicitHeight
      boundsBehavior:Flickable.StopAtBounds
      Controls.ScrollBar.vertical:Controls.ScrollBar {}
      ColumnLayout {
        id:body
        width:scroll.width-Style.space(12)
        spacing:Style.space(16)
        DetailText {
          Layout.fillWidth:true;visible:!!root.snapshot?.limited
          text:qsTr("Showing a sample of the 250 most recently played items. Older titles may be missing.")
          color:Commons.Color.muted
        }
        GridLayout {
          visible:root.total>0
          Layout.fillWidth:true; columns:body.width<Style.space(580)?2:4
          Repeater {
            model:root.stats ? [root.stats.movies,root.stats.episodes,root.stats.activeDays,
              root.stats.unknownRuntime===root.total ? "—" :
              qsTr("%1h %2m").arg(Math.floor(root.stats.runtimeMinutes/60)).arg(root.stats.runtimeMinutes%60)] : []
            Rectangle {
              required property int index
              required property var modelData
              Layout.fillWidth:true;Layout.preferredWidth:1
              implicitHeight:Style.space(76);radius:Style.space(8)
              color:Commons.Color.settings.surface
              Column {
                anchors.centerIn:parent; spacing:Style.space(4)
                DetailText {anchors.horizontalCenter:parent.horizontalCenter;text:parent.parent.modelData;font.bold:true;font.pixelSize:Style.space(20)}
                DetailText {anchors.horizontalCenter:parent.horizontalCenter;color:Commons.Color.muted
                  text:[qsTr("Movies"),qsTr("Episodes"),qsTr("Active days"),qsTr("Title runtime")][parent.parent.index]}
              }
            }
          }
        }
        DetailText {
          visible:root.total>0; Layout.fillWidth:true; color:Commons.Color.muted
          text:qsTr("Each watched title counts once, on its last play date. Runtime sums known title lengths; actual viewing time may differ.")+
            (root.stats?.unknownRuntime ? " "+qsTr("Missing lengths: %1.").arg(root.stats.unknownRuntime) : "")
        }
        ColumnLayout {
          visible:root.total>0; Layout.fillWidth:true
          Heading {text:qsTr("Daily activity")}
          Item {
            id:chart
            objectName:"viewingActivity"
            Layout.fillWidth:true; implicitHeight:Style.space(88)
            readonly property real cell:width/(root.stats?.days || 1)
            readonly property int selected:hover.hovered && root.stats ? Math.max(0,Math.min(root.stats.days-1,Math.floor(hover.point.position.x/cell))) : -1
            HoverHandler {id:hover}
            Repeater {
              model:root.stats?.activity || []
              Rectangle {
                required property int index
                required property int modelData
                x:chart.cell*index+chart.cell*0.1; width:chart.cell*0.8
                anchors.bottom:parent.bottom
                height:Math.max(Style.space(3),parent.height*modelData/root.peak)
                radius:Math.min(Style.space(3),width/2)
                color:chart.selected===index?Commons.Color.foreground:modelData?Commons.Color.accent:Commons.Color.settings.border
              }
            }
          }
          RowLayout {
            Layout.fillWidth:true
            DetailText {
              Layout.fillWidth:true;color:Commons.Color.muted
              text:root.stats ? (chart.selected<0 ? root.age(root.stats.days-1) :
                qsTr("%1 · %2 titles").arg(root.age(root.stats.days-chart.selected-1)).arg(root.stats.activity[chart.selected])) : ""
            }
            DetailText {text:qsTr("Today");color:Commons.Color.muted}
          }
        }
        GridLayout {
          visible:root.total>0; Layout.fillWidth:true; columns:body.width<Style.space(580)?1:2
          columnSpacing:Style.space(20);rowSpacing:Style.space(12)
          Ranking {heading:qsTr("Top genres");entries:root.stats?.genres || []}
          Ranking {heading:qsTr("Series by episode count");entries:root.stats?.series || []}
        }
        Heading {visible:!!root.stats?.recent.length;text:qsTr("Recently watched")}
        Repeater {
          model:root.stats?.recent || []
          RowLayout {
            required property var modelData
            Layout.fillWidth:true
            ColumnLayout {
              Layout.fillWidth:true
              DetailText {Layout.fillWidth:true;text:parent.parent.modelData.title;maximumLineCount:2;elide:Text.ElideRight}
              DetailText {color:Commons.Color.muted;text:root.age(parent.parent.modelData.daysAgo)}
            }
            Button {objectName:"viewingDetails";text:qsTr("Details");bordered:true;onClicked:root.openTitle(parent.modelData)}
          }
        }
      }
    }
  }
}
