import QtQuick
import QtMultimedia
import Quickshell
import "ui" as Finarchy

// Actual loopback HTTP HLS, absolute seeking/captions, pause-preserving audio
// renegotiation, final-save gating and real fifteen-second autoplay. No Jellyfin.
ShellRoot {
  id:harness
  property int failures:0
  property int checks:0
  property int step:0
  property bool processing:false
  property double since:Date.now()
  property double nextReadyAt:0
  property double playedNextAt:0
  property int serial:1
  property var calls:[]
  property var lastStop:null
  property var firstSample:null
  property int syncVersion:0
  property var window:app.data[0]
  property var player:find(window.contentItem,"finarchyPlayer")
  property var media:player?player.data.find(x=>x.objectName==="finarchyMediaPlayer"):null
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var child of item.children || []){var match=find(child,name);if(match)return match}return null}
  function verify(value,message){checks++;if(value)console.log("CHECK_OK: "+message);else{failures++;console.error("CHECK_FAILED: "+message)}}
  function advance(){step++;since=Date.now()}
  function session(params){
    var audio=params.audioIndex===undefined?9:params.audioIndex
    return {url:Quickshell.env("FINARCHY_TEST_HLS")+"?session="+serial,itemId:params.itemId || "abc",title:"Loopback HLS episode",type:"Episode",seriesId:"ddd",playSessionId:"local-stream-"+serial,quality:params.quality || "720p",playMethod:"Transcode",reportProgress:true,durationMs:12000,timelineOriginMs:0,
       positionMs:params.positionMs===undefined?(lastStop&&lastStop.itemId===params.itemId?lastStop.positionMs:0):params.positionMs,startPaused:params.startPaused===true,startVolume:params.startVolume===undefined?80:params.startVolume,startMuted:params.startMuted===true,
      selectedAudioIndex:audio,defaultAudioIndex:audio,audioTracks:[{index:4,nativeIndex:0,label:"English · AAC · stereo",available:true},{index:9,nativeIndex:1,label:"Greek · DTS · 5.1",available:true}],
      selectedSubtitle:params.subtitleIndex===undefined?4:params.subtitleIndex,subtitles:[{index:4,label:"Absolute-timeline captions",text:true,external:true}]}
  }
  function acknowledge(){
    fixture.applyPlaybackSync({version:++syncVersion,pending:0,recovery:0,state:"saved",finished:true,playSessionId:lastStop.playSessionId})
    fixture.maybePlayAfterSync();fixture.loadNextUp()
  }
  Finarchy.Service {
    id:fixture
    backendEnabled:false;ready:true;configured:true;windowOpen:true
    server:"https://mock.example.invalid";userId:"abcdef"
    clientSettings:({defaultVolume:0,autoplayNext:true})
    playing:harness.session({itemId:"abc",positionMs:4000,startPaused:true})
    function call(method,params,callback){
      harness.calls=harness.calls.concat([{method:method,params:params}])
      if(method==="subtitle"){callback({cues:[{start:0,end:5900,text:"Before six seconds"},{start:6000,end:8000,text:"At seven seconds"},{start:8100,end:12000,text:"Near the episode end"}]},"");return}
      if(method==="playbackSegments"){callback({markers:[{type:"Outro",startMs:5500,endMs:12000}]},"");return}
      if(method==="stop"){harness.lastStop=Object.assign({},params,{itemId:rootItemId(params.playSessionId)});callback({},"");return}
      if(method==="play"){
        harness.serial++
        if(params.itemId==="def")harness.playedNextAt=Date.now()
        callback(harness.session(params),"");return
      }
      if(method==="nextup"){harness.nextReadyAt=Date.now();callback({next:{id:"def",title:"Next local episode",images:["file:///missing-nextup-poster.png","file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/poster.png"]}},"");return}
      if(callback)callback({},"")
    }
    function rootItemId(id){return id==="local-stream-3"?"def":"abc"}
  }
  Finarchy.App{id:app;service:fixture;opened:true}
  Timer {
    interval:50;running:true;repeat:true
    onTriggered:{
      if(harness.processing)return;harness.processing=true
      try{
        if(harness.step===0){
          if(!harness.player || !harness.player.reported || !harness.media || harness.media.playbackState!==MediaPlayer.PausedState)return
          if(!harness.window.fullscreen){app.togglePlaybackFullscreen();return}
          harness.verify(harness.player.clock(0)==="00:00:00"&&harness.player.clock(7545000)==="02:05:45"
            &&harness.player.clock(-1000)==="00:00:00","playback clocks use padded hours, minutes and seconds")
          var late=new Date(2026,10,23,23,50,0).getTime()
          harness.verify(harness.player.finishTime(late,0,1200000,1)==="00:10"
            &&harness.player.finishTime(late,600000,1200000,1)==="00:00",
            "24-hour finish clock handles midnight and seek changes")
          harness.verify(harness.player.finishTime(late,0,0,1)===""
            &&harness.player.finishTime(late,0,1200000,2)==="00:00","finish estimate handles unknown duration and playback rate")
          var timeLabel=harness.find(harness.player,"finarchyPlaybackTime")
          harness.verify(timeLabel&&/^[0-9]{2}:[0-9]{2}:[0-9]{2} - [0-9]{2}:[0-9]{2}:[0-9]{2} · Ends at [0-9]{2}:[0-9]{2}$/.test(timeLabel.text),
            "player displays elapsed - duration followed by 24-hour finish time")
          harness.verify(!harness.player.watchStreamProgress&&!harness.player.streamStalled,"paused HLS does not run the stalled-clock watcher")
          for(var tick=0;tick<25;tick++)harness.player.observeStreamProgress(4000)
          harness.verify(harness.player.hlsNoProgressTicks===10&&!harness.player.streamStalled,"stalled-clock counter is capped and cannot warn during intentional pause")
          harness.player.observeStreamProgress(4001)
          harness.verify(harness.player.hlsNoProgressTicks===0,"actual clock progress clears the HLS stall counter")
          harness.player.resetStreamProgress()
          harness.verify(harness.player.hlsObservedPosition===-1&&harness.player.hlsNoProgressTicks===0,"playback-state reset forgets stale HLS progress observations")
          harness.verify(harness.media.audioTracks.length===1&&harness.player.selectedAudio===9&&harness.media.activeAudioTrack===0,"transcoded output's single native audio track maps to original sparse Jellyfin index 9")
          harness.verify(harness.media.seekable&&Math.abs(harness.player.sample().positionMs-4000)<400,"real HTTP HLS resumes at its absolute four-second position while paused")
          var selector=harness.find(harness.player,"finarchySubtitleSelector")
          harness.verify(!harness.calls.some(c=>c.method==="rememberSubtitle"),"automatic subtitle initialization does not overwrite preferences")
          selector.activated(0)
          selector.activated(1)
          var choices=harness.calls.filter(c=>c.method==="rememberSubtitle")
          harness.verify(choices.length===2 && choices[0].params.index===-1 && choices[1].params.index===4
            && choices[1].params.playSessionId===fixture.playing.playSessionId,"player saves Off and external track on explicit activation")
           harness.verify(Math.abs(harness.player.durationMs-12000)<100,"HLS retains the complete zero-origin twelve-second timeline")
           var slider=harness.find(harness.player,"finarchyVolumeSlider")
           var mute=harness.find(harness.player,"finarchyMuteButton")
           harness.verify(Math.abs(slider.value-0.8)<0.01,"player starts at the session's selected 80% volume")
           mute.clicked()
           harness.verify(slider.value===0&&harness.player.userMuted&&harness.player.sample().muted&&harness.player.sample().volume===0&&harness.player.sample().restoreVolume===80&&mute.Accessible.name==="Unmute","mute sets slider and reported volume to zero while retaining the prior 80% level locally for unmute and transitions")
           mute.clicked()
           harness.verify(Math.abs(slider.value-0.8)<0.01&&!harness.player.userMuted&&!harness.player.sample().muted&&mute.Accessible.name==="Mute","unmute restores the exact prior volume and updates the accessible action")
           mute.clicked();mute.clicked()
           harness.verify(Math.abs(slider.value-0.8)<0.01,"repeated mute cycles keep restoring the same selected volume")
           slider.value=0.35;harness.player.volumeChangedByUser()
           harness.verify(Math.abs(slider.value-0.35)<0.01&&Math.abs(harness.player.rememberedVolume-0.35)<0.01,"manual slider changes update the remembered listening level")
           slider.value=0;harness.player.volumeChangedByUser()
           harness.verify(harness.player.userMuted&&slider.value===0&&harness.player.sample().volume===0&&harness.player.sample().restoreVolume===35,"manually moving the slider to zero mutes without losing its previous level")
           slider.value=0.6;harness.player.volumeChangedByUser()
           harness.verify(!harness.player.userMuted&&Math.abs(slider.value-0.6)<0.01&&Math.abs(harness.player.rememberedVolume-0.6)<0.01,"moving the slider above zero while muted selects that level and unmutes")
           slider.value=0.35;harness.player.volumeChangedByUser();harness.player.toggleMute()
           harness.verify(harness.player.sample().volume===0&&harness.player.sample().restoreVolume===35&&harness.player.sample().userMuted,"paused playback options carry the restore level separately from the actual muted volume")
           var wireSample=fixture.serverPlaybackSample(harness.player.sample())
           harness.verify(wireSample.volume===0&&!Object.prototype.hasOwnProperty.call(wireSample,"userMuted")
             &&!Object.prototype.hasOwnProperty.call(wireSample,"restoreVolume"),"local mute intent and restore level never leak as unsupported Jellyfin playback fields")
            harness.verify(harness.player.nextUpStartMs===7000,"without credits markers Next Up falls back to the last five seconds")
            fixture.playbackMarkers=[{type:"Intro",startMs:3900,endMs:7000}]
            var tools=harness.player.playbackTools
            harness.find(harness.player,"finarchyPlaybackOptions").clicked()
            harness.verify(harness.player.playbackPopup.visible && harness.find(tools,"finarchyDiagnostics").text.includes("Transcode"),"settings show HLS diagnostics")
            const timing=harness.player.sessionControls
            timing.startSection()
            timing.setRate(1.25)
            harness.verify(!timing.repeatAllowed && timing.markA<0 && timing.canSeek && harness.player.sample().playbackRate===1.25,
              "HLS supports speed and time jumps without repeated segment seeks")
            timing.setRate(1)
            harness.verify(tools.skipTarget(4000,12000,true)===-1,"automatic skipping defaults off")
            tools.choose("skipIntro",true)
            harness.verify(tools.skipTarget(4000,12000,false)===-1 && tools.skipTarget(4000,12000,true)===7000
              && tools.skipTarget(4000,12000,true)===-1,"skip once while advancing and allow rewinds")
            harness.player.playbackPopup.close()
            var skip=harness.find(harness.player,"finarchySkipSegment")
            harness.player.hideControls()
            harness.verify(skip.visible&&skip.enabled&&skip.text==="Skip intro"&&!harness.player.controlsShown,
              "the actual player offers Skip intro at the paused position even with the fullscreen HUD hidden")
            skip.clicked();harness.advance()
        }else if(harness.step===1){
          if(!harness.player || Math.abs(harness.player.sample().positionMs-7000)>400 || Date.now()-harness.since<400)return
           harness.firstSample=harness.player.sample()
           var levels=harness.calls.filter(c=>c.method==="rememberVolume")
           harness.verify(levels.length===1 && levels[0].params.volume===35 && levels[0].params.playSessionId===fixture.playing.playSessionId,
             "slider saves only its final level and temporary mute does not replace it")
           harness.verify(!harness.find(harness.player,"finarchySkipSegment").visible&&harness.firstSample.paused,"skipping lands at the segment end without resuming paused playback")
          harness.verify(harness.player.captionText==="At seven seconds","seeking HLS uses the same absolute timeline as external captions")
          harness.player.playbackTools.choose("delayMs",2000)
          harness.verify(harness.player.captionText==="Before six seconds","positive delay shows earlier cue at current clock")
          harness.player.playbackTools.choose("delayMs",0)
          harness.verify(harness.firstSample.audioIndex===9&&harness.firstSample.subtitleIndex===4,"HLS progress samples retain original audio/subtitle indexes")
          harness.player.selectAudio(4);harness.advance()
        }else if(harness.step===2){
          if(Date.now()-harness.since<1600)return
          harness.verify(fixture.playbackSyncPending&&fixture.transitioningNext&&!harness.calls.some(x=>x.method==="play"),"changing transcoded audio waits for final progress before renegotiating")
          harness.verify(harness.calls.some(c=>c.method==="rememberPlayerChoice" && c.params.key==="audio" && c.params.value===4),"explicit HLS audio choice saved before restart")
          harness.verify(harness.lastStop&&Math.abs(harness.lastStop.positionMs-7000)<400&&harness.lastStop.paused,"audio renegotiation saves the exact paused absolute position")
          harness.verify(harness.window.fullscreen,"the actual App keeps its native fullscreen window during pending quality/audio transition")
          harness.acknowledge();harness.advance()
        }else if(harness.step===3){
          if(!harness.player || !harness.player.reported || !harness.media || harness.media.playbackState!==MediaPlayer.PausedState)return
          harness.verify(harness.player.selectedAudio===4&&Math.abs(harness.player.sample().positionMs-7000)<400,"renegotiated HLS restores pause/resume and maps the newly selected original audio index")
           harness.verify(harness.window.fullscreen&&harness.player.captionText==="At seven seconds","audio/quality transition retains real fullscreen and caption timing")
           var slider=harness.find(harness.player,"finarchyVolumeSlider")
           harness.verify(harness.player.userMuted&&slider.value===0&&harness.player.sample().volume===0&&harness.player.sample().restoreVolume===35,"audio renegotiation preserves mute while keeping the previous volume available")
           harness.player.toggleMute()
           harness.verify(Math.abs(slider.value-0.35)<0.01&&!harness.player.userMuted,"unmute after audio renegotiation restores the prior 35% level")
            harness.player.toggleMute()
            harness.verify(harness.player.nextUpStartMs===5500&&!fixture.nextUpOpen,"credits marker replaces fallback threshold without opening while paused")
            harness.player.seek(5250)
            harness.advance()
         }else if(harness.step===4){
           if(!harness.player)return
           if(harness.media.playbackState===MediaPlayer.PausedState){
             if(Math.abs(harness.media.position-5250)>100)return
             harness.media.play();return
           }
          if(!fixture.nextUpOpen || !fixture.nextUpItem)return
          var card=harness.find(harness.window.contentItem,"finarchyNextUp")
          var poster=harness.find(card,"finarchyNextUpPoster")
          if(poster.candidateIndex!==1 || poster.children[0].status!==Image.Ready)return
           harness.verify(!!harness.player&&!!fixture.playing&&harness.media.position>=5500&&harness.media.position<7000,"Next Up appears at the credits marker ahead of the five-second fallback, without replacing Player")
          harness.verify(poster.visible&&poster.height>poster.width&&poster.requestedWidth===144,"Next Up displays a portrait preview and falls back cleanly from broken artwork")
          harness.verify(card.visible&&card.width<harness.player.width&&card.x>harness.player.width/2&&card.y+card.height>harness.player.height/2,"Next Up is a compact bottom-right overlay, not a full-screen replacement")
          harness.window.contentItem.children[0].grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/nextup-preview.png"))
          harness.advance()
        }else if(harness.step===5){
          if(Date.now()-harness.since<3300)return
          var card=harness.find(harness.window.contentItem,"finarchyNextUp")
          harness.verify(!!harness.player&&!harness.player.controlsShown&&card.visible&&card.opacity===1,"Next Up remains visible after the real three-second fullscreen HUD timeout")
          harness.window.contentItem.children[0].grabToImage(result=>result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/nextup-hud-hidden.png"))
          harness.advance()
        }else if(harness.step===6){
          if(fixture.playing)return
          harness.verify(fixture.nextUpOpen&&fixture.playbackSyncPending,"actual EndOfMedia preserves the preview and waits for the final progress save")
          harness.verify(harness.lastStop.ended&&harness.lastStop.positionMs>=11900,"natural HLS completion saves its absolute final position")
          harness.advance()
        }else if(harness.step===7){
          if(Date.now()-harness.since<1600)return
          harness.verify(!harness.playedNextAt,"real delayed final-save acknowledgement cannot be bypassed by the autoplay timer")
          harness.acknowledge()
          harness.verify(fixture.nextUpCountdown>0&&fixture.nextUpCountdown<15&&harness.find(harness.window.contentItem,"finarchyNextUp").visible,"the same fifteen-second countdown continues across episode end and final-save acknowledgement")
          harness.advance()
        }else if(harness.step===8){
          if(!fixture.playing || fixture.playing.itemId!=="def" || !harness.player || !harness.player.reported)return
           harness.verify(harness.playedNextAt-harness.nextReadyAt>=15000,"autoplay waits a real fifteen seconds from preview, without manually triggering a timer")
           var request=harness.calls.filter(x=>x.method==="play").slice(-1)[0].params
           harness.verify(request.quality==="720p"&&request.confirmed===true,"next episode retains the explicitly selected transcode quality")
           var slider=harness.find(harness.player,"finarchyVolumeSlider")
           harness.verify(harness.player.userMuted&&slider.value===0&&harness.player.sample().volume===0&&harness.player.sample().restoreVolume===35,"Next Up replacement preserves mute and the selected 35% level")
           harness.player.toggleMute()
           harness.verify(Math.abs(slider.value-0.35)<0.01&&!harness.player.userMuted,"unmute after Next Up restores the prior 35% level")
           harness.verify(harness.window.fullscreen&&!fixture.nextUpOpen,"actual next-episode playback preserves the same native fullscreen window")
          harness.step=100
        }else if(harness.step===100 && harness.player.directPosition>500){
          harness.player.interruptedDirectPlayback()
          harness.verify(harness.player.reconnecting,"HLS interruption starts bounded reconnect")
          harness.step=101
        }else if(harness.step===101 && !harness.player.reconnecting){
          harness.verify(harness.player.directPosition>750 && harness.serial===3 && harness.player.reopenAttempted,"reopened HLS advances within original session")
          // Qt.quit is asynchronous; stop ticking before stop unloads the player.
          stop()
          fixture.stop({failed:true})
          console.log("FINARCHY_STREAMING_CHECK_DONE checks="+harness.checks+" failures="+harness.failures)
          Qt.quit()
        }
      }finally{harness.processing=false}
    }
  }
}
