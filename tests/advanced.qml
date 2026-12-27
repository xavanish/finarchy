import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  property var reports: []
  property var finalSample
  property var savedVolume
  property bool captured: false
  property double clickedAt: 0
  property var pending
  Timer {
    id: reply
    interval: 250
    onTriggered: {
      test.check(!!test.find(app.data[0].contentItem,"finarchyAdvancedPlayer"),"player appears before the server replies")
      test.pending(fixture.clip,"")
    }
  }
  function find(item, name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child,name)
      if (found) return found
    }
    return null
  }
  function check(ok, label) {
    if (!ok) { console.error("ERROR: " + label); Qt.quit() }
    else console.log("PASS: " + label)
  }
  Finarchy.Service {
    id: fixture
    backendEnabled: false
    configured: true
    ready: true
    windowOpen: true
    playbackQuality: "720p"
    clientSettings: ({defaultVolume:35})
    detail: ({id:"demo", type:"Movie", title:"Test"})
    selectedSubtitle: 6
    property var clip: ({url:"file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/sample.mp4",
      playMethod:"DirectPlay",itemId:"demo",type:"Movie",playerChoices:{size:30,delayMs:-300},
      title:"Test",playSessionId:"fixture",reportProgress:true,positionMs:1000,startPaused:true,
      startMuted:true,defaultAudioIndex:7,audioTracks:[{index:4,nativeIndex:0,label:"A"},{index:7,nativeIndex:1,label:"B"}],
      selectedSubtitle:6,subtitles:[{index:6,external:true,text:true,label:"External"}]})
    function call(method, params, callback) {
      if (method === "play") {
        test.check(params.quality === "direct" && params.subtitleIndex === 6, "Details selects Direct Play with chosen subtitles")
        test.pending=callback
        reply.start()
      }
      if (method === "subtitle") callback({cues:[{start:0,end:5800,text:"Example"}]},"")
      if (method === "playback") test.reports.push(params)
      if (method === "rememberVolume") test.savedVolume = params
      if (method === "stop") test.finalSample = params
    }
  }
  Finarchy.App { id:app; service:fixture; opened:true }
  Timer {
    interval: 100; running: true; repeat: true
    onTriggered: {
      var content = app.data[0].contentItem
      var player = test.find(content,"finarchyAdvancedPlayer")
      if (test.finalSample) {
        if (test.step===4) {
          test.check(!test.finalSample.failed && !app.playbackFullscreen && !player,"Stop restores the details page after reopening")
          test.check(test.savedVolume?.volume===23 && test.savedVolume.playSessionId==="fixture","immediate Stop flushes the last mpv volume change")
          Qt.quit()
          return
        }
        test.check(test.step === 3 && test.finalSample.positionMs >= 2400 && !test.finalSample.failed, "mpv quit saves last position")
        test.finalSample=null
        fixture.handleLine(JSON.stringify({method:"playback.sync",params:{userId:fixture.userId,
          server:fixture._syncServer,version:1,playSessionId:"fixture",finished:true,state:"saved",pending:0,recovery:0}}))
        test.step=4
      } else if (!player) {
        var button = test.find(content,"finarchyAdvancedPlay")
        if (button && button.visible && button.enabled && !fixture.playing) {test.clickedAt=Date.now();button.clicked()}
      } else if (test.step === 0 && player.ready && player.state.sid > 0) {
        console.log("Paused frame ready after simulated 250 ms server delay (ms):",Date.now()-test.clickedAt)
        test.check(!player.settingsPopup.visible,"settings closed on entry")
        player.grabToImage(result=>{
          test.captured=result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/embedded.png")
        })
        test.step=-1
      } else if (test.step===-1 && test.captured) {
        test.find(player,"advancedFullscreen").clicked()
        test.step=-2
      } else if (test.step===-2 && app.playbackFullscreen) {
        test.check(player.fullscreen,"fullscreen uses Finarchy's window")
        test.find(player,"advancedFullscreen").clicked()
        test.check(test.reports[0].action === "start" && player.position >= 900 && player.position < 1200, "paused resume and start report")
        test.check(player.state.pause && player.state.mute && player.state.volume === 35 && player.audio === 7, "mute, volume and audio track")
        test.check(player.subtitle === 6 && !player.warning, "external SRT loaded by mpv")
        test.check(player.initialized && player.width===player.parent.width,"embedded surface fills the player")
        test.find(player,"advancedSettings").clicked()
        test.check(player.settingsPopup.visible,"settings open over the video")
        var tools=test.find(player.settingsPopup.contentItem,"finarchyPlaybackTools")
        test.check(tools.captionSize===30 && player.state["sub-delay"]===-0.3,"saved subtitle adjustments restored")
        tools.choose("delayMs",500)
        player.settingsPopup.close()
        player.set("tone-mapping","hable")
        player.set("interpolation",true)
        player.set("video-sync-max-video-change",5)
        player.selectSubtitle(-1)
        player.set("aid",1)
        player.updateEq([2,-1,3])
        player.set("pause",false)
        test.step=1
      } else if (test.step === 1 && player.position >= 1700) {
        test.check(player.audio === 4 && player.state["sub-delay"] === 0.5 && !player.state.sid, "audio switch, subtitle timing and Off")
        test.check(player.state.af.length === 3 && !player.warning, "three active EQ filters")
        test.check(player.state["tone-mapping"]==="hable" && player.state.interpolation && player.state["video-sync-max-video-change"] === 5, "mpv acknowledged display options")
        player.send(["seek",2.5,"absolute"])
        test.step++
      } else if (test.step === 2 && player.position >= 2500 && test.reports.some(r => r.action === "checkpoint")) {
        test.check(!player.warning && test.reports.filter(r => r.action === "start").length === 1,"advancing clock and checkpoint")
        console.log("Decoder:",player.state["hwdec-current"],"Display sync:",player.state["display-sync-active"])
        test.step++
        player.send(["quit"])
      } else if (test.step===4 && player.ready) {
        test.check(!test.savedVolume,"mpv startup volume is not saved as a manual choice")
        player.changeVolume(23)
        test.find(player,"advancedStop").clicked()
      }
    }
  }
  Timer { interval: 12000; running:true; onTriggered:test.check(false,"timeout step "+test.step) }
}
