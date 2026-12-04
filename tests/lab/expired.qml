import QtQuick
import QtQuick.Controls as Controls
import QtMultimedia
import QtTest 1.0 as Testing
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

// Actual native playback/sign-in/recovery. The helper revokes only this run's token.
ShellRoot {
  id: h
  property int step: 0
  property int checks: 0
  property int failures: 0
  property double since: Date.now()
  property double finalPosition: 0
  property bool busy: false
  property bool captureBusy: false
  property bool readBusy: false
  property bool tokenBusy: false
  property bool tokenFailed: false
  property string tokenAction: "revoke"
  property var tokenReport: ({})
  property bool auditBusy: false
  property bool auditFailed: false
  property var auditSnapshot: ({})
  property string heldDigest: ""
  property var window: app.data[0]
  property var player: find(window.contentItem,"finarchyPlayer")
  property var media: player ? player.data.find(x=>x.objectName==="finarchyMediaPlayer") : null
  property var bar: find(window.contentItem,"finarchyPlaybackSync")
  property var dialog: bar ? bar.data.find(x=>typeof x.standardButton==="function") : null
  readonly property string movie: Quickshell.env("FINARCHY_LAB_MOVIE")
  FileView { id: credentials; path: Quickshell.env("FINARCHY_LAB_LOGIN_INPUT") }
  Testing.TestEvent { id: pointer }
  Finarchy.Service { id: service; windowOpen: true }
  Finarchy.App { id: app; service: service; opened: true }
  Connections { target:service;function onPlaybackStopping(){if(h.player)h.finalPosition=h.player.sample().positionMs} }
  Process {
    id: tokenHelper
    command: ["python3",Quickshell.env("FINARCHY_LAB_TOKEN_HELPER"),h.tokenAction]
    stdout: SplitParser { onRead:function(line){h.tokenReport=JSON.parse(line)} }
    onExited:function(code,status){h.tokenFailed=code!==0;h.tokenBusy=false}
  }
  Process {
    id: journalProbe
    command: ["python3",Quickshell.env("FINARCHY_LAB_JOURNAL_PROBE")]
    stdout: SplitParser {onRead:function(line){h.auditSnapshot=JSON.parse(line)}}
    onExited:function(code,status){h.auditFailed=code!==0;h.auditBusy=false}
  }
  function runToken(action){tokenReport=({});tokenFailed=false;tokenBusy=true;tokenAction=action;tokenHelper.running=true}
  function auditJournal(){auditSnapshot=({});auditFailed=false;auditBusy=true;journalProbe.running=true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function button(item,text){if(!item)return null;if(item.text===text&&item.visible)return item;for(var c of item.children||[]){var r=button(c,text);if(r)return r}return null}
  function click(item){if(!item||!item.visible||!item.enabled)throw new Error("Native expiry control unavailable");pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0)}
  function verify(ok,label){checks++;console.log((ok?"LAB_OK: ":"LAB_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function clean(){return !service.playbackSyncPending&&!service.playbackSyncError&&service.playbackRecoveryCount===0}
  function capture(name,target){captureBusy=true;(target||player||bar).grabToImage(function(image){h.verify(image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT")+"/"+name+".png"),"captured actual "+name+" surface");h.captureBusy=false})}
  function finish(){console.log("LAB_RESULT: "+JSON.stringify({checks:checks,failures:failures,platform:Quickshell.env("QT_QPA_PLATFORM")}));Qt.quit()}
  Timer {
    interval:100; running:true; repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        var elapsed=Date.now()-h.since
        if(h.step!==99 && elapsed>45000)throw new Error("Native expiry stage "+h.step+" timed out")
        if(h.step===0){
          if(!service.ready)return
          if(!service.configured||service.server!==Quickshell.env("FINARCHY_LAB_SERVER")||service.playbackRecoveryCount)throw new Error("Unexpected isolated expiry profile")
          h.verify(true,"isolated native expiry profile authenticated to the lab")
          service.clientSettings=Object.assign({},service.clientSettings,{defaultVolume:0,autoplayNext:false})
          service.play({id:h.movie,title:"Lab login recovery"},true,{startVolume:0});h.advance(1)
        }else if(h.step===1){
          if(!h.media||h.media.position<1000||h.media.playbackState!==MediaPlayer.PlayingState||!h.player.reported)return
          h.verify(h.media.hasVideo,"actual decoded video and native clock advance before login expiry")
          h.player.seek(120000);h.advance(2)
        }else if(h.step===2){
          if(!h.media||h.media.position<120700)return
          h.capture("expired-playing");h.advance(3)
        }else if(h.step===3){
          if(h.captureBusy)return
          h.verify(h.media.playbackState===MediaPlayer.PlayingState,"own token is revoked while the actual native video is playing")
          h.runToken("revoke");h.advance(4)
        }else if(h.step===4){
          if(h.tokenBusy)return
          if(h.tokenFailed)throw new Error("Owned token revocation helper failed")
          h.verify(h.tokenReport.oldTokenRejected&&h.tokenReport.independentTokenStillValid,"revoked native token returns 401 while the independent test login stays valid")
          h.advance(5)
        }else if(h.step===5){
          if(service.playbackSyncError.indexOf("expired")<0||!h.bar||!h.bar.visible)return
          h.verify(true,"actual native warning explains that the playback-reporting login expired")
          h.capture("expired-warning",h.bar);h.advance(6)
        }else if(h.step===6){
          if(h.captureBusy)return
          if(service.playing)service.stop()
          h.advance(7)
        }else if(h.step===7){
          if(service.playbackRecoveryCount!==1||service.playing)return
          h.verify(!!service.playbackSyncError,"failed final save remains explicit held recovery after token expiry")
          h.auditJournal();h.advance(8)
        }else if(h.step===8){
          if(h.auditBusy)return
          if(h.auditFailed)throw new Error("Expired checkpoint audit failed")
          h.verify(h.auditSnapshot.records===1&&h.auditSnapshot.private&&Math.abs(h.auditSnapshot.positionsMs[0]-h.finalPosition)<100,"private persisted checkpoint retains the actual final native sample")
          h.heldDigest=h.auditSnapshot.digest
          var refresh=h.button(h.find(h.window.contentItem,"finarchyBody"),"Refresh")
          if(!refresh||!refresh.enabled)return
          h.click(refresh);h.advance(9)
        }else if(h.step===9){
          var password=h.find(h.window.contentItem,"finarchyLoginPassword")
          if(service.configured||!password)return
          h.verify(service.playbackRecoveryCount===1&&!service.playing,"expired Home refresh shows sign-in without clearing held progress")
          h.capture("expired-sign-in",h.find(h.window.contentItem,"finarchyBody"));h.advance(10)
        }else if(h.step===10){
          if(h.captureBusy)return
          var input=JSON.parse(credentials.text())
          h.find(h.window.contentItem,"finarchyLoginServer").text=input.server
          h.find(h.window.contentItem,"finarchyLoginUser").text=input.user
          h.find(h.window.contentItem,"finarchyLoginPassword").text=input.password
          h.click(h.button(h.window.contentItem,"Sign in"));h.advance(11)
        }else if(h.step===11){
          if(!service.configured||service.loading)return
          h.verify(!app.loginFailed&&service.playbackRecoveryCount===1&&!service.playing,"real sign-in button reauthenticates without silently replaying recovery")
          h.runToken("fresh");h.advance(12)
        }else if(h.step===12){
          if(h.tokenBusy)return
          if(h.tokenFailed)throw new Error("Fresh native token validation failed")
          h.verify(h.tokenReport.freshIndependentToken&&h.tokenReport.oldTokenStillRejected&&h.tokenReport.independentTokenStillValid,"fresh native credentials are independent and do not revive the revoked token")
          h.verify(h.tokenReport.historyUnchangedBeforeExplicitRecovery,"sign-in leaves fresh server watch history unchanged before explicit recovery")
          h.auditJournal();h.advance(13)
        }else if(h.step===13){
          if(h.auditBusy)return
          if(h.auditFailed)throw new Error("Post-sign-in checkpoint audit failed")
          h.verify(h.auditSnapshot.records===1&&h.auditSnapshot.digest===h.heldDigest,"sign-in preserves the held checkpoint byte-for-byte on disk")
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(14)
        }else if(h.step===14){
          if(!h.dialog||!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.dialog.contentItem.text.indexOf("newer watch progress")>=0,"real Retry still requires the modal overwrite warning after sign-in")
          h.click(h.dialog.standardButton(Controls.Dialog.Cancel));h.advance(15)
        }else if(h.step===15){
          if(elapsed<500)return
          h.verify(service.playbackRecoveryCount===1&&!service.playing,"Cancel after sign-in does not replay held progress")
          service.play({id:h.movie,title:"Lab login recovery"},false,{startPaused:true,startVolume:0});h.advance(16)
        }else if(h.step===16){
          if(elapsed<500)return
          h.verify(!service.playing&&service.playbackRecoveryCount===1,"requested Resume remains blocked until explicit recovery")
          h.runToken("gate");h.advance(160)
        }else if(h.step===160){
          if(h.tokenBusy)return
          if(h.tokenFailed)throw new Error("Unconfirmed native recovery changed server history")
          h.verify(h.tokenReport.historyUnchangedBeforeExplicitRecovery,"fresh entire server UserData remains unchanged across Cancel and queued Resume")
          h.click(h.button(h.bar,"Retry recovered progress"));h.advance(17)
        }else if(h.step===17){
          if(!h.dialog||!h.dialog.visible)return
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(18)
        }else if(h.step===18){
          if(h.readBusy||!h.clean()||!h.player||!h.media||!h.player.reported||h.media.playbackState!==MediaPlayer.PausedState)return
          h.readBusy=true
          service.call("details",{itemId:h.movie},function(result,error){
            h.verify(!error&&Math.abs(Number((result.userData||{}).PlaybackPositionTicks)/10000-h.finalPosition)<100,"fresh server data confirms the recovered native final position")
            h.verify(Math.abs(h.player.sample().positionMs-h.finalPosition)<1500,"queued native Resume restores the recovered position with fresh credentials")
            h.readBusy=false;h.advance(19)
          })
        }else if(h.step===19){
          if(elapsed<2000)return
          h.capture("expired-resumed");h.advance(20)
        }else if(h.step===20){
          if(h.captureBusy)return
          h.auditJournal();h.advance(21)
        }else if(h.step===21){
          if(h.auditBusy)return
          if(h.auditFailed)throw new Error("Recovered journal audit failed")
          h.verify(h.auditSnapshot.records===1&&h.auditSnapshot.digest!==h.heldDigest&&service.playbackRecoveryCount===0,"old held record is replaced only by the newly acknowledged Resume session")
          h.player.togglePause();h.advance(22)
        }else if(h.step===22){
          if(!h.media||h.media.playbackState!==MediaPlayer.PlayingState||h.media.position<h.finalPosition+1000)return
          h.verify(h.media.hasVideo,"native playback advances again after expired-login recovery")
          service.stop();h.advance(23)
        }else if(h.step===23){
          if(!h.clean())return
          h.verify(!service.playing,"final native stop acknowledges with the new login and no held recovery")
          h.auditJournal();h.advance(24)
        }else if(h.step===24){
          if(h.auditBusy)return
          if(h.auditFailed)throw new Error("Final expiry journal audit failed")
          h.verify(h.auditSnapshot.records===0&&h.auditSnapshot.files===0,"successful recovery and final stop leave no persisted checkpoint")
          h.runToken("final");h.advance(25)
        }else if(h.step===25){
          if(h.tokenBusy)return
          if(h.tokenFailed)throw new Error("Final owned-token recovery validation failed")
          h.verify(h.tokenReport.recoveredPositionVerified&&h.tokenReport.independentTokenStillValid,"real server recovery and the unaffected independent login are verified")
          h.finish()
        }else if(h.step===99){
          if(elapsed>15000||(!service.playing&&!service.playbackSyncPending))h.finish()
        }
      }catch(error){h.verify(false,String(error));if(service.playing)service.stop();h.advance(99)}finally{h.busy=false}
    }
  }
}
