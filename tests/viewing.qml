import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id:test
  property int step:0
  property var calls:[]
  property var pending:null
  readonly property string dir:Quickshell.env("FINARCHY_TEST_DIR")
  property bool narrow:false
  function find(item,name) {
    if(!item || item.objectName===name)return item
    for (const child of item.children || []) {
      const match=find(child,name)
      if(match)return match
    }
    return null
  }
  function check(condition,label) {
    if (!condition) {console.error("ERROR: "+label);Qt.quit()}
    else console.log("PASS: "+label)
  }
  function sample() {
    return {limited:true,periods:[7,30,90].map(days=>{
      const activity=Array.from({length:days},(_,n)=>[0,2,1,0,4,0,2][n%7])
      const total=activity.reduce((a,b)=>a+b,0)
      return {days:days,movies:4,episodes:total-4,activeDays:activity.filter(n=>n>0).length,
        runtimeMinutes:total*42,unknownRuntime:1,favorites:3,activity:activity,
        genres:[{name:"Drama",count:7},{name:"Mystery",count:4},{name:"Adventure",count:3}],
        series:[{name:"The Long Road",count:5},{name:"Harbor",count:3}],
        recent:[{id:"abc",type:"Movie",title:"<b>Fictional movie</b>",daysAgo:1}]}
    })}
  }
  Finarchy.Service {
    id:fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    server:"https://synthetic.invalid";userId:"abc"
    function call(method,params,callback) {
      if (method==="viewingInsights" || method==="details" || method==="play")
        test.calls=test.calls.concat([{method:method,params:params,callback:callback}])
    }
  }
  FloatingWindow {
    id:window
    title:"Finarchy"
    visible:true;implicitWidth:980;implicitHeight:830
    Finarchy.Home {
      id:home;anchors.centerIn:parent;service:fixture
      width:test.narrow?Math.min(parent.width,420):parent.width
      height:test.narrow?Math.min(parent.height,480):parent.height
    }
  }
  Timer {
    interval:250; running:true; repeat:true
    onTriggered:{
      const popup=home.insights
      const button=test.find(home,"homeViewing")
      const last=()=>test.calls[test.calls.length-1]
      switch(test.step) {
      case 0:
        if(Quickshell.env("FINARCHY_TEST_MONITOR"))test.check(home.Screen.name===Quickshell.env("FINARCHY_TEST_MONITOR"),"monitor "+home.Screen.name)
        test.check(test.calls.length===0,"opening Home makes no history read")
        button.clicked()
        break
      case 1:
        test.check(popup.busy && last().method==="viewingInsights" && !Object.keys(last().params).length,"explicit account-scoped request")
        last().callback(test.sample(),"")
        break
      case 2:
        test.check(popup.stats.days===30 && popup.peak===4 && test.find(popup.contentItem,"viewingActivity").width>500,"30-day activity overview")
        if(Quickshell.env("FINARCHY_TEST_OUTPUT"))popup.contentItem.grabToImage(r=>r.saveToFile(test.dir+"/viewing.png"))
        break
      case 3:
        test.find(popup.contentItem,"viewingDays7").clicked()
        test.check(popup.total===9 && test.calls.length===1,"week filter runs locally")
        test.narrow=true
        break
      case 4:
        test.find(popup.contentItem,"viewingDays90").clicked()
        test.check(popup.stats.days===90 && popup.width<=420 && test.calls.length===1,"narrow 90-day layout")
        popup.load()
        test.check(!popup.snapshot,"refresh clears displayed data")
        last().callback(null,"offline")
        test.check(popup.failed && !popup.busy,"failure permits retry")
        popup.load()
        last().callback({periods:[7,30,90].map(days=>({days:days,movies:0,episodes:0,activity:Array(days).fill(0),unknownRuntime:0,runtimeMinutes:0,activeDays:0,genres:[],series:[],recent:[],favorites:0}))},"")
        test.check(!popup.total && !popup.failed,"empty history is distinct from failure")
        popup.close()
        break
      case 5:
        test.check(!popup.snapshot && popup.period===1,"close clears private history")
        button.clicked()
        break
      case 6:
        test.pending=last()
        fixture.userId="def"
        test.pending.callback(test.sample(),"")
        test.check(!popup.visible && !popup.snapshot,"account switch rejects delayed response")
        button.clicked()
        break
      case 7:
        last().callback(test.sample(),"")
        break
      case 8:
        test.find(popup.contentItem,"viewingDetails").clicked()
        test.check(!popup.visible && !popup.snapshot && last().method==="details" && last().params.itemId==="abc" &&
          !test.calls.some(x=>x.method==="play"),"Details opens the selected item without starting playback")
        console.log("VIEWING_DONE")
        Qt.quit()
      }
      test.step++
    }
  }
  Timer {interval:9000;running:true;onTriggered:{console.error("ERROR: viewing deadline",test.step);Qt.quit()}}
}
