import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "ui" as Finarchy

ShellRoot {
  id:test
  property int stops:0
  property bool advanced:false
  property bool pausedAgain:false
  property bool discovered:false
  property int stage:0
  property real start:0
  readonly property bool mpv:Quickshell.env("FINARCHY_TEST_DESKTOP_MPV")==="1"
  readonly property string dir:Quickshell.env("FINARCHY_TEST_DIR")
  Finarchy.Service {
    id:fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    clientSettings:({desktopMedia:false,keepAwake:true,seekForward:1,seekBack:1})
    playing:({url:"file://"+test.dir+"/sample.mp4",title:"Sensitive test title",playSessionId:"secret-id",
      itemId:"abc",type:"Movie",advanced:test.mpv,playMethod:"DirectPlay",positionMs:1000,startPaused:true,
      startVolume:0,startMuted:true,reportProgress:false,selectedSubtitle:-1,subtitles:[]})
    function call(method,args,callback) {
      if (method==="stop") { test.stops++; callback({},"") }
      if (method==="play") console.error("ERROR: unexpected play")
    }
  }
  Finarchy.App { id:app; service:fixture; opened:true }
  Timer {
    interval:50; running:true; repeat:true
    onTriggered:{
      const d=app.desktopPlayback
      if (!d.current)return
      const desktop=Mpris.players.values.find(p=>p.identity==="Finarchy")
      if (desktop?.canTogglePlaying && desktop.trackTitle==="Finarchy" && desktop.isPlaying)test.discovered=true
      if (test.stage===0) {
        if (!d.timing.canSeek || !d.paused)return
        if (Quickshell.env("FINARCHY_TEST_MONITOR") && d.player.Screen.name!==Quickshell.env("FINARCHY_TEST_MONITOR"))
          console.error("ERROR: unexpected test monitor")
        if (d.mediaEnabled || d.keepAwake || !d.paused)console.error("ERROR: initial desktop state")
        test.start=d.timing.positionMs
        fixture.desktopControl("forward")
        test.stage++
      } else if (test.stage===1) {
        if(Math.abs(d.timing.positionMs-test.start-1000)>100)return
        fixture.desktopControl("back")
        test.stage++
      } else if (test.stage===2) {
        if(Math.abs(d.timing.positionMs-test.start)>100)return
        fixture.clientSettings=Object.assign({},fixture.clientSettings,{desktopMedia:true})
        d.receive({},'{"action":"Stop"}')
        d.receive(fixture.playing,'{"action":"Seek","ms":-1}')
        if (!fixture.playing || d.timing.positionMs<0)console.error("ERROR: stale or invalid command")
        test.stage++
        probe.running=true
      }
      if(d.keepAwake && !d.paused)test.advanced=true
      if(test.advanced && !d.keepAwake && d.paused)test.pausedAgain=true
    }
  }
  Process {
    id:probe
    command:["/usr/bin/python3","-I",test.dir+"/desktop.py"]
    stderr:SplitParser {onRead:line=>console.log(line)}
    onExited:code=>{
      if (code || fixture.playing || fixture.desktopStatus || test.stops!==1 ||
          !test.advanced || !test.pausedAgain || !test.discovered || app.desktopPlayback.connected)
        console.error("ERROR: desktop integration",code,test.stops,test.advanced,test.pausedAgain,test.discovered)
      else console.log("DESKTOP_DONE",test.mpv?"mpv":"Qt",Quickshell.env("FINARCHY_TEST_MONITOR"))
      Qt.quit()
    }
  }
  Timer {interval:15000;running:true;onTriggered:{console.error("ERROR: desktop deadline");Qt.quit()}}
}
