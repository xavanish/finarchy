import QtQuick
import QtMultimedia
import Quickshell
import QtTest 1.3 as Testing
import "ui" as Finarchy

// Real wall-clock regression: never call hideControls() or Timer.triggered().
// Local silent media only; no backend, account, live playback or server writes.
ShellRoot {
  id: harness
  property int failures: 0
  property int checks: 0
  property int step: 0
  property bool processing: false
  property double started: Date.now()
  property double since: 0
  property var originalSession: null
  property string originalSource: ""
  readonly property string fixtureDir: Quickshell.env("FINARCHY_TEST_DIR")
  function verify(condition, message) {
    checks++
    if (condition) console.log("CHECK_OK: " + message)
    else { failures++; console.error("CHECK_FAILED: " + message) }
  }
  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    for (var child of (item.children || [])) {
      var result = find(child, name)
      if (result) return result
    }
    return null
  }
  function capture(name) {
    player.grabToImage(function(result) { if(!result.saveToFile(harness.fixtureDir + "/" + name + ".png"))harness.verify(false,"could not save HUD screenshot") })
  }
  function next() { step++; since = Date.now() }
  function idle() { return Date.now() - since > 3500 }
  function clickVideo() {
    input.mouseMove(video,video.width/3,video.height/3,0,Qt.NoButton,Qt.NoModifier)
    input.mouseClick(video,video.width/3,video.height/3,Qt.LeftButton,Qt.NoModifier,25)
  }
  function doubleClickVideo() {
    input.mouseMove(video,video.width/3,video.height/3,0,Qt.NoButton,Qt.NoModifier)
    input.mouseDoubleClickSequence(video,video.width/3,video.height/3,Qt.LeftButton,Qt.NoModifier,25)
  }
  function clickSettled() { return Date.now() - since > Qt.styleHints.mouseDoubleClickInterval + 150 }
  function verifyHidden(label) {
    verify(!player.controlsShown && player.hudOpacity === 0, label + ": real inactivity hides the HUD")
    verify(find(player,"finarchyPlayerControls").opacity < 0.01 && back.opacity < 0.01 && fullscreenButton.opacity < 0.01, label + ": title/transport/both icons finish fading")
    verify(!back.enabled && !fullscreenButton.enabled, label + ": invisible icons cannot receive clicks")
    verify(player.data.find(x => x.objectName === "finarchyPlayerActivity").cursorShape === Qt.BlankCursor, label + ": cursor is blank")
    verify(find(player,"finarchySubtitleBackground").visible, label + ": subtitles remain visible")
  }
  property var media: player.data.find(x => x.objectName === "finarchyMediaPlayer")
  property var back: find(player,"finarchyPlayerBackButton")
  property var fullscreenButton: find(player,"finarchyFullscreenButton")
  property var video: find(player,"finarchyVideoOutput")
  property var selector: find(player,"finarchySubtitleSelector")

  QtObject {
    id: fixtureService
    property var playing: ({url:"file://" + harness.fixtureDir + "/sample.mp4",title:"Local fullscreen inactivity fixture",playSessionId:"hud-fixture",reportProgress:false,positionMs:0,selectedSubtitle:2,subtitles:[{index:2,label:"Fixture captions",text:true,external:true}]})
    property var clientSettings: ({defaultVolume:0})
    property int selectedSubtitle: 2
    property string lastError: ""
    property int stops: 0
    signal playbackStopping()
    function stop() { stops++ }
    function loadSubtitle(index, callback) { callback({cues:[{start:0,end:600000,text:"Subtitles stay visible while every control fades."}]},"") }
    function updatePlayback() {}
    function chooseVolume(sessionId, level) {}
    function reportPlayback() {}
  }
  FloatingWindow {
    id: window
    title: "Finarchy fullscreen inactivity fixture"
    implicitWidth: 1100
    implicitHeight: 760
    visible: true
    Finarchy.Player {
      id: player
      anchors.fill: parent
      service: fixtureService
      fullscreen: window.fullscreen
      onFullscreenRequested: window.fullscreen = !window.fullscreen
      Testing.TestEvent { id: input }
      Component.onCompleted: harness.media.loops = MediaPlayer.Infinite
    }
  }
  Timer {
    interval: 50; running: true; repeat: true
    onTriggered: {
      if(harness.processing) return
      harness.processing = true
       try {
       if (harness.step === 0) {
         if (Date.now() - harness.started < 1000 || !player.hasPlayed) return
         if (!window.fullscreen) { window.fullscreen = true; return }
        harness.originalSession = fixtureService.playing; harness.originalSource = String(harness.media.source)
        harness.media.pause();player.forceActiveFocus()
        input.mouseMove(harness.fullscreenButton,harness.fullscreenButton.width/2,harness.fullscreenButton.height/2,0,Qt.NoButton,Qt.NoModifier)
        harness.verify(harness.fullscreenButton.hovered,"fixture leaves the pointer resting over the fullscreen icon")
        harness.verify(harness.media.playbackState === MediaPlayer.PausedState,"fixture starts paused in a real fullscreen window")
        harness.next()
      } else if (harness.step === 1 && harness.idle()) {
        harness.verifyHidden("Paused, pointer stationary over fullscreen icon")
        harness.capture("hud-paused-idle")
        input.keyClick(Qt.Key_A,Qt.NoModifier,0)
        harness.verify(player.controlsShown,"an actual ordinary keypress reveals the hidden HUD")
        harness.next()
      } else if (harness.step === 2 && harness.idle()) {
        harness.verifyHidden("After keypress with no subsequent input")
        input.mouseMove(harness.video,harness.video.width/2,harness.video.height/2,0,Qt.NoButton,Qt.NoModifier)
        harness.verify(player.controlsShown,"actual mouse/touchpad-style movement reveals all controls")
        harness.media.play();harness.next()
      } else if (harness.step === 3 && harness.idle()) {
        harness.verifyHidden("Playing, pointer stationary over video")
        harness.capture("hud-playing-idle")
        input.keyClick(Qt.Key_Space,Qt.NoModifier,0)
        harness.verify(player.controlsShown && harness.media.playbackState === MediaPlayer.PausedState,"Space both reveals the HUD and preserves the pause shortcut")
        var slider=harness.find(player,"finarchyVolumeSlider")
        slider.forceActiveFocus();input.keyClick(Qt.Key_Right,Qt.NoModifier,0)
        harness.verify(player.controlsShown && player.sample().volume > 0,"focused slider keyboard input reveals controls without losing its normal action")
        harness.next()
      } else if (harness.step === 4 && harness.idle()) {
        harness.verifyHidden("Paused with keyboard focus previously in slider")
        input.keyClick(Qt.Key_A,Qt.NoModifier,0)
        harness.verify(player.controlsShown,"hidden controls release focus so the next ordinary key wakes the HUD")
        harness.selector.popup.open();harness.next()
      } else if (harness.step === 5 && harness.idle()) {
        harness.verifyHidden("Open subtitle menu without further input")
        harness.verify(!harness.selector.popup.visible,"inactivity closes the subtitle popup rather than leaving part of the UI visible")
        harness.verify(fixtureService.stops === 0 && fixtureService.playing === harness.originalSession && String(harness.media.source) === harness.originalSource,"HUD inactivity never stops/replaces the source or playback session")
         harness.verify(fixtureService.lastError === "","local fixture finishes without player errors")
         harness.doubleClickVideo();harness.next()
       } else if (harness.step === 6 && harness.clickSettled()) {
         harness.verify(!window.fullscreen && harness.media.playbackState === MediaPlayer.PausedState,"double-click exits fullscreen without resuming paused video")
         harness.clickVideo();harness.next()
       } else if (harness.step === 7 && harness.clickSettled()) {
         harness.verify(!window.fullscreen && harness.media.playbackState === MediaPlayer.PlayingState,"single click still resumes playback without toggling fullscreen")
         harness.doubleClickVideo();harness.next()
       } else if (harness.step === 8 && harness.clickSettled()) {
         harness.verify(window.fullscreen && harness.media.playbackState === MediaPlayer.PlayingState,"double-click enters fullscreen without pausing playing video")
         fixtureService.clientSettings = {defaultVolume:0,clickPause:false}
         harness.clickVideo();harness.next()
       } else if (harness.step === 9 && harness.clickSettled()) {
         harness.verify(window.fullscreen && harness.media.playbackState === MediaPlayer.PlayingState,"disabled click-to-pause leaves playback state unchanged")
         harness.doubleClickVideo();harness.next()
       } else if (harness.step === 10 && harness.clickSettled()) {
         harness.verify(!window.fullscreen && harness.media.playbackState === MediaPlayer.PlayingState,"double-click still toggles fullscreen with click-to-pause disabled")
         console.log("FINARCHY_FULLSCREEN_CHECK_DONE checks=" + harness.checks + " failures=" + harness.failures)
         harness.step = 11
        Qt.quit()
      }
      } finally { harness.processing = false }
    }
  }
  Timer { interval: 28000; running: true; onTriggered: {console.error("CHECK_FAILED: fullscreen real-time fixture timed out at step " + harness.step);Qt.quit()} }
}
