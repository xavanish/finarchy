import QtQuick
import QtMultimedia
import Quickshell
import "ui" as Finarchy

// Actual Service/backend/App/Qt media against ONLY an operator-validated lab profile.
// No fake RPCs, media sessions, save acknowledgments or timer signals.
ShellRoot {
  id: harness
  property int step: 0
  property int checks: 0
  property int failures: 0
  property double since: Date.now()
  property bool processing: false
  property bool callbackBusy: false
  property bool snapshotBusy: false
  property string originalSession: ""
  property int audioIndex: -1
  property int english: -1
  property int greek: -1
  property var qualities: ["480p", "720p", "1080p"]
  property int qualityIndex: 0
  property double expectedPosition: 120000
  property var window: app.data[0]
  property var player: find(window.contentItem, "finarchyPlayer")
  property var media: player ? player.data.find(x => x.objectName === "finarchyMediaPlayer") : null
  readonly property string movieId: Quickshell.env("FINARCHY_LAB_MOVIE")
  readonly property string episode1: Quickshell.env("FINARCHY_LAB_EPISODE1")
  readonly property string episode2: Quickshell.env("FINARCHY_LAB_EPISODE2")
  function find(item,name) {if(!item)return null;if(item.objectName===name)return item;for(var c of item.children || []){var r=find(c,name);if(r)return r}return null}
  function verify(ok,label) {checks++;console.log((ok?"LAB_OK: ":"LAB_FAIL: ")+label);if(!ok)failures++}
  function advance(next) {step=next;since=Date.now()}
  function pausedReady() {var video=find(player,"finarchyVideoOutput");return player && player.reported && media && media.playbackState===MediaPlayer.PausedState && video && video.videoSink.videoSize.width>0}
  function saved() {return !service.playbackSyncPending && !service.playbackSyncError && service.playbackRecoveryCount===0}
  function near(position) {return player && Math.abs(player.sample().positionMs-position)<700}
  function snapshot(name) {snapshotBusy=true;player.grabToImage(function(image){harness.verify(image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT")+"/"+name+".png"),"captured actual "+name+" video surface");harness.snapshotBusy=false})}
  function finish() {console.log("LAB_RESULT: "+JSON.stringify({checks:checks,failures:failures,platform:Quickshell.env("QT_QPA_PLATFORM")}));Qt.quit()}
  function abort(label) {console.log("LAB_PRIVATE_DIAG: "+JSON.stringify({step:step,lastError:service.lastError,syncError:service.playbackSyncError,pending:service.playbackSyncPending,recovery:service.playbackRecoveryCount,windowOpen:service.windowOpen,transition:service.transitioningNext,quality:service.playing?service.playing.quality:null,method:service.playing?service.playing.playMethod:null,player:player?{reported:player.reported,hasPlayed:player.hasPlayed,resumeApplied:player.resumeApplied,resumeTarget:player.resumeTarget}:null,media:media?{state:media.playbackState,status:media.mediaStatus,error:media.error,position:media.position,duration:media.duration}:null}));verify(false,label);if(service.playing)service.stop();service.cancelNextUp();advance(99)}
  Finarchy.Service {id:service;windowOpen:true}
  Finarchy.App {id:app;service:service;opened:true}
  Timer {
    interval: 100; running:true; repeat:true
    onTriggered: {
      if(harness.processing)return
      harness.processing=true
      try {
        var elapsed=Date.now()-harness.since
        if(service.lastError && harness.step>0 && harness.step<99){harness.abort("playback request failed at stage "+harness.step);return}
        if(elapsed>60000 && harness.step!==99){harness.abort("stage "+harness.step+" timed out");return}
        if(harness.step===0) {
          if(!service.ready)return
          if(!service.configured || service.server!=="http://127.0.0.1:18096" || service.playbackRecoveryCount){harness.abort("isolated lab profile is ready with no recovery");return}
          harness.verify(true,"real backend authenticated to the isolated lab")
          service.clientSettings=Object.assign({},service.clientSettings,{defaultVolume:0,autoplayNext:false})
          service.play({id:harness.movieId,title:"Lab endurance"},true,{startPaused:true,startVolume:0})
          harness.advance(1)
        } else if(harness.step===1) {
          if(!harness.pausedReady())return
          harness.verify(harness.media.hasVideo && harness.media.seekable && harness.player.durationMs>1850000,"direct movie decoded, seekable and full 31-minute duration")
          harness.verify(service.playing.quality==="direct" && service.playing.playMethod!=="Transcode","direct playback did not silently transcode")
          harness.verify(harness.media.audioTracks.length===2,"real direct stream exposes two native audio tracks")
          harness.originalSession=service.playing.playSessionId
          harness.snapshot("direct-initial-paused");harness.advance(101)
        } else if(harness.step===101) {
          if(harness.snapshotBusy)return
          harness.player.togglePause();harness.advance(2)
        } else if(harness.step===2) {
          if(!harness.media || harness.media.position<700)return
          harness.verify(harness.media.playbackState===MediaPlayer.PlayingState,"actual media clock advances during playback")
          harness.player.togglePause();harness.expectedPosition=harness.player.sample().positionMs;harness.advance(3)
        } else if(harness.step===3) {
          if(elapsed<450)return
          harness.verify(harness.pausedReady() && harness.near(harness.expectedPosition),"pause holds the actual media position")
          harness.player.seek(120000);harness.advance(4)
        } else if(harness.step===4) {
          if(!harness.near(120000)||elapsed<400)return
          harness.verify(true,"direct seek reaches the requested two-minute position")
          var alternative=service.playing.audioTracks.find(t=>t.index!==harness.player.selectedAudio)
          if(!alternative){harness.abort("alternate direct audio track exists");return}
          harness.audioIndex=alternative.index;harness.player.selectAudio(alternative.index);harness.advance(5)
        } else if(harness.step===5) {
          if(elapsed<500)return
          harness.verify(harness.player.selectedAudio===harness.audioIndex && harness.media.activeAudioTrack===service.playing.audioTracks.find(t=>t.index===harness.audioIndex).nativeIndex,"native direct audio switch matches Jellyfin track index")
          harness.verify(service.playing.playSessionId===harness.originalSession && harness.near(120000) && harness.pausedReady(),"direct audio change retains session, position and pause")
          var en=service.playing.subtitles.find(t=>t.language==="eng" || String(t.label).toLowerCase().indexOf("english")>=0),el=service.playing.subtitles.find(t=>t.language==="ell" || t.language==="gre" || String(t.label).toLowerCase().indexOf("greek")>=0)
          if(!en || !el){harness.abort("both generated external subtitle languages exist");return}
          harness.english=en.index;harness.greek=el.index;harness.player.selectSubtitle(en.index);harness.player.seek(2500);harness.advance(6)
        } else if(harness.step===6) {
          if(harness.player.subtitleLoading || elapsed<500)return
          harness.verify(harness.player.captionText==="Finarchy generated subtitle test.","real English subtitle download renders at its cue time")
          harness.snapshot("direct-captions");harness.advance(66)
        } else if(harness.step===66) {
          if(harness.snapshotBusy)return
          harness.player.selectSubtitle(harness.greek);harness.advance(7)
        } else if(harness.step===7) {
          if(harness.player.subtitleLoading || elapsed<500)return
          harness.verify(harness.player.captionText==="Δοκιμή ελληνικών υποτίτλων.","real Greek subtitle download renders correctly")
          harness.player.selectSubtitle(-1)
          harness.verify(harness.player.captionText==="","subtitle Off clears the caption")
          harness.player.seek(120000);harness.advance(8)
        } else if(harness.step===8) {
          if(!harness.near(120000)||elapsed<400)return
          service.stop();harness.advance(9)
        } else if(harness.step===9) {
          if(!harness.saved() || harness.callbackBusy)return
          harness.callbackBusy=true
          service.call("details",{itemId:harness.movieId},function(result,error){
            harness.verify(!error && Math.abs(Number((result.userData || {}).PlaybackPositionTicks)/10000-120000)<700,"fresh server data confirms the final saved stop position")
            harness.callbackBusy=false
            service.play({id:harness.movieId,title:"Lab endurance"},false,{startPaused:true,startVolume:0})
            harness.advance(10)
          })
        } else if(harness.step===10) {
          if(!harness.pausedReady())return
          harness.verify(harness.near(120000),"Resume restores the real saved server position")
          app.togglePlaybackFullscreen();harness.advance(11)
        } else if(harness.step===11) {
          if(elapsed<700)return
          harness.verify(harness.window.fullscreen && harness.near(120000),"App fullscreen retains the same playback timeline")
          harness.player.selectSubtitle(harness.english)
          service.changePlaybackOptions(harness.qualities[0],harness.audioIndex,harness.player.sample());harness.advance(12)
        } else if(harness.step===12) {
          if(!harness.pausedReady() || !service.playing || service.playing.quality!==harness.qualities[harness.qualityIndex] || harness.player.subtitleLoading)return
          harness.verify(service.playing.playMethod==="Transcode" && harness.media.hasVideo && harness.near(120000),"real Jellyfin "+harness.qualities[harness.qualityIndex]+" HLS decodes and resumes on the absolute timeline")
          harness.verify(harness.media.audioTracks.length===1 && harness.player.selectedAudio===harness.audioIndex,"HLS single output track maps to the selected original audio index")
          harness.verify(harness.window.fullscreen && harness.pausedReady(),"quality replacement preserves fullscreen and pause")
          harness.advance(1200)
        } else if(harness.step===1200) {
          if(elapsed<700)return
          harness.snapshot("hls-initial-paused-"+harness.qualities[harness.qualityIndex]);harness.advance(120)
        } else if(harness.step===120) {
          if(harness.snapshotBusy)return
          harness.player.togglePause();harness.advance(121)
        } else if(harness.step===121) {
          if(!harness.media || harness.media.position<120700 || harness.media.playbackState!==MediaPlayer.PlayingState)return
          harness.verify(true,"actual "+harness.qualities[harness.qualityIndex]+" HLS playback clock advances beyond the resume point")
          harness.player.togglePause();harness.player.seek(120000);harness.advance(122)
        } else if(harness.step===122) {
          if(!harness.pausedReady() || !harness.near(120000) || harness.player.subtitleLoading || elapsed<600)return
          if(harness.qualityIndex===0){
            harness.verify(harness.player.captionText==="Absolute timeline at two minutes.","real HLS captions align with the absolute two-minute position")
            harness.snapshot("hls-captions");harness.advance(123)
          } else harness.advance(14)
        } else if(harness.step===123) {
          if(harness.snapshotBusy)return
          var other=service.playing.audioTracks.find(t=>t.index!==harness.audioIndex)
          if(!other){harness.abort("HLS alternate original audio track exists");return}
          harness.audioIndex=other.index;harness.player.selectAudio(other.index);harness.advance(13)
        } else if(harness.step===13) {
          if(!harness.pausedReady() || !service.playing || service.playing.selectedAudioIndex!==harness.audioIndex)return
          harness.verify(harness.player.selectedAudio===harness.audioIndex && harness.near(120000),"real HLS audio renegotiation preserves selected track and paused absolute position")
          harness.snapshot("hls-audio-paused");harness.advance(131)
        } else if(harness.step===131) {
          if(harness.snapshotBusy)return
          harness.advance(14)
        } else if(harness.step===14) {
          harness.qualityIndex++
          if(harness.qualityIndex<harness.qualities.length){service.changePlaybackOptions(harness.qualities[harness.qualityIndex],harness.audioIndex,harness.player.sample());harness.advance(12)}
          else {service.changePlaybackOptions("direct",harness.audioIndex,harness.player.sample());harness.advance(15)}
        } else if(harness.step===15) {
          if(!harness.pausedReady() || !service.playing || service.playing.quality!=="direct")return
          harness.verify(harness.near(120000) && harness.media.audioTracks.length===2,"returning from HLS to direct retains position and native audio tracks")
          service.stop();harness.advance(16)
        } else if(harness.step===16) {
          if(!harness.saved())return
          service.play({id:harness.episode1,title:"Lab episode one"},true,{startPaused:true,startVolume:0,quality:"direct"});harness.advance(17)
        } else if(harness.step===17) {
          if(!harness.pausedReady())return
          harness.player.seek(20500);harness.player.togglePause();harness.advance(18)
        } else if(harness.step===18) {
          if(!service.nextUpItem)return
          harness.verify(service.nextUpItem.id===harness.episode2 && service.nextUpCountdown===-1,"real Next Up selects episode two while the explicitly saved autoplay-off preference remains manual")
          service.cancelNextUp(false);harness.advance(19)
        } else if(harness.step===19) {
          if(service.playing || !harness.saved() || elapsed<4500)return
          harness.verify(!service.nextUpOpen,"Cancel prevents end-of-episode revival and unexpected autoplay")
          service.clientSettings=Object.assign({},service.clientSettings,{autoplayNext:true})
          service.play({id:harness.episode1,title:"Lab episode one"},true,{startPaused:true,startVolume:0,quality:"direct"});harness.advance(20)
        } else if(harness.step===20) {
          if(!harness.pausedReady())return
          harness.player.seek(20500);harness.player.togglePause();harness.advance(21)
        } else if(harness.step===21) {
          if(!service.nextUpItem)return
          harness.verify(service.nextUpItem.id===harness.episode2 && service.nextUpCountdown>0,"enabled next-episode autoplay starts a real cancellable countdown")
          harness.advance(22)
        } else if(harness.step===22) {
          if(!service.playing || service.playing.itemId!==harness.episode2 || !harness.player || !harness.player.reported)return
          harness.verify(elapsed>=13000 && !service.playbackSyncPending,"autoplay waits for actual episode end, real countdown and final-save acknowledgment")
          service.stop();service.cancelNextUp();harness.advance(99)
        } else if(harness.step===99) {
          if(harness.saved())harness.finish()
          else if(elapsed>15000){harness.verify(false,"final test stop has no pending or held save");harness.finish()}
        }
      } catch(error) {harness.abort("test exception at stage "+harness.step)}
      finally {harness.processing=false}
    }
  }
}
