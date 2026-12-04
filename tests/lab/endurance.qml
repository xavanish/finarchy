import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

// Real-time, rate-1 playback. No seeks, clock jumps, fake frames or sample injection.
ShellRoot {
  id: h
  property int step: 0
  property int checks: 0
  property int failures: 0
  property int frames: 0
  property double started: 0
  property double lastCheck: 0
  property double lastPosition: 0
  property int lastFrames: 0
  property double since: Date.now()
  property bool captureBusy: false
  property double captureStarted: 0
  property string captureName: ""
  property bool busy: false
  property bool probeBusy: false
  property bool probeFailed: false
  property var probeReport: ({})
  readonly property string quality: Quickshell.env("FINARCHY_LAB_ENDURANCE_QUALITY")
  FileView {id:probeState;path:Quickshell.env("FINARCHY_LAB_OUTPUT")+"/endurance-state.private.json"}
  Process {
    id:observer;command:["python3",Quickshell.env("FINARCHY_LAB_ENDURANCE_PROBE")]
    stdout:SplitParser {onRead:function(line){h.probeReport=JSON.parse(line)}}
    onExited:function(code,status){h.probeFailed=code!==0;h.probeBusy=false}
  }
  function probe(action) {
    probeReport=({});probeFailed=false;probeBusy=true
    probeState.setText(JSON.stringify({action:action,session:service.playing?service.playing.playSessionId:"",finalPosition:lastPosition}))
    observer.running=true
  }
  function probeDone(){if(probeBusy)return false;if(probeFailed)throw new Error("Endurance read-only evidence probe failed");return true}
  property var window: app.data[0]
  property var player: find(window.contentItem,"finarchyPlayer")
  property var media: player ? player.data.find(x=>x.objectName==="finarchyMediaPlayer") : null
  property var video: find(player,"finarchyVideoOutput")
  readonly property int goalMs: Number(Quickshell.env("FINARCHY_LAB_ENDURANCE_SECONDS"))*1000
  function find(item,name) {if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function verify(ok,label) {checks++;console.log((ok?"LAB_OK: ":"LAB_FAIL: ")+label);if(!ok)failures++}
  function advance(n) {step=n;since=Date.now()}
  function clean() {return !service.playbackSyncPending&&!service.playbackSyncError&&service.playbackRecoveryCount===0}
  function capture(name) {
    captureBusy=true;captureStarted=Date.now();captureName=name
    var scheduled=player.grabToImage(function(image){h.verify(image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT")+"/"+name+".png"),"captured actual "+name+" picture");h.captureBusy=false})
    console.log("LAB_CAPTURE_REQUEST: "+JSON.stringify({name:name,scheduled:scheduled,windowVisible:window.visible,windowActive:window.active}))
    if(!scheduled) {
      captureBusy=false;throw new Error("Native capture could not be scheduled: "+name)
    }
  }
  function finish() {console.log("LAB_RESULT: "+JSON.stringify({checks:checks,failures:failures,platform:Quickshell.env("QT_QPA_PLATFORM"),quality:quality,elapsedMs:Date.now()-started,videoFrames:frames,goalMs:goalMs}));Qt.quit()}
  Finarchy.Service { id: service; windowOpen: true }
  Finarchy.App { id: app; service: service; opened: true }
  Connections {target:h.video?h.video.videoSink:null;function onVideoFrameChanged(){h.frames++}}
  Timer {
    interval: 250; running:true; repeat:true
    onTriggered: {
      if(h.busy)return
      h.busy=true
      try {
        if(h.step<99&&h.captureBusy&&Date.now()-h.captureStarted>5000) {
          console.log("LAB_CAPTURE_DIAGNOSTIC: "+JSON.stringify({name:h.captureName,windowVisible:h.window.visible,windowActive:h.window.active,position:h.media?h.media.position:-1}))
          throw new Error("Native capture deadline exceeded: "+h.captureName)
        }
        if(h.step<99 && (service.lastError || service.playbackSyncError || service.playbackRecoveryCount>0)) {
          console.log("LAB_DIAGNOSTIC: "+JSON.stringify({lastError:service.lastError,syncError:service.playbackSyncError,recovery:service.playbackRecoveryCount,position:h.media?h.media.position:-1}))
          throw new Error("Endurance playback/reporting error")
        }
        if(h.step===0) {
          if(Date.now()-h.since>30000)throw new Error("Endurance startup timed out")
          if(!service.ready)return
          if(!service.configured || service.server!==Quickshell.env("FINARCHY_LAB_SERVER"))throw new Error("Wrong endurance profile")
          service.clientSettings=Object.assign({},service.clientSettings,{defaultVolume:0,autoplayNext:false})
          h.probe("baseline");h.advance(10)
        } else if(h.step===10) {
          if(Date.now()-h.since>30000)throw new Error("Endurance baseline timed out")
          if(!h.probeDone())return
          h.verify(h.probeReport.idleEncoderBaseline,"fresh owned profile and idle isolated encoder baseline verified")
          service.play({id:Quickshell.env("FINARCHY_LAB_MOVIE"),title:"Lab endurance — real-time test"},true,{quality:h.quality,startVolume:0});h.advance(1)
        } else if(h.step===1) {
          if(Date.now()-h.since>30000)throw new Error("Endurance decode timed out")
          if(!h.media || !h.player.reported || h.media.position<1000 || h.frames<10)return
          h.verify(h.media.playbackRate===1 && service.playing.quality===h.quality && (service.playing.playMethod==="Transcode")===(h.quality==="480p"),"endurance uses the explicit requested method at normal speed, no direct fallback")
          h.probe("playing");h.advance(11)
        } else if(h.step===11) {
          if(Date.now()-h.since>30000)throw new Error("Endurance active observation timed out")
          if(!h.probeDone())return
          h.verify(h.probeReport.ownActiveJournalVerified && (h.quality!=="480p" || h.probeReport.actualServerTranscode&&h.probeReport.bounded480p&&h.probeReport.observedEncoders>0),"own journal and live bounded HLS/encoder evidence verified when requested")
          h.started=Date.now();h.lastCheck=h.started;h.lastPosition=h.media.position;h.lastFrames=h.frames
          h.capture("endurance-start");h.advance(2)
        } else if(h.step===2) {
          if(Date.now()-h.started>h.goalMs+45000)throw new Error("Endurance clock stalled")
          if(Date.now()-h.lastCheck>=60000) {
            var wall=Date.now()-h.lastCheck,delta=h.media.position-h.lastPosition,frameDelta=h.frames-h.lastFrames
            h.verify(h.media.playbackState===MediaPlayer.PlayingState && h.media.playbackRate===1 && !h.player.streamStalled,"continuous normal-speed playback at minute "+Math.floor((Date.now()-h.started)/60000))
            h.verify(delta>=wall-5000 && delta<=wall+5000 && frameDelta>0,"media clock and real decoded frames advance at minute "+Math.floor((Date.now()-h.started)/60000))
            console.log("LAB_METRIC: "+JSON.stringify({elapsedMs:Date.now()-h.started,positionMs:h.media.position,frames:h.frames,framesInInterval:frameDelta,clockDeltaMs:delta,wallDeltaMs:wall}))
            h.lastCheck=Date.now();h.lastPosition=h.media.position;h.lastFrames=h.frames
          }
          if(Date.now()-h.started>=h.goalMs && h.media.position>=h.goalMs) {
            h.verify(h.frames>=h.goalMs/1000,"decoded frames continued throughout the real-time endurance interval")
            var tailWall=Date.now()-h.lastCheck,tailDelta=h.media.position-h.lastPosition
            h.verify(h.media.playbackState===MediaPlayer.PlayingState&&!h.player.streamStalled&&Math.abs(tailDelta-tailWall)<5000&&(tailWall<1000||h.frames>h.lastFrames),"final interval retains advancing media clock and decoded frames")
            h.capture("endurance-end");h.advance(3)
          }
        } else if(h.step===3) {
          if(h.captureBusy)return
          h.lastPosition=h.player.sample().positionMs
          service.stop();h.advance(4)
        } else if(h.step===4) {
          if(Date.now()-h.since>20000)throw new Error("Endurance final save did not acknowledge")
          if(!h.clean())return
          h.verify(!service.playing,"endurance final stop acknowledged without recovery")
          service.call("details",{itemId:Quickshell.env("FINARCHY_LAB_MOVIE")},function(result,error){
            var data=result?result.userData||{}:{}
            // Jellyfin normally clears resume position when its completion threshold
            // is crossed. Record that result rather than falsely calling it data loss.
            h.verify(!error && (data.Played===true || Math.abs(Number(data.PlaybackPositionTicks)/10000-h.lastPosition)<1000),"fresh server data confirms saved endurance position or server-policy completion")
            console.log("LAB_SERVER_FINAL: "+JSON.stringify({played:data.Played===true,positionMs:Number(data.PlaybackPositionTicks)/10000,sampledPositionMs:h.lastPosition}))
            h.probe("final");h.advance(6)
          });h.advance(5)
        } else if(h.step===5) {
          if(Date.now()-h.since>15000)throw new Error("Endurance server verification timed out")
        } else if(h.step===6) {
          if(Date.now()-h.since>30000)throw new Error("Endurance final evidence timed out")
          if(!h.probeDone())return
          h.verify(h.probeReport.ownSessionStopped&&h.probeReport.noJournal&&h.probeReport.finalServerVerified&&h.probeReport.observedEncodersGone,"own session stopped, final server save verified, journal and observed encoders gone")
          h.finish()
        } else if(h.step===99) {
          if(!service.playing&&!service.playbackSyncPending || Date.now()-h.since>15000)h.finish()
        }
      } catch(error) {
        h.verify(false,String(error));if(service.playing)service.stop();h.advance(99)
      } finally {h.busy=false}
    }
  }
}
