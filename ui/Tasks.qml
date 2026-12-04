import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"

Item {
  id:root
  objectName:"finarchyTasks"
  required property var service
  property string selectedId:""
  property string pendingAction:""
  property var pendingArgs:({})
  property string confirmationText:""
  property var leaveCallback:null
  property bool leaveApproved:false
  property int draftRevision:0
  property string draftBaseline:"[]"
  readonly property var detail:service.tasksData||({})
  readonly property var task:detail.task||({})
  readonly property var last:task.lastResult||({})
  readonly property bool dirty:{var changed=draftRevision;return !!service.tasksData&&JSON.stringify(comparable())!==draftBaseline}
  readonly property var rows:(service.tasksList||[]).filter(t=>String(t.name+" "+(t.category||"")).toLowerCase().indexOf(search.text.trim().toLowerCase())!==-1)
  readonly property var groups: {
    var byCategory=new Map()
    for(var row of rows) {
      var category=String(row.category||"").trim()||qsTr("Other tasks")
      if(!byCategory.has(category))byCategory.set(category,[])
      byCategory.get(category).push(row)
    }
    return Array.from(byCategory, ([name,tasks])=>({name:name,tasks:tasks}))
      .sort((a,b)=>a.name.localeCompare(b.name))
  }
  onSelectedIdChanged: {scroll.cancelFlick();scroll.contentY=0}
  ListModel {id:triggerRows}
  function elapsedLabel(ms){
    if(ms<60000)return qsTr("less than a minute")
    if(ms<3600000)return ms<120000?qsTr("1 minute"):qsTr("%n minutes","task time",Math.floor(ms/60000))
    if(ms<86400000)return ms<7200000?qsTr("1 hour"):qsTr("%n hours","task time",Math.floor(ms/3600000))
    return ms<172800000?qsTr("1 day"):qsTr("%n days","task time",Math.floor(ms/86400000))
  }
  function lastRunLabel(result){
    if(!result)return qsTr("No previous run reported")
    var ended=Date.parse(result.endUtc||""),started=Date.parse(result.startUtc||""),age=Date.now()-ended
    var labels=[]
    if(Number.isFinite(ended))labels.push(age>=0
      ?qsTr("Last ran %1 ago").arg(elapsedLabel(age))
      :qsTr("Last ran %1").arg(new Date(ended).toLocaleString(Qt.locale(),Locale.ShortFormat)))
    if(Number.isFinite(started)&&ended>=started)labels.push(qsTr("Took %1").arg(elapsedLabel(ended-started)))
    if(result.status)labels.push(String(result.status))
    return labels.join(" · ")||qsTr("No previous run reported")
  }
  function stateLabel(entry) {
    if(entry.state==="Running")
      return typeof entry.progress==="number" ? qsTr("Running · %1%").arg(entry.progress) : qsTr("Running")
    if(entry.state==="Cancelling")return qsTr("Cancelling")
    return entry.state==="Idle" ? "" : String(entry.state||qsTr("Unknown state"))
  }
  function pad(n){return String(n).padStart(2,"0")}
  function clock(ticks){var s=Number(ticks||0)/10000000;return pad(Math.floor(s/3600))+":"+pad(Math.floor(s/60)%60)+":"+pad(s%60)}
  function comparable(){
    var result=[]
    for(var i=0;i<triggerRows.count;i++){
      var row=triggerRows.get(i),value={kind:row.kind,runtime:row.runtime}
      if(row.kind==="DailyTrigger"||row.kind==="WeeklyTrigger")value.clock=row.clock
      if(row.kind==="WeeklyTrigger")value.day=row.day
      if(row.kind==="IntervalTrigger")value.interval=row.interval
      result.push(value)
    }
    return result
  }
  function resetDraft(){
    triggerRows.clear()
    var list=detail.triggers||[]
    for(var i=0;i<list.length;i++){
      var t=list[i]
      triggerRows.append({kind:t.Type,clock:clock(t.TimeOfDayTicks),day:t.DayOfWeek||"Sunday",interval:String(t.IntervalTicks===null||t.IntervalTicks===undefined?3600:t.IntervalTicks/10000000),runtime:String(t.MaxRuntimeTicks===null||t.MaxRuntimeTicks===undefined?0:t.MaxRuntimeTicks/10000000)})
    }
    draftBaseline=JSON.stringify(comparable());draftRevision++
  }
  function editTrigger(index,field,value){triggerRows.setProperty(index,field,value);draftRevision++}
  function addTrigger(){if(service.tasksBusy||!detail.canEditTriggers||triggerRows.count>=64)return;triggerRows.append({kind:"DailyTrigger",clock:"02:00:00",day:"Sunday",interval:"3600",runtime:"0"});draftRevision++}
  function removeTrigger(index){triggerRows.remove(index);draftRevision++}
  function collect(){
    var result=[]
    function seconds(text,min){if(!/^\d{1,8}$/.test(text)||Number(text)<min||Number(text)>31536000)throw new Error(qsTr("Enter whole seconds between %1 and 31536000.").arg(min));return Number(text)}
    try{
      for(var i=0;i<triggerRows.count;i++){
        var row=triggerRows.get(i),v={Type:row.kind,TimeOfDayTicks:null,IntervalTicks:null,DayOfWeek:null,MaxRuntimeTicks:null}
        var runtime=seconds(row.runtime,0);if(runtime)v.MaxRuntimeTicks=runtime*10000000
        if(row.kind==="DailyTrigger"||row.kind==="WeeklyTrigger"){
          if(!/^([01]\d|2[0-3]):[0-5]\d:[0-5]\d$/.test(row.clock))throw new Error(qsTr("Clock time must be HH:MM:SS in the server's local timezone."))
          var bits=row.clock.split(":").map(Number);v.TimeOfDayTicks=(bits[0]*3600+bits[1]*60+bits[2])*10000000
        }
        if(row.kind==="WeeklyTrigger")v.DayOfWeek=row.day
        if(row.kind==="IntervalTrigger")v.IntervalTicks=seconds(row.interval,60)*10000000
        result.push(v)
      }
    }catch(error){service.tasksError=qsTr("Invalid task schedule: %1").arg(error.message);return null}
    return result
  }
  function confirm(action,message,args){if(service.tasksBusy)return;pendingAction=action;pendingArgs=args||{};confirmationText=message;removeName.text="";confirmation.open()}
  function requestLeave(callback){
    if(service.tasksSaving)return
    if(dirty){leaveCallback=callback;confirm("leave",qsTr("Discard unsaved task schedule changes?"))}
    else{leaveApproved=true;callback()}
  }
  function requestBack(){requestLeave(function(){root.leaveApproved=false;if(root.selectedId){root.selectedId="";root.service.loadTasks("")}else root.service.openDashboard()})}
  function select(id){requestLeave(function(){root.leaveApproved=false;root.selectedId=id;root.service.loadTasks(id)})}
  function refresh(){requestLeave(function(){root.leaveApproved=false;root.service.loadTasks(root.selectedId)})}
  function requestExecution(action){
    if(service.tasksNeedsRefresh||service.tasksBusy)return
    if(dirty){service.tasksError=qsTr("Save or discard schedule edits before running/canceling a task.");return}
    if((action==="run"&&!task.canRun)||(action==="cancel"&&!task.canCancel))return
    confirm(action,action==="run"
      ?qsTr("Run %1 now?\n%2\n\nTasks may scan media, modify/delete task-managed data, update plugins or cause substantial server load. Task/plugin-specific effects are not undone automatically. Finarchy sends only this selected task's run request; completion is not guaranteed.").arg(task.name).arg(task.description||"")
      :qsTr("Request cancellation of %1? Jellyfin may not stop it immediately. Changes already made are NOT rolled back. Refresh afterward to verify; a cancellation request is not proof of completion.").arg(task.name),{taskId:task.id,executionRevision:detail.executionRevision})
  }
  function requestSchedule(){
    if(!detail.canEditTriggers||!dirty||service.tasksBusy||service.tasksNeedsRefresh)return
    var list=collect();if(list===null)return
    var clearing=list.length===0&&(detail.triggers||[]).length>0
    confirm("schedule.save",qsTr("Replace the automatic schedule for %1 with %2 trigger(s)?\nDaily/weekly times use the Jellyfin SERVER'S local timezone, not this desktop's. Saving may make the task eligible to execute immediately, with the task's own data/load effects. No separate run request is sent. No changes already made by the task are undone.").arg(task.name).arg(list.length)+(clearing?"\n\n"+qsTr("Removing all triggers disables automatic execution through this schedule. Manual runs remain possible. Type the exact task name to confirm."):""),{taskId:task.id,scheduleRevision:detail.scheduleRevision,triggers:list,clearSchedules:clearing})
  }
  function submit(){
    var action=pendingAction,args=pendingArgs
    pendingAction="";pendingArgs={}
    if(action==="leave"){var callback=leaveCallback;leaveCallback=null;leaveApproved=true;if(callback)callback();return}
    if(action==="schedule.save"&&args.clearSchedules)args.confirmName=removeName.text
    removeName.text=""
    if(action)service.tasksRequest(action,args)
  }
  Connections {target:root.service;function onTasksDataChanged(){if(root.service.tasksData)root.selectedId=root.service.tasksData.task.id;root.resetDraft()}}
  SettingsHeading { id: heading; width: parent.width; title: qsTr("Scheduled tasks"); description: qsTr("Browse Jellyfin tasks and manage when they run.") }
  Flow {
    id:toolbar
    anchors.top: heading.bottom; anchors.topMargin: Style.space(16)
    width:parent.width
    spacing:Style.space(10)
    Button {objectName:"tasksBack";text:root.selectedId?qsTr("← All tasks"):qsTr("← Dashboard");bordered:true;enabled:!root.service.tasksSaving;onClicked:root.requestBack()}
    Button {objectName:"tasksRefresh";text:qsTr("Refresh");bordered:true;enabled:!root.service.tasksBusy;onClicked:root.refresh()}

  }
  Flickable {
    id:scroll
    anchors {left:parent.left;right:parent.right;top:toolbar.bottom;bottom:parent.bottom;topMargin:Style.space(16)}
    contentWidth:width
    contentHeight:layout.height+Style.space(16)
    clip:true
    boundsBehavior:Flickable.StopAtBounds
    FastScroll {flickable:scroll}
    Controls.ScrollBar.vertical: Controls.ScrollBar {}
    Column {
      id:layout
      width:Math.max(1,Math.min(scroll.width-Style.space(8),Style.space(820)))
      spacing:Style.space(18)
      DetailText {visible:root.service.tasksBusy;text:root.service.tasksSaving?qsTr("Submitting task request…"):qsTr("Loading tasks…")}
      DetailText {objectName:"tasksError";width:parent.width;visible:root.service.tasksError!=="";text:root.service.tasksError;color:Commons.Color.urgent}
      DetailText {width:parent.width;visible:root.service.tasksNeedsRefresh;text:qsTr("Refresh successfully before another change. The previous request may already have applied; do not blindly retry.");color:Commons.Color.urgent}
      DetailText {objectName:"tasksNotice";width:parent.width;visible:root.service.tasksNotice!=="";text:root.service.tasksNotice}
      Column {
        width:parent.width; visible:!root.selectedId
        spacing:Style.space(18)
        Controls.TextField {
          id:search
          objectName:"tasksSearch"
          width:Math.min(parent.width,Style.space(520))
          placeholderText:qsTr("Filter by task name or category")
          Accessible.name:placeholderText
          font.family:"sans-serif";font.pixelSize:Style.space(14)
          leftPadding:Style.space(12);rightPadding:leftPadding;implicitHeight:Style.space(40)
          color:Commons.Color.settings.text
          placeholderTextColor:Commons.Color.settings.subtle
          selectByMouse:true
          background:Rectangle {
            radius:Style.space(8);color:Commons.Color.settings.surface
            border.color:search.activeFocus?Commons.Color.settings.highlight:Commons.Color.settings.border
          }
          onTextChanged:if(!root.selectedId)scroll.contentY=0
        }
        DetailText {width:parent.width;text:qsTr("Only visible, enabled tasks are listed. Refresh to update their status.");color:Commons.Color.muted}
        DetailText {
          width:parent.width
          visible:!root.service.tasksBusy&&!root.service.tasksError&&!root.rows.length
          text:search.text.trim()?qsTr("No tasks match your filter."):qsTr("No scheduled tasks returned.")
        }
        Repeater {
          model:root.groups
          Column {
            id:group
            required property var modelData
            width:parent.width; spacing:Style.space(8)
            DetailText {objectName:"tasksCategory";width:parent.width;text:group.modelData.name;font.pixelSize:Style.space(18);font.weight:Font.DemiBold}
            Card {
              width:parent.width; padding:Style.space(4); spacing:0
              Repeater {
                model:group.modelData.tasks
                TaskRow {
                  required property var modelData
                  entry:modelData
                  width:parent.width
                  enabled:!root.service.tasksBusy
                  onClicked:root.select(entry.id)
                }
              }
            }
          }
        }
      }
      Card {
        width:parent.width
        visible:!!root.service.tasksData
        enabled:!root.service.tasksBusy&&!root.service.tasksNeedsRefresh&&!confirmation.visible
        spacing:Style.space(12)
        DetailText {width:parent.width;text:String(root.task.category||qsTr("Other tasks"));color:Commons.Color.settings.highlight;font.weight:Font.DemiBold}
        DetailText {objectName:"tasksSelectedName";width:parent.width;text:String(root.task.name||"");font.pixelSize:Style.space(24);font.weight:Font.DemiBold}
        DetailText {width:parent.width;text:String(root.task.description||"")}
        DetailText {width:parent.width;text:qsTr("Category: %1\nID: %2\nState: %3").arg(root.task.category||"—").arg(root.task.id||"—").arg(root.task.state||"—")+(root.task.progress!==null&&root.task.progress!==undefined?" · "+String(root.task.progress)+"%":"")}
        DetailText {objectName:"tasksLastResult";width:parent.width;text:root.task.lastResult?qsTr("Last execution: %1\nStarted (UTC): %2\nEnded (UTC): %3").arg(root.last.status||"—").arg(root.last.startUtc||"—").arg(root.last.endUtc||"—"):qsTr("No previous execution result reported.")}
        DetailText {width:parent.width;visible:root.last.hasError===true;text:qsTr("Failure details may contain private server data and are not displayed here. Inspect Jellyfin logs separately.");color:Commons.Color.muted}
        Flow {
          width:parent.width
          spacing:Style.space(10)
          Button {objectName:"tasksRun";text:qsTr("Run now…");primary:true;enabled:root.task.canRun===true;onClicked:root.requestExecution("run")}
          Button {objectName:"tasksCancel";text:qsTr("Cancel running task…");bordered:true;enabled:root.task.canCancel===true;onClicked:root.requestExecution("cancel")}
        }
      }
      Card {
        width:parent.width
        visible:!!root.service.tasksData
        enabled:!root.service.tasksBusy&&!root.service.tasksNeedsRefresh&&!confirmation.visible
        spacing:Style.space(12)
        DetailText {text:qsTr("Automatic triggers (%1)").arg(root.task.triggerCount||0);font.pixelSize:Style.space(18)}
        DetailText {width:parent.width;text:qsTr("Daily/weekly clock times are in the Jellyfin server's local timezone. Intervals and maximum runtimes are seconds. New/edited intervals must be at least 60 seconds. Unknown fields/types or sub-second precision make the entire schedule read-only to avoid losing settings.");color:Commons.Color.muted}
        DetailText {objectName:"tasksScheduleReadOnly";width:parent.width;visible:!root.detail.canEditTriggers;text:String(root.detail.scheduleReadOnlyReason||"");color:Commons.Color.muted}
        Column {
              width:parent.width
          enabled:root.detail.canEditTriggers===true
          spacing:Style.space(12)
          Repeater {
            model:triggerRows
            TaskTrigger {
              required property int index
              required property var model
               width:parent.width
              number:index
              entry:model
              onEdited:(field,value)=>root.editTrigger(index,field,value)
              onRemoved:root.removeTrigger(index)
            }
          }
          Flow {
            width:parent.width
            spacing:Style.space(10)
            Button {objectName:"tasksAddTrigger";text:qsTr("Add trigger");bordered:true;enabled:triggerRows.count<64;onClicked:root.addTrigger()}
            Button {objectName:"tasksSaveSchedule";text:qsTr("Save schedule…");bordered:true;enabled:root.dirty;onClicked:root.requestSchedule()}
            Button {objectName:"tasksDiscard";text:qsTr("Discard / reload");bordered:true;onClicked:root.refresh()}
          }
        }
      }
    }
  }
  component TaskRow: Controls.ItemDelegate {
    id: row
    required property var entry
    readonly property string lastRun:root.lastRunLabel(entry.lastResult)
    readonly property string taskState:root.stateLabel(entry)
    objectName:"tasksEntry_"+entry.id
    text:String(entry.name||qsTr("Unnamed task"))
    Accessible.name:[text,taskState,lastRun].filter(Boolean).join(" · ")
    hoverEnabled:true
    focusPolicy:Qt.StrongFocus
    padding:Style.space(12)
    background:Rectangle {
      radius:Style.space(8)
      color:row.down||row.hovered||row.activeFocus?Commons.Color.settings.selected:"transparent"
      border.width:row.activeFocus?1:0
      border.color:Commons.Color.settings.highlight
    }
    contentItem:RowLayout {
      spacing:Style.space(12)
      Rectangle {
        Layout.preferredWidth:Style.space(32); Layout.preferredHeight:Layout.preferredWidth
        radius:width/2; color:Commons.Color.accent
        Rectangle {
          anchors.centerIn:parent
          width:Style.space(16);height:width;radius:width/2
          color:"transparent";border.color:Commons.Color.settings.actionText
          Rectangle {anchors.horizontalCenter:parent.horizontalCenter;y:Style.space(3);width:1;height:Style.space(5);color:parent.border.color}
          Rectangle {x:parent.width/2;y:Style.space(8);width:Style.space(4);height:1;color:parent.border.color}
        }
      }
      Column {
        Layout.fillWidth:true
        spacing:Style.space(3)
        DetailText {objectName:"tasksRowTitle";width:parent.width;text:row.text;color:Commons.Color.settings.text;font.weight:Font.DemiBold;wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight}
        DetailText {width:parent.width;visible:!!row.taskState;text:row.taskState;color:Commons.Color.settings.highlight;font.pixelSize:Style.space(12);font.weight:Font.DemiBold}
        DetailText {objectName:"tasksRowLastRun";width:parent.width;text:row.lastRun;color:Commons.Color.settings.subtle;font.pixelSize:Style.space(12);wrapMode:Text.Wrap}
      }
      DetailText {text:"›";color:Commons.Color.settings.subtle;font.pixelSize:Style.space(22);Accessible.ignored:true}
    }
  }
  Controls.Dialog {
    id:confirmation
    objectName:"tasksConfirmation"
    parent:Controls.Overlay.overlay
    anchors.centerIn:parent
    width:Math.max(1,Math.min(root.width-Style.space(24),Style.space(620)))
    modal:true
    title:qsTr("Confirm scheduled-task action")
    standardButtons:Controls.Dialog.Yes|Controls.Dialog.No
    closePolicy:Controls.Popup.CloseOnEscape
    contentItem:Column {
      spacing:Style.space(12)
      DetailText {width:parent.width;text:root.confirmationText}
      TextField {id:removeName;objectName:"tasksRemoveName";width:parent.width;visible:root.pendingAction==="schedule.save"&&root.pendingArgs.clearSchedules===true;placeholderText:qsTr("Exact task name")}
    }
    onOpened:if(root.pendingAction==="schedule.save"&&root.pendingArgs.clearSchedules)standardButton(Controls.Dialog.Yes).enabled=Qt.binding(function(){return removeName.text===root.task.name})
    onClosed:standardButton(Controls.Dialog.Yes).enabled=true
    onAccepted:root.submit()
    onRejected:{root.pendingAction="";root.pendingArgs={};root.leaveCallback=null;removeName.text=""}
  }
}
