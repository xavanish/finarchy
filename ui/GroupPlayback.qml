import QtQuick
import QtMultimedia

// Only server commands move the shared playhead. Local audio and captions
// remain independent. Wait for the first decoded frame before reporting ready.
Item {
  id: root
  required property var room
  required property var player
  required property var media
  property bool started: false
  property bool buffering: false
  property double pendingSeek: 0
  property var scheduled: null
  property var anchor: null
  readonly property bool live: !!room && room.active && !player.stopping
  readonly property bool playing: media.playbackState === MediaPlayer.PlayingState
  function prepared() {
    if (!live) return
    started = true
    room.status = qsTr("Waiting for group…")
    room.report(false,media.position,false)
    if (room.command) schedule()
  }
  function requestSeek(target) {
    if (!started || !live) return
    pendingSeek = Math.round(target)
    debounce.restart()
  }
  Timer {
    id: debounce
    interval: 140
    onTriggered: if (root.live) root.room.send("seek",{positionMs:root.pendingSeek})
  }
  Connections {
    target:root.room
    function onInstruction() { root.schedule() }
  }
  function schedule() {
    if (!live || !room.command) return
    if (room.command.type === "Stop" && !started) { player.service.stop(); return }
    if (!started) return
    scheduled = room.command
    anchor = null
    readyAfterSeek.stop()
    apply.interval = Math.max(1,Math.round(scheduled.when-room.now()))
    apply.restart()
  }
  Timer {
    id: apply
    onTriggered: {
      if (!root.live) return
      var cmd = root.scheduled
      if (cmd.type === "Stop") { root.player.service.stop(); return }
      var play = cmd.type === "Unpause"
      var target = cmd.position + (play ? Math.max(0,root.room.now()-cmd.when) : 0)
      target = Math.min(target,root.player.durationMs)
      root.player.wantsPlayback = play
      if (!play) root.media.pause()
      if (Math.abs(root.media.position-target) > (play ? 140 : 30)) root.player.applySeek(target)
      if (play) {
        root.anchor = cmd
        root.media.play()
      } else if (cmd.type === "Seek") {
        readyAfterSeek.restart()
      }
    }
  }
  Timer {
    id:readyAfterSeek
    interval:150
    onTriggered: if (root.live && !root.buffering) root.room.report(false,root.media.position,root.playing)
  }
  Timer {
    interval:600
    running:root.live && root.started && !root.buffering && root.player.wantsPlayback
      && (root.media.mediaStatus === MediaPlayer.StalledMedia || root.media.mediaStatus === MediaPlayer.BufferingMedia)
    onTriggered:{
      root.buffering = true
      root.room.report(true,root.media.position,root.playing)
    }
  }
  Connections {
    target:root.media
    function onMediaStatusChanged() {
      if (!root.live || !root.buffering || root.media.mediaStatus !== MediaPlayer.BufferedMedia) return
      root.buffering = false
      root.room.report(false,root.media.position,root.playing)
    }
  }
  Timer {
    interval:3000
    repeat:true
    running:root.live && root.playing && !!root.anchor && !root.buffering
    onTriggered:{
      var target = root.anchor.position + root.room.now() - root.anchor.when
      if (target >= 0 && target < root.player.durationMs && Math.abs(root.media.position-target)>450)
        root.player.applySeek(target)
    }
  }
}
