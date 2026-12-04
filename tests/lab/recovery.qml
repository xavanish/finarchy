import QtQuick
import QtQuick.Controls as Controls
import QtMultimedia
import QtTest 1.0 as Testing
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

// Real Service/App/Player/backend/Qt/Jellyfin. Only the owned proxy injects failure.
ShellRoot {
  id: h
  property int step: 0
  property int checks: 0
  property int failures: 0
  property double since: Date.now()
  property bool busy: false
  property bool captureBusy: false
  property bool readBusy: false
  property double finalPosition: 0
  readonly property bool discarding: Quickshell.env("FINARCHY_LAB_RECOVERY_ACTION")==="discard"
  property bool auditBusy: false
  property bool auditFailed: false
  property var auditSnapshot: ({})
  property string heldDigest: ""
  property string serverBeforeDiscard: ""
  property var window: app.data[0]
  property var player: find(window.contentItem,"finarchyPlayer")
  property var media: player ? player.data.find(x=>x.objectName==="finarchyMediaPlayer") : null
  property var bar: find(window.contentItem,"finarchyPlaybackSync")
  property var dialog: bar ? bar.data.find(x=>typeof x.standardButton==="function") : null
  readonly property string movie: Quickshell.env("FINARCHY_LAB_MOVIE")
  FileView { id: gate; path: Quickshell.env("FINARCHY_LAB_FAULTS") }
  Testing.TestEvent { id: pointer }
  Process {
    id: journalProbe
    command: ["python3",Quickshell.env("FINARCHY_LAB_JOURNAL_PROBE")]
    stdout: SplitParser { onRead: function(line) {h.auditSnapshot=JSON.parse(line)} }
    onExited: function(exitCode,exitStatus) {h.auditFailed=exitCode!==0;h.auditBusy=false}
  }
  function auditJournal() {h.auditSnapshot=({});h.auditFailed=false;h.auditBusy=true;journalProbe.running=true}
  function userDataKey(data) {var sorted={};Object.keys(data||{}).sort().forEach(k=>sorted[k]=data[k]);return JSON.stringify(sorted)}
  Finarchy.Service { id: service; windowOpen: true }
  Finarchy.App { id: app; service: service; opened: true }
  function find(item,name) {if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function button(item,text) {if(!item)return null;if(item.text===text&&item.visible)return item;for(var c of item.children||[]){var r=button(c,text);if(r)return r}return null}
  function click(item) {if(!item || !item.visible || !item.enabled)throw new Error("Recovery control unavailable");pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0)}
  function verify(ok,label) {checks++;console.log((ok?"LAB_OK: ":"LAB_FAIL: ")+label);if(!ok)failures++}
  function advance(n) {step=n;since=Date.now()}
  function clean() {return !service.playbackSyncPending&&!service.playbackSyncError&&service.playbackRecoveryCount===0}
  function capture(name,target) {captureBusy=true;(target || player || bar).grabToImage(function(image){h.verify(image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT")+"/"+name+".png"),"captured actual "+name+" surface");h.captureBusy=false})}
  function finish() {console.log("LAB_RESULT: "+JSON.stringify({checks:checks,failures:failures,platform:Quickshell.env("QT_QPA_PLATFORM")}));Qt.quit()}
  Timer {
    interval: 100; running: true; repeat: true
    onTriggered: {
      if(h.busy)return
      h.busy=true
      try {
        var elapsed=Date.now()-h.since
        if(elapsed>45000 && h.step!==99)throw new Error("Native recovery stage "+h.step+" timed out")
        if(h.step===0) {
          if(!service.ready)return
          if(!service.configured || service.server!==Quickshell.env("FINARCHY_LAB_SERVER") || service.playbackRecoveryCount)throw new Error("Unexpected isolated profile")
          h.verify(true,"real native recovery profile authenticated to the isolated proxy/lab")
          service.clientSettings=Object.assign({},service.clientSettings,{defaultVolume:0,autoplayNext:false})
          service.play({id:h.movie,title:"Lab recovery"},true,{startVolume:0})
          h.advance(1)
        } else if(h.step===1) {
          if(!h.media || h.media.position<1000 || h.media.playbackState!==MediaPlayer.PlayingState)return
          h.verify(h.media.hasVideo && h.player.reported,"actual decoded direct video plays before interruption")
          h.player.seek(120000);h.advance(2)
        } else if(h.step===2) {
          if(!h.media || h.media.position<120700)return
          if(h.discarding){h.capture("discard-playing");h.advance(201)}
          else {gate.setText('{"rejectStop":true}');h.advance(3)}
        } else if(h.step===201) {
          if(h.captureBusy)return
          gate.setText('{"rejectStop":true}');h.advance(3)
        } else if(h.step===3) {
          if(elapsed<700)return
          h.finalPosition=h.player.sample().positionMs
          service.stop();h.advance(4)
        } else if(h.step===4) {
          if(service.playbackRecoveryCount!==1 || !service.playbackSyncError || !h.bar || !h.bar.visible)return
          h.verify(!service.playing&&!h.player,"failed final save ends the player but retains one explicit recovery checkpoint")
          h.verify(!!h.bar.visible && !!button(h.bar,"Retry recovered progress") && !!button(h.bar,"Discard local checkpoints"),"actual recovery warning and both decision controls are visible")
          h.capture("recovery-failed-stop");h.advance(5)
        } else if(h.step===5) {
          if(h.captureBusy)return
          app.close();h.advance(6)
        } else if(h.step===6) {
          if(elapsed<1200)return
          h.verify(!app.opened && !service.windowOpen && service.playbackRecoveryCount===1,"normal app close preserves unsynced recovery without discarding it")
          gate.setText('{"rejectStop":false}')
          service.windowOpen=true;app.opened=true;h.advance(7)
        } else if(h.step===7) {
          if(elapsed<900 || h.readBusy || !h.bar || !h.bar.visible)return
          h.verify(service.playbackRecoveryCount===1 && !service.playing,"reopening the actual window does not silently replay held progress")
          if(h.discarding) {
            if(h.readBusy)return
            h.readBusy=true
            service.call("details",{itemId:h.movie},function(result,error){
              if(error){h.verify(false,"server data available before Discard");h.advance(99);h.readBusy=false;return}
              h.serverBeforeDiscard=h.userDataKey(result.userData)
              h.auditJournal();h.readBusy=false;h.advance(70)
            })
          } else {click(button(h.bar,"Retry recovered progress"));h.advance(8)}
        } else if(h.step===70) {
          if(h.auditBusy)return
          if(h.auditFailed)throw new Error("Owned journal inspection failed")
          h.verify(h.auditSnapshot.files===1 && h.auditSnapshot.records===1 && h.auditSnapshot.private,"failed final sample is persisted in exactly one private run-owned journal")
          h.verify(Math.abs(h.auditSnapshot.positionsMs[0]-h.finalPosition)<100,"persisted checkpoint contains the actual native final sample")
          h.heldDigest=h.auditSnapshot.digest
          click(button(h.bar,"Discard local checkpoints"));h.advance(8)
        } else if(h.step===8) {
          if(!h.dialog || !h.dialog.visible)return
          if(h.discarding)h.verify(h.dialog.modal && h.dialog.contentItem.text.indexOf("does not change the watch history")>=0,"Discard opens the real modal explaining server history will not change")
          else h.verify(h.dialog.modal && h.dialog.contentItem.text.indexOf("newer watch progress")>=0,"Retry opens the real modal warning about overwriting newer progress")
          h.capture(h.discarding?"discard-confirmation":"recovery-confirmation",h.dialog.contentItem);h.advance(9)
        } else if(h.step===9) {
          if(h.captureBusy)return
          click(h.dialog.standardButton(Controls.Dialog.Cancel));h.advance(10)
        } else if(h.step===10) {
          if(elapsed<500)return
          h.verify(!h.dialog.visible && service.playbackRecoveryCount===1 && !service.playing,"Cancel leaves recovery intact and does not start playback")
          if(h.discarding){h.auditJournal();h.advance(71)}
          else {service.play({id:h.movie,title:"Lab recovery"},false,{startPaused:true,startVolume:0});h.advance(11)}
        } else if(h.step===71) {
          if(h.auditBusy || h.readBusy)return
          if(h.auditFailed)throw new Error("Cancel journal inspection failed")
          h.verify(h.auditSnapshot.records===1 && h.auditSnapshot.digest===h.heldDigest,"Cancel preserves the actual checkpoint byte-for-byte on disk")
          h.readBusy=true
          service.call("details",{itemId:h.movie},function(result,error){
            h.verify(!error && h.userDataKey(result.userData)===h.serverBeforeDiscard,"Cancel leaves every returned server watch-data field unchanged")
            h.readBusy=false;click(button(h.bar,"Discard local checkpoints"));h.advance(72)
          })
        } else if(h.step===72) {
          if(!h.dialog || !h.dialog.visible)return
          click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(73)
        } else if(h.step===73) {
          if(!h.clean() || h.dialog.visible)return
          h.verify(!service.playing && h.bar && !h.bar.visible,"confirmed Discard clears recovery and the warning without starting playback")
          h.auditJournal();h.advance(74)
        } else if(h.step===74) {
          if(h.auditBusy || h.readBusy)return
          if(h.auditFailed)throw new Error("Discard journal inspection failed")
          h.verify(h.auditSnapshot.files===0 && h.auditSnapshot.records===0,"confirmed Discard removes the run-owned persisted journal")
          h.readBusy=true
          service.call("details",{itemId:h.movie},function(result,error){
            h.verify(!error && h.userDataKey(result.userData)===h.serverBeforeDiscard,"confirmed Discard leaves every returned server watch-data field unchanged")
            h.readBusy=false;app.close();h.advance(75)
          })
        } else if(h.step===75) {
          if(elapsed<1000)return
          service.windowOpen=true;app.opened=true;h.advance(76)
        } else if(h.step===76) {
          if(elapsed<1200 || h.readBusy)return
          h.verify(h.clean() && !service.playing && !h.bar.visible,"discarded checkpoint and warning do not reappear after normal close/reopen")
          h.readBusy=true
          service.call("details",{itemId:h.movie},function(result,error){
            h.verify(!error && h.userDataKey(result.userData)===h.serverBeforeDiscard,"server watch history remains unchanged after reopen and delayed callbacks")
            h.readBusy=false;h.capture("discard-cleared",h.find(h.window.contentItem,"finarchyBody"));h.advance(77)
          })
        } else if(h.step===77) {
          if(h.captureBusy)return
          h.finish()
        } else if(h.step===11) {
          if(elapsed<500)return
          h.verify(!service.playing && !h.player && service.playbackRecoveryCount===1,"requested Resume waits for explicit recovery rather than bypassing the save gate")
          click(button(h.bar,"Retry recovered progress"));h.advance(12)
        } else if(h.step===12) {
          if(!h.dialog || !h.dialog.visible)return
          click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(13)
        } else if(h.step===13) {
          if(h.readBusy || !h.clean() || !h.player || !h.media || !h.player.reported || h.media.playbackState!==MediaPlayer.PausedState)return
          h.readBusy=true
          service.call("details",{itemId:h.movie},function(result,error){
            h.verify(!error && Math.abs(Number((result.userData||{}).PlaybackPositionTicks)/10000-h.finalPosition)<100,"fresh server read confirms the actual final sample was saved before Resume")
            h.verify(Math.abs(h.player.sample().positionMs-h.finalPosition)<1500,"confirmed Retry saves the real final sample before queued Resume restores it")
            h.verify(!service.playbackSyncError && service.playbackRecoveryCount===0,"successful native recovery clears the warning and held count")
            h.readBusy=false;h.advance(130)
          })
        } else if(h.step===130) {
          if(elapsed<3000)return
          h.verify(h.media.playbackState===MediaPlayer.PausedState && Math.abs(h.player.sample().positionMs-h.finalPosition)<1500,"requested paused Resume stays paused without timeline drift for three seconds")
          h.capture("recovery-resumed");h.advance(14)
        } else if(h.step===14) {
          if(h.captureBusy)return
          h.player.togglePause();h.advance(141)
        } else if(h.step===141) {
          if(!h.media || h.media.playbackState!==MediaPlayer.PlayingState || h.media.position<h.finalPosition+1000)return
          h.verify(h.media.hasVideo,"actual resumed media clock advances when Play is pressed")
          h.capture("recovery-playing");h.advance(142)
        } else if(h.step===142) {
          if(h.captureBusy)return
          service.stop();h.advance(15)
        } else if(h.step===15) {
          if(!h.clean())return
          h.verify(!service.playing,"final native test stop receives a successful save acknowledgement")
          h.finish()
        } else if(h.step===99) {
          if(elapsed>15000 || (!service.playing&&!service.playbackSyncPending))h.finish()
        }
      } catch(error) {
        h.verify(false,String(error));gate.setText('{"rejectStop":false}');if(service.playing)service.stop();h.advance(99)
      } finally {h.busy=false}
    }
  }
}
