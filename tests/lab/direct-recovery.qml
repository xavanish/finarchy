import QtQuick
import QtMultimedia
import QtTest 1.0 as Testing
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  property double since: Date.now()
  property int checks: 0
  property int failures: 0
  property bool busy: false
  property bool probeFailed: false
  property bool captureBusy: false
  property string sessionId: ""
  property double checkpoint: 0
  property double finalPosition: 0
  property int audioIndex: -1
  property int subtitleIndex: -1
  readonly property var item: ({id: Quickshell.env("FINARCHY_LAB_MOVIE"), title: "Generated lab movie"})
  readonly property var window: app.data[0]
  readonly property var player: find(window.contentItem, "finarchyPlayer")
  readonly property var media: player ? player.data.find(child => child.objectName === "finarchyMediaPlayer") : null
  readonly property bool clean: !service.playbackSyncPending && !service.playbackSyncError && service.playbackRecoveryCount === 0

  FileView { id: faults; path: Quickshell.env("FINARCHY_LAB_FAULTS") }
  FileView { id: state; path: Quickshell.env("FINARCHY_LAB_OUTPUT") + "/endurance-state.private.json" }
  Testing.TestEvent { id: pointer }
  Finarchy.Service { id: service; windowOpen: true }
  Finarchy.App { id: app; service: service; opened: true }
  Connections {
    target: service
    function onPlaybackStopping() {
      if (test.player) test.finalPosition = test.player.directPosition
    }
  }
  Process {
    id: observer
    command: ["python3", Quickshell.env("FINARCHY_LAB_ENDURANCE_PROBE")]
    onExited: function(code, status) { test.probeFailed = code !== 0 }
  }
  function probe(action) {
    probeFailed = false
    state.setText(JSON.stringify({action: action, session: service.playing ? service.playing.playSessionId : "", finalPosition: finalPosition}))
    observer.running = true
  }
  function find(item, name) {
    if (!item) return null
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child, name)
      if (found) return found
    }
    return null
  }
  function click(control) {
    if (!control || !control.visible || !control.enabled) throw new Error("Playback control unavailable")
    pointer.mouseClick(control, control.width / 2, control.height / 2, Qt.LeftButton, Qt.NoModifier, 0)
  }
  function advance(next) { step = next; since = Date.now() }
  function verify(ok, label) {
    if (!ok) throw new Error(label)
    checks++
    console.log("LAB_OK: " + label)
  }
  function finish() {
    console.log("LAB_RESULT: " + JSON.stringify({checks: checks, failures: failures}))
    Qt.quit()
  }
  function playingPast(position) {
    return player && player.reported && media && media.hasVideo && media.playbackState === MediaPlayer.PlayingState
      && !player.reconnecting && player.directPosition > position
  }
  function stall(phase, rejectReopen) {
    faults.setText(JSON.stringify({rejectStop: false, stallDirect: phase, rejectDirect: rejectReopen}))
  }

  Timer {
    interval: 50; running: true; repeat: true
    onTriggered: {
      if (test.busy) return
      test.busy = true
      try {
        var elapsed = Date.now() - test.since
        if (test.step === 99) {
          if (elapsed > 5000 || (!service.playing && !service.playbackSyncPending)) test.finish()
          return
        }
        if (elapsed > 60000) throw new Error("Direct Play stage " + test.step + " timed out")
        if (observer.running) return
        if (test.probeFailed) throw new Error("Read-only Jellyfin playback probe failed")
        switch (test.step) {
        case 0:
          if (!service.ready) return
          test.verify(service.configured && service.server === Quickshell.env("FINARCHY_LAB_SERVER") && test.clean, "fresh isolated profile")
          test.probe("baseline")
          test.advance(1)
          break
        case 1:
          service.play(test.item, true, {quality: "direct", startMuted: true})
          test.advance(2)
          break
        case 2:
          if (!test.playingPast(500)) return
          test.verify(test.player.directHttp && service.playing.playMethod === "DirectPlay", "actual HTTP Direct Play is decoding video")
          var tracks = service.playing.audioTracks
          var subtitles = service.playing.subtitles
          test.audioIndex = tracks.find(track => track.index !== test.player.selectedAudio && track.available !== false).index
          test.subtitleIndex = subtitles.find(track => track.text).index
          test.player.selectAudio(test.audioIndex)
          test.player.selectSubtitle(test.subtitleIndex)
          test.verify(test.player.selectedAudio === test.audioIndex && test.player.selectedSubtitle === test.subtitleIndex
            && test.player.userMuted, "the running fixture accepts the chosen tracks and mute")
          test.player.togglePause()
          test.player.seek(120000)
          test.advance(3)
          break
        case 3:
          if (elapsed < 14000) return
          test.verify(test.media.playbackState === MediaPlayer.PausedState && !test.player.reopenAttempted && !test.player.watchDirectProgress,
            "intentional pause and seek do not trip the watchdog past its deadline")
          test.player.togglePause()
          test.advance(4)
          break
        case 4:
          if (!test.playingPast(121000)) return
          test.verify(test.media.position < 125000 && !test.player.reopenAttempted, "healthy ranged seek advances near its target without a reconnect")
          test.player.seek(110000)
          test.advance(40)
          break
        case 40:
          if (!test.playingPast(111000) || test.player.directPosition >= 115000) return
          test.verify(!test.player.reopenAttempted, "backward seek confirms the new timeline before recovery")
          test.sessionId = service.playing.playSessionId
          test.stall("recover", false)
          test.advance(5)
          break
        case 5:
          if (!test.player || !test.player.reconnecting) return
          test.checkpoint = test.player.sample().positionMs
          test.verify(test.find(test.player, "finarchyReconnecting").visible && test.checkpoint > 110000,
            "a live body stall displays Reconnecting and keeps the advancing clock checkpoint")
          test.advance(6)
          break
        case 6:
          if (!test.playingPast(test.checkpoint + 750)) return
          test.verify(test.media.position < test.checkpoint + 5000 && service.playing.playSessionId === test.sessionId,
            "decoded playback advances near its checkpoint in the same Jellyfin session")
          test.verify(test.player.selectedAudio === test.audioIndex && test.player.selectedSubtitle === test.subtitleIndex
            && test.player.userMuted, "the selected audio, subtitle and mute survive reopening (audio "
            + test.player.selectedAudio + "/" + test.audioIndex + ", subtitle " + test.player.selectedSubtitle
            + "/" + test.subtitleIndex + ", muted " + test.player.userMuted + ")")
          test.captureBusy = true
          test.player.grabToImage(image => {
            if (!image.saveToFile(Quickshell.env("FINARCHY_LAB_OUTPUT") + "/direct-reconnected.png"))
              console.log("LAB_FAIL: failed to save the resumed picture")
            test.captureBusy = false
          })
          test.probe("playing")
          test.advance(7)
          break
        case 7:
          if (test.captureBusy) return
          service.stop()
          test.advance(8)
          break
        case 8:
          if (!test.clean) return
          faults.setText('{"rejectStop":false}')
          service.play(test.item, true, {quality: "direct", startMuted: true, audioIndex: test.audioIndex, subtitleIndex: test.subtitleIndex})
          test.advance(9)
          break
        case 9:
          if (!test.playingPast(750)) return
          test.player.seek(20000)
          test.advance(90)
          break
        case 90:
          if (!test.playingPast(21000)) return
          test.sessionId = service.playing.playSessionId
          test.stall("persistent", true)
          test.advance(10)
          break
        case 10:
          if (!test.player || !test.player.reconnecting) return
          test.checkpoint = test.player.sample().positionMs
          test.advance(11)
          break
        case 11:
          if (service.playing || !test.clean) return
          var resume = test.find(test.window.contentItem, "finarchyResumeInterrupted")
          test.verify(resume.visible && resume.enabled && Math.abs(test.finalPosition - test.checkpoint) < 100
            && service.interruptedPlayback.options.interruptedPosition === test.checkpoint,
            "failed reconnect offers manual Resume and keeps the early checkpoint")
          test.probe("early-final")
          test.advance(12)
          break
        case 12:
          test.verify(true, "fresh Jellyfin read confirms the failed session stopped without completion and its early position fell below the server's resume threshold")
          faults.setText('{"rejectStop":false}')
          test.click(test.find(test.window.contentItem, "finarchyResumeInterrupted"))
          test.advance(13)
          break
        case 13:
          if (!test.playingPast(test.checkpoint + 500)) return
          test.verify(test.media.position < test.checkpoint + 5000 && service.playing.playSessionId !== test.sessionId,
            "manual Resume opens a fresh session at the local checkpoint despite the server's threshold")
          test.player.seek(125000)
          test.advance(130)
          break
        case 130:
          if (!test.playingPast(126000)) return
          test.stall("cancel", false)
          test.advance(14)
          break
        case 14:
          if (!test.player || !test.player.reconnecting) return
          test.click(test.find(test.player, "finarchyPlayerBackButton"))
          test.advance(15)
          break
        case 15:
          if (elapsed < 2000 || !test.clean) return
          test.verify(!service.playing && !service.interruptedPlayback, "Back cancels reconnect without restarting playback")
          test.probe("final")
          test.advance(16)
          break
        case 16:
          test.verify(true, "fresh Jellyfin read confirms cancelled playback has no stale session or false completion")
          faults.setText('{"rejectStop":false}')
          service.play(test.item, false, {quality: "direct", startMuted: true})
          test.advance(17)
          break
        case 17:
          if (!test.playingPast(test.finalPosition + 750)) return
          test.stall("replace", false)
          test.advance(18)
          break
        case 18:
          if (!test.player || !test.player.reconnecting) return
          test.checkpoint = test.player.sample().positionMs
          service.play({id: Quickshell.env("FINARCHY_LAB_EPISODE1"), title: "Generated lab episode"},
            true, {quality: "direct", startMuted: true})
          test.advance(19)
          break
        case 19:
          if (!test.playingPast(1000)) return
          test.verify(service.playing.itemId === Quickshell.env("FINARCHY_LAB_EPISODE1") && !test.player.reopenAttempted,
            "choosing a different item cancels the old reconnect")
          service.stop()
          test.finalPosition = test.checkpoint
          test.advance(20)
          break
        case 20:
          if (!test.clean) return
          test.probe("final")
          test.advance(21)
          break
        case 21:
          test.verify(true, "replacing the item preserved the interrupted movie checkpoint and left no stale session")
          test.finish()
          break
        }
      } catch (error) {
        test.failures++
        console.log("LAB_FAIL: " + error)
        faults.setText('{"rejectStop":false}')
        if (service.playing) service.stop()
        test.advance(99)
      } finally {
        test.busy = false
      }
    }
  }
}
