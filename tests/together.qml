import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  readonly property string path: Quickshell.env("FINARCHY_TEST_DIR")
  readonly property string movie: "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
  function check(value,label) {
    if (!value) throw new Error(label)
    console.log("PASS: "+label)
  }
  function find(item,name) {
    if (item.objectName===name) return item
    for (var child of item.children || []) {
      var found=find(child,name)
      if (found) return found
    }
    return null
  }
  component Viewer: Finarchy.Service {
    id: viewer
    required property string who
    readonly property string home: test.path+"/"+who
    property bool online:false
    property bool disconnected:false
    property int stops:0
    property int starts:0
    property var sent: []
    backendEnabled:false; ready:true; configured:true; windowOpen:true
    userId:who; userName:who; server:"http://127.0.0.1"
    clientSettings:({defaultVolume:0})
    Process {
      id: transport
      command:["/usr/bin/env","-i","PATH="+viewer.home,"HOME="+viewer.home,
               "XDG_DATA_HOME="+viewer.home,"XDG_CONFIG_HOME="+viewer.home,Quickshell.env("FINARCHY_SYNC_BIN")]
      running:true
      stdinEnabled:true
      onStarted:viewer.online=true
      stdout:SplitParser {
        onRead:line=>{
          var msg=JSON.parse(line)
          if (msg.method==="syncplay" && msg.params.event==="closed") viewer.disconnected=true
          viewer.handleLine(line)
        }
      }
    }
    function call(method,params,callback) {
      if (method==="syncplay") {
        sent.push(params.action)
        var id=String(++viewer._nextId)
        if (callback) viewer._pending[id]=callback
        transport.write(JSON.stringify({id:id,method:method,params:params})+"\n")
      } else if (method==="play") {
        test.check(params.itemId===test.movie && params.startPaused && params.quality==="direct",who+" primes the shared title paused")
        callback({itemId:test.movie,title:"Synthetic",type:"Movie",playSessionId:who,playMethod:"DirectPlay",
          durationMs:40000,positionMs:9000,startMuted:true,reportProgress:true,selectedSubtitle:-1,
          url:"file://"+test.path+"/transport.mp4"},"")
      } else if (method==="stop") {
        stops++
        test.check(params.playSessionId===who && params.positionMs>=7900,who+" captures final progress")
      } else if (method==="playback" && params.action==="start") starts++
    }
  }
  Viewer { id:host; who:"host"; detail:({id:test.movie,title:"Synthetic",type:"Movie"}) }
  Viewer { id:guest; who:"guest" }
  Finarchy.App { id:a; service:host; opened:true }
  Finarchy.App { id:b; service:guest; opened:true }
  Timer {
    interval:80; running:true; repeat:true
    onTriggered:{
      var one=a.data[0].contentItem, two=b.data[0].contentItem
      var p=test.find(one,"finarchyPlayer"), q=test.find(two,"finarchyPlayer")
      var u=p && p.playbackMedia, v=q && q.playbackMedia
      if (host.notice || guest.notice) throw new Error(host.notice+" "+guest.notice)
      switch(test.step) {
      case 0:
        if (!host.online || !guest.online) return
        test.find(one,"finarchyHostGroup").clicked()
        break
      case 1:
        test.find(a.togetherPopup.contentItem,"syncGroupName").text="Movie night"
        test.find(a.togetherPopup.contentItem,"syncStart").clicked()
        break
      case 2:
        if (!p || !host.sent.includes("ready")) return
        test.check(!a.desktopPlayback.solo && !a.desktopPlayback.mediaEnabled,"no solo desktop commands during group playback")
        p.sessionControls.arm(5)
        p.sessionControls.setRate(2)
        p.sessionControls.startSection()
        test.check(!p.sessionControls.solo && !p.sessionControls.deadline && u.playbackRate===1 &&
          p.sessionControls.markA<0,"solo controls cannot change group playback")
        test.check(Math.abs(host.together.offset-2000)<300 && u.position<500,"server clock offset and queue position override individual resume")
        test.find(two,"finarchyJoinGroup").clicked()
        break
      case 3:
        if (!guest.together.groups.length) return
        guest.together.start(null,"",guest.together.groups[0].GroupId)
        break
      case 4:
        if (!v || u.position<700 || v.position<700) return
        test.check(Math.abs(u.position-v.position)<350 && host.together.members.length===2,"two players advance together and ignore a different playlist item")
        q.togglePause()
        break
      case 5:
        if (u.playing || v.playing || Math.abs(v.position-1500)>200) return
        test.check(Math.abs(u.position-v.position)<200 && !host.sent.includes("pause"),"guest pause reaches both without echo")
        p.seek(8000)
        break
      case 6:
        if (u.position<8400 || v.position<8400) return
        test.check(Math.abs(u.position-v.position)<350 && !guest.sent.includes("seek"),"host seek, readiness and synchronized resume")
        test.find(two,"finarchyLeaveGroup").clicked()
        break
      case 7:
        if (!guest.disconnected || host.together.members.length!==1) return
        test.check(u.playing && !guest.playing && guest.stops===1,"leaving does not stop the other participant")
        host.stop()
        break
      case 8:
        if (!host.disconnected) return
        test.check(host.starts===1 && guest.starts===1 && host.stops===1,"one playback lifecycle per device")
        console.log("TOGETHER_DONE")
        Qt.quit()
        return
      }
      test.step++
    }
  }
  Timer { interval:18000;running:true;onTriggered:{console.error("ERROR: timeout step",test.step,host.together.status,guest.together.status);Qt.quit()} }
}
