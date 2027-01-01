import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id:test
  property int step:0
  property var sent:[]
  function episode(id,played) {
    return {id:id,type:"Episode",title:"Crossing · "+id,played:played,offlineSeason:"abc",offlineNumber:({aa:1,bb:2,cc:10})[id],url:"private"}
  }
  function saved(id,minutes,overrides) {
    return Object.assign({id:id,type:"Episode",bytes:1000,title:"Crossing · "+id,intact:true,
      completed:false,durationMs:minutes*60000,positionMs:0},overrides)
  }
  function find(item,name) {
    if(item.objectName===name)return item
    for(const child of item.children || []) {
      const match=find(child,name)
      if(match)return match
    }
    return null
  }
  function check(condition,label) {
    if(!condition){console.error("ERROR: "+label);Qt.quit()}
    else console.log("PASS: "+label)
  }
  function capture(popup,name) {
    if(Quickshell.env("FINARCHY_TEST_OUTPUT"))popup.contentItem.grabToImage(r=>r.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/"+name+".png"))
  }
  Finarchy.Service {
    id:fixture
    backendEnabled:false;configured:true;ready:true;windowOpen:true
    userId:"aaa";server:"https://synthetic.invalid"
    function call(method,args,callback) {
      if(method==="offline" || method==="play")test.sent=test.sent.concat([args])
    }
  }
  FloatingWindow {
    visible:true;implicitWidth:910;implicitHeight:760;title:"Finarchy"
    Finarchy.Details {id:page;anchors.fill:parent;service:fixture}
    Finarchy.Downloads {id:downloads;service:fixture}
  }
  Timer {
    interval:260;running:true;repeat:true
    onTriggered:{
      const store=fixture.downloads,picker=page.seasonPicker
      const pick=name=>test.find(picker.contentItem,name)
      const control=name=>test.find(downloads.contentItem,name)
      switch(test.step) {
      case 0:
        if(Quickshell.env("FINARCHY_BENCH_SEASON")) {
          const season={id:"abc",type:"Season",children:Array.from({length:200},(_,i)=>test.episode((i+1000).toString(16),false))}
          store.items=Array.from({length:250},(_,i)=>test.saved(i.toString(16),45))
          const samples=[]
          for(let n=0;n<11;n++) {
            const start=Date.now()
            const count=store.candidates(season).length
            samples.push(Date.now()-start)
            if(count!==200)throw new Error("Missing eligible episodes")
          }
          console.log("Season picker median ms",samples.sort((a,b)=>a-b)[5])
        }
        if(Quickshell.env("FINARCHY_TEST_MONITOR"))test.check(page.Screen.name===Quickshell.env("FINARCHY_TEST_MONITOR"),"monitor "+page.Screen.name)
        store.paused=true
        store.items=[test.saved("dd",15)]
        fixture.detail={id:"abc",title:"Crossing · Season 1",type:"Season",isFolder:true,children:[
          test.episode("cc",false),test.episode("bb",true),test.episode("aa",false),test.episode("dd",false),
          test.episode("A-A",false),{id:"ff",type:"Episode",title:"Unavailable"}]}
        break
      case 1:
        test.find(page,"chooseOfflineEpisodes").clicked()
        break
      case 2:
        test.check(picker.visible && picker.choices.length===3,"exclude duplicates, denied and saved episodes")
        pick("selectUnwatched").clicked()
        test.check(picker.selected.join(",")==="aa,cc" && !store.waiting.length,"selection before confirmation")
        test.capture(picker,"season")
        break
      case 3:
        pick("pickEpisodebb").clicked()
        test.check(!store.enqueueEpisodes("other","abc",["aa"]) && !store.enqueueEpisodes(store.account,"abc",["dd"]),"reject stale account and saved IDs")
        pick("confirmEpisodes").clicked()
        test.check(downloads.visible && store.waiting.map(i=>i.id).join(",")==="aa,bb,cc","confirmed season order, pause preserved")
        test.check(!test.sent.length && !JSON.stringify(store.waiting).includes("private"),"no transfer or URL in paused queue")
        store.paused=false
        store.advance()
        test.check(test.sent.length===1 && test.sent[0].expectedSeason==="abc" && !("subtitleIndex" in test.sent[0]),"single dispatch with per-episode subtitle default")
        store.finish("aa","Failed")
        store.retry("aa")
        test.check(store.waiting[2].expectedSeason==="abc","retry preserves season guard")
        store.busy=false;store.waiting=[];test.sent=[]
        store.items=[test.saved("aa",75,{positionMs:30*60000,subtitleCount:1}),test.saved("bb",50),
          test.saved("cc",45,{externalSubtitle:true}),test.saved("dd",5,{conflict:{played:false,ticks:0},pending:true}),
          test.saved("ee",5,{completed:true}),test.saved("ff",2,{completed:true,pending:true}),
          test.saved("ab",0),test.saved("ac",1,{intact:false}),test.saved("ad",1,{completed:true,syncing:true})]
        control("downloadFilter").currentIndex=4
        break
      case 4:
        test.check(downloads.rows.map(i=>i.id).join(",")==="aa,cc" && downloads.plannedMinutes===90,"remaining time and exact budget, skipping long title")
        test.capture(downloads,"plan")
        break
      case 5:
        control("tripBudget").currentIndex=4
        test.check(downloads.plannedMinutes===140 && downloads.rows.length===3,"exclude unknown runtime, conflicts and damaged copies")
        control("tripCaptions").currentIndex=1
        test.check(downloads.plannedMinutes===90,"embedded or saved external captions")
        control("tripBudget").currentIndex=0
        test.check(downloads.rows.length===0,"nothing fits")
        control("downloadFilter").currentIndex=2
        test.check(downloads.reviewBytes===1000 && downloads.rows.length===1 && !test.sent.length,"review excludes pending and syncing copies without removing anything")
        downloads.close()
        break
      case 6:
        store.items=[]
        store.waiting=Array.from({length:23},(_,n)=>({id:"ee"+n,title:"Waiting "+n,queued:true}))
        picker.open()
        break
      case 7:
        pick("selectUnwatched").clicked()
        test.check(picker.selected.length===1 && !store.enqueueEpisodes(store.account,"abc",["aa","bb"]),"selection respects remaining queue capacity")
        fixture.userId="bbb"
        test.check(!picker.visible && !picker.selected.length && !store.queueBusy,"switch clears picker and queue")
        console.log("TRIP_DONE")
        Qt.quit()
      }
      test.step++
    }
  }
  Timer {interval:9000;running:true;onTriggered:{console.error("ERROR: trip deadline",test.step);Qt.quit()}}
}
