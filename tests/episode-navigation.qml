import QtQuick
import QtTest as Testing
import Quickshell
import "ui" as Finarchy

// Real player and controls with isolated media, episode lookup and save replies.
ShellRoot {
  id: test
  property int stage: 0
  property int checks: 0
  property int failures: 0
  property int syncVersion: 0
  property int playCount: 0
  property var lastPlay: null
  property var lastStop: null
  property double clickedPosition: 0
  readonly property var first: ({id:"first",title:"Episode 1"})
  readonly property var middle: ({id:"middle",title:"Episode 2"})
  readonly property var last: ({id:"last",title:"Episode 3"})
  readonly property var window: app.data[0]
  readonly property var player: find(window.contentItem,"finarchyPlayer")
  readonly property var previousButton: find(player,"finarchyPreviousEpisode")
  readonly property var nextButton: find(player,"finarchyNextEpisode")
  Testing.TestEvent { id: pointer }

  function find(item,name) {
    if (!item) return null
    if (item.objectName===name) return item
    for (var child of item.children || []) {
      var found=find(child,name)
      if (found) return found
    }
    return null
  }
  function verify(ok,label) {
    checks++
    if (!ok) failures++
    console.log((ok?"CHECK_OK: ":"CHECK_FAILED: ")+label)
  }
  function acknowledge() {
    fixture.applyPlaybackSync({version:++syncVersion,pending:0,recovery:0,state:"saved",
      finished:true,playSessionId:lastStop.playSessionId})
    fixture.maybePlayAfterSync()
  }
  function click(button) {
    return pointer.mouseClick(button,button.width/2,button.height/2,Qt.LeftButton,Qt.NoModifier,0)
  }
  Finarchy.Service {
    id: fixture
    backendEnabled: false
    ready: true
    configured: true
    windowOpen: true
    server: "https://episodes.example.invalid"
    userId: "viewer"
    function call(method, params, callback) {
      if (method==="play") {
        test.playCount++
        test.lastPlay=params
        var movie=params.itemId==="movie"
        callback({itemId:params.itemId,title:params.title,playSessionId:"episode-test-"+test.playCount,
          type:movie?"Movie":"Episode",seriesId:movie?"":"series",quality:params.quality,
          url:"file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/transport.mp4",
          reportProgress:true,durationMs:40000,positionMs:params.itemId==="last"?3500:0,
          startVolume:params.startVolume,selectedSubtitle:-1},"")
      } else if (method==="episodeNeighbors") {
        var id=fixture.playing.itemId
        callback({previous:id==="first"?null:id==="last"?test.middle:test.first,
          next:id==="last"?null:id==="first"?test.middle:test.last},"")
      } else if (method==="stop") {
        test.lastStop=params
        callback({},"")
      } else if (callback) callback({},"")
    }
  }
  Finarchy.App { id: app; service: fixture; opened: true }
  Component.onCompleted: fixture.play({id:"movie",title:"Standalone movie"},false,{startMuted:true})

  Timer {
    interval: 70; running: true; repeat: true
    onTriggered: {
      var playing=fixture.playing
      var ready=test.player && test.player.reported && playing
      if (test.stage===0 && ready) {
        test.verify(!test.previousButton && !test.nextButton,"standalone movies have no episode transport buttons")
        test.stage++
        fixture.play(test.middle,false,{startVolume:38,startMuted:true})
        test.acknowledge()
      } else if (test.stage===1 && ready && playing.itemId==="middle" && test.player.sample().positionMs>500) {
        if (!test.window.fullscreen) {app.togglePlaybackFullscreen(); return}
        test.verify(test.previousButton.visible && test.previousButton.enabled && test.nextButton.visible
          && test.nextButton.enabled,"both directions are available in the fullscreen player")
        test.clickedPosition=test.player.sample().positionMs
        test.stage++
        test.verify(test.click(test.nextButton),"the Next episode button receives a pointer click")
      } else if (test.stage===2) {
        test.verify(!playing && fixture.playbackSyncPending && test.playCount===2,"Next waits for the current episode's final save")
        test.verify(test.lastStop && Math.abs(test.lastStop.positionMs-test.clickedPosition)<250 && test.lastStop.ended!==true,
          "switching saves the actual position without reporting natural completion")
        fixture.applyPlaybackSync({version:++test.syncVersion,pending:0,recovery:1,state:"error"})
        fixture.maybePlayAfterSync()
        test.verify(!fixture.playing && test.playCount===2,"failed progress save still blocks switching")
        test.stage++
        test.acknowledge()
      } else if (test.stage===3 && ready && playing.itemId==="last") {
        test.verify(test.window.fullscreen && test.player.userMuted && Math.abs(test.player.rememberedVolume-.38)<.01,
          "episode switch retains fullscreen, mute and remembered volume")
        test.verify(test.lastPlay.fromStart===false && test.lastPlay.expectedSeriesId==="series"
          && test.lastPlay.quality==="direct" && test.player.sample().positionMs>=3250,"Next uses a fresh resume position and the same playback quality")
        test.verify(test.previousButton.enabled && !test.nextButton.enabled,"the last episode disables Next")
        test.stage++
        test.verify(test.click(test.previousButton),"the Previous episode button receives a pointer click")
        test.acknowledge()
      } else if (test.stage===4 && ready && playing.itemId==="middle") {
        test.verify(test.lastPlay.itemId==="middle","Previous returns to the preceding episode")
        test.stage++
        test.click(test.previousButton)
        test.acknowledge()
      } else if (test.stage===5 && ready && playing.itemId==="first") {
        test.verify(!test.previousButton.enabled && test.nextButton.enabled,"the first episode disables Previous")
        console.log("FINARCHY_EPISODE_NAVIGATION_DONE checks="+test.checks+" failures="+test.failures)
        Qt.exit(test.failures?1:0)
      }
    }
  }
}
