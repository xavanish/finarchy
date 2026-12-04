import QtQuick
import QtQuick.Controls as Controls
import QtMultimedia
import QtTest 1.0 as Testing
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

ShellRoot {
  id:h
  property int step:0
  property int checks:0
  property int failures:0
  property double since:Date.now()
  property bool busy:false
  property bool captureBusy:false
  property bool probeBusy:false
  property bool probeFailed:false
  property var probeReport:({})
  property double finalPosition:0
  property bool prematureEnd:false
  property string interruptionKind:""
  property string nativeError:""
  property var window:app.data[0]
  property var player:find(window.contentItem,"finarchyPlayer")
  property var media:player?player.data.find(x=>x.objectName==="finarchyMediaPlayer"):null
  property var bar:find(window.contentItem,"finarchyPlaybackSync")
  property var dialog:bar?bar.data.find(x=>typeof x.standardButton==="function"):null
  property var selector:player?find(player,"finarchyQualitySelector"):null
  readonly property string movie:Quickshell.env("FINARCHY_LAB_MOVIE")
  FileView{id:gate;path:Quickshell.env("FINARCHY_LAB_FAULTS")}
  FileView{id:probeState;path:Quickshell.env("FINARCHY_LAB_HLS_STATE")}
  Testing.TestEvent{id:pointer}
  Finarchy.Service{id:service;windowOpen:true}
  Finarchy.App{id:app;service:service;opened:true}
  Connections{target:service;function onPlaybackStopping(){if(h.player){h.finalPosition=h.player.sample().positionMs;h.prematureEnd=h.player.ending;h.nativeError=service.lastError}}}
  Process{
    id:observer
    command:["python3",Quickshell.env("FINARCHY_LAB_HLS_PROBE")]
    stdout:SplitParser{onRead:function(line){h.probeReport=JSON.parse(line)}}
    onExited:function(code,status){h.probeFailed=code!==0;h.probeBusy=false}
  }
  function probe(action){probeReport=({});probeFailed=false;probeBusy=true;probeState.setText(JSON.stringify({action:action,session:service.playing?service.playing.playSessionId:"",finalPosition:finalPosition}));observer.running=true}
  function probeDone(){if(probeBusy)return false;if(probeFailed)throw new Error("Native HLS evidence probe failed; inspect private log");return true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function button(item,text){if(!item)return null;if(item.text===text&&item.visible)return item;for(var c of item.children||[]){var r=button(c,text);if(r)return r}return null}
  function click(item){if(!item||!item.visible||!item.enabled)throw new Error("Native HLS control unavailable");pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0)}
  function pick(index){var item=selector.popup.contentItem.itemAtIndex(index);if(!item)throw new Error("Native quality delegate unavailable");click(item)}
  function verify(ok,label){checks++;console.log((ok?"LAB_OK: ":"LAB_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function clean(){return !service.playbackSyncPending&&!service.playbackSyncError&&service.playbackRecoveryCount===0}
  function paused(){return player&&media&&player.reported&&media.hasVideo&&media.playbackState===MediaPlayer.PausedState}
  function capture(name,target){captureBusy=true;(target||player||bar).grabToImage(function(image){h.verify(image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT")+"/"+name+".png"),"captured actual "+name+" surface");h.captureBusy=false})}
  function finish(){console.log("LAB_RESULT: "+JSON.stringify({checks:checks,failures:failures,platform:Quickshell.env("QT_QPA_PLATFORM"),interruptionKind:interruptionKind}));Qt.quit()}
  Timer{
    interval:100;running:true;repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        var elapsed=Date.now()-h.since
        if(elapsed>60000&&h.step!==99)throw new Error("Native HLS stage "+h.step+" timed out")
        if(h.step===0){
          if(!service.ready)return
          if(!service.configured||service.server!==Quickshell.env("FINARCHY_LAB_SERVER")||service.playbackRecoveryCount)throw new Error("Unexpected native HLS profile")
          h.verify(true,"fresh native HLS profile uses only the isolated lab proxy")
          h.probe("baseline");h.advance(1)
        }else if(h.step===1){
          if(!h.probeDone())return
          service.clientSettings=Object.assign({},service.clientSettings,{defaultVolume:0,autoplayNext:false})
          service.play({id:h.movie,title:"Lab HLS interruption"},true,{quality:"direct",startVolume:0});h.advance(2)
        }else if(h.step===2){
          if(!h.player||!h.player.reported||!h.media||h.media.position<1000)return
          h.click(h.selector);h.advance(3)
        }else if(h.step===3){
          if(!h.selector.popup.visible)return
          h.pick(3);h.advance(4)
        }else if(h.step===4){
          if(!service.playing||service.playing.quality!=="480p"||!h.player||!h.player.reported||!h.media||h.media.position<2500||h.media.playbackState!==MediaPlayer.PlayingState)return
          h.verify(service.playing.playMethod==="Transcode"&&h.media.hasVideo,"real pointer selection explicitly starts decoded 480p HLS, not direct fallback")
          h.verify(!h.player.streamStalled,"advancing healthy native HLS has no false stalled-playback indication")
          h.probe("playing");h.capture("hls-fault-playing");h.advance(5)
        }else if(h.step===5){
          if(h.captureBusy||!h.probeDone())return
          h.verify(h.probeReport.actualServerTranscode&&h.probeReport.bounded480p&&h.probeReport.newEncodersObserved>0,"live own server session and positive FFmpeg observation confirm bounded 480p transcoding")
          gate.setText('{"rejectStop":true,"rejectMedia":true}');h.advance(50)
        }else if(h.step===50){
          if(elapsed<500)return
          h.player.seek(120000);h.advance(6)
        }else if(h.step===6){
          if(!service.playing){
            h.interruptionKind="decoder-error"
            h.verify(!h.prematureEnd&&h.nativeError.indexOf("Playback failed:")===0&&h.finalPosition<600000,"actual HLS decoder failure stops safely rather than falsely completing the movie")
            h.advance(7)
          }else if(elapsed>15000&&h.media){
            console.log("LAB_STATE: "+JSON.stringify({position:h.media.position,status:h.media.mediaStatus,playbackState:h.media.playbackState,bufferProgress:h.media.bufferProgress,lastPosition:h.player.lastPosition,reported:h.player.reported}))
            h.capture("hls-fault-stalled");h.advance(61)
          }
        }else if(h.step===61){
          if(h.captureBusy)return
          var status=h.find(h.player,"finarchyPlaybackStatus")
          if(!h.button(h.player,"Loading video…")&&!(status&&status.visible&&status.text.indexOf("stalled")>=0))throw new Error("Native HLS media interruption has no visible buffering/stall explanation")
          h.interruptionKind="visible-stall"
          h.verify(true,"interrupted HLS visibly explains the stalled playback")
          h.click(h.find(h.player,"finarchyPlayerBackButton"));h.advance(7)
        }else if(h.step===7){
          if(service.playbackRecoveryCount!==1||!h.bar||!h.bar.visible||!service.playbackSyncError)return
          h.verify(!service.playing&&!h.player&&!h.prematureEnd,"failed HLS stop remains one explicit recovery with no silent completion")
          h.probe("held");h.capture("hls-fault-warning",h.bar);h.advance(8)
        }else if(h.step===8){
          if(h.captureBusy||!h.probeDone())return
          h.verify(h.probeReport.finalSamplePersisted&&h.probeReport.noPrematureCompletion,"private held HLS journal retains the actual final native sample, not movie duration")
          gate.setText('{"rejectStop":false,"rejectMedia":false}')
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(9)
        }else if(h.step===9){
          if(!h.dialog||!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.dialog.contentItem.text.indexOf("newer watch progress")>=0,"real HLS Retry opens the overwrite warning")
          h.click(h.dialog.standardButton(Controls.Dialog.Cancel));h.advance(10)
        }else if(h.step===10){
          if(elapsed<500)return
          h.verify(service.playbackRecoveryCount===1&&!service.playing,"Cancel keeps HLS recovery and does not restart video")
          service.play({id:h.movie,title:"Lab HLS recovery"},false,{quality:"480p",startPaused:true,startVolume:0});h.advance(11)
        }else if(h.step===11){
          if(elapsed<500)return
          h.verify(!service.playing&&!h.player&&service.playbackRecoveryCount===1,"HLS Resume is gated while the previous final save is held")
          h.probe("gate");h.advance(12)
        }else if(h.step===12){
          if(!h.probeDone())return
          h.verify(h.probeReport.heldJournalUnchanged&&h.probeReport.entireServerUserDataUnchanged,"Cancel and queued HLS Resume preserve both checkpoint bytes and full server watch data")
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(13)
        }else if(h.step===13){
          if(!h.dialog||!h.dialog.visible)return
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(14)
        }else if(h.step===14){
          if(!h.clean()||!h.paused()||service.playing.quality!=="480p")return
          h.verify(Math.abs(h.player.sample().positionMs-h.finalPosition)<1500,"confirmed HLS Retry saves before queued paused Resume restores the final position")
          h.probe("resumed");h.capture("hls-fault-resumed");h.advance(15)
        }else if(h.step===15){
          if(h.captureBusy||!h.probeDone()||elapsed<2500)return
          h.verify(h.paused()&&!h.player.watchStreamProgress&&!h.player.streamStalled,"intentionally paused recovered HLS remains paused with no false stall warning")
          h.verify(h.probeReport.actualServerTranscode&&h.probeReport.activeNativeRecordVerified,"fresh server history and newly acknowledged HLS session are verified; old encoder exited")
          h.player.togglePause();h.advance(151)
        }else if(h.step===151){
          if(!h.media||h.media.playbackState!==MediaPlayer.PlayingState||h.media.position<h.finalPosition+1200)return
          h.verify(h.media.hasVideo&&!h.player.streamStalled,"recovered 480p HLS actually advances again when Play is pressed")
          h.player.togglePause();h.advance(152)
        }else if(h.step===152){
          if(!h.paused())return
          gate.setText('{"rejectStop":true,"rejectMedia":false}');h.advance(150)
        }else if(h.step===150){
          if(elapsed<500)return
          h.click(h.selector);h.advance(16)
        }else if(h.step===16){
          if(!h.selector.popup.visible)return
          h.pick(0);h.advance(17)
        }else if(h.step===17){
          if(service.playbackRecoveryCount!==1||!h.bar||!h.bar.visible)return
          h.verify(!service.playing&&!h.player&&service.transitioningNext&&service._playAfterSync&&service._playAfterSync.options.quality==="direct","actual Direct quality selection waits behind the failed HLS stop acknowledgement")
          h.probe("transition-held");h.capture("hls-transition-held",h.bar);h.advance(18)
        }else if(h.step===18){
          if(h.captureBusy||!h.probeDone())return
          h.verify(h.probeReport.finalSamplePersisted,"quality replacement persists its own actual paused HLS final sample")
          gate.setText('{"rejectStop":false,"rejectMedia":false}')
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(19)
        }else if(h.step===19){
          if(!h.dialog||!h.dialog.visible)return
          h.click(h.dialog.standardButton(Controls.Dialog.Cancel));h.advance(20)
        }else if(h.step===20){
          if(elapsed<700)return
          h.verify(!service.playing&&service.playbackRecoveryCount===1,"Cancel cannot bypass HLS-to-direct transition gating")
          h.probe("transition-gate");h.advance(21)
        }else if(h.step===21){
          if(!h.probeDone())return
          h.verify(h.probeReport.heldJournalUnchanged&&h.probeReport.entireServerUserDataUnchanged,"unconfirmed quality transition leaves journal and fresh entire server history unchanged")
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(22)
        }else if(h.step===22){
          if(!h.dialog||!h.dialog.visible)return
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(23)
        }else if(h.step===23){
          if(!h.clean()||!h.paused()||service.playing.quality!=="direct")return
          h.verify(service.playing.playMethod!=="Transcode"&&Math.abs(h.player.sample().positionMs-h.finalPosition)<1500,"confirmed final save precedes direct replacement with pause and position retained")
          h.verify(!h.player.watchStreamProgress&&!h.player.streamStalled,"direct replacement does not run an HLS stalled-clock watcher")
          h.probe("direct");h.capture("hls-fault-direct");h.advance(24)
        }else if(h.step===24){
          if(h.captureBusy||!h.probeDone())return
          h.verify(h.probeReport.observedEncodersGone&&h.probeReport.newEncodingProcessesRemaining===0,"both observed HLS encoder lifetimes end without process kills or cache deletion")
          h.player.togglePause();h.advance(25)
        }else if(h.step===25){
          if(!h.media||h.media.playbackState!==MediaPlayer.PlayingState||h.media.position<h.finalPosition+1000)return
          h.verify(h.media.hasVideo,"direct replacement actually plays after HLS recovery and transition")
          service.stop();h.advance(26)
        }else if(h.step===26){
          if(!h.clean())return
          h.probe("final");h.advance(27)
        }else if(h.step===27){
          if(!h.probeDone())return
          h.verify(h.probeReport.noPersistedCheckpoint&&h.probeReport.ownSessionNotPlaying&&h.probeReport.finalServerPositionVerified&&h.probeReport.observedEncodersGone,"final acknowledged native sample, empty journal, stopped own session and encoder cleanup are verified")
          h.finish()
        }else if(h.step===99){
          if(elapsed>15000||(!service.playing&&!service.playbackSyncPending))h.finish()
        }
      }catch(error){h.verify(false,String(error));gate.setText('{"rejectStop":false,"rejectMedia":false}');if(service.playing)service.stop();h.advance(99)}finally{h.busy=false}
    }
  }
}
