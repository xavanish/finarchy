import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Item {
  id: root
  required property var service
  required property var player
  required property var surface
  required property bool blocked
  readonly property var timing: player?.sessionControls || null
  readonly property var session: service?.playing || null
  readonly property bool current: !!session && !!surface.visible && timing?.session===session && !!timing.ready
  readonly property bool solo: current && !blocked && !session.together && !service.backendActionPending &&
    !service.serverBusy && !service.transitioningNext && !service.actionMode
  readonly property bool paused: !current || !!player.paused
  readonly property bool keepAwake: current && !paused && service.clientSettings?.keepAwake===true
  readonly property bool mediaEnabled: solo && service.clientSettings?.desktopMedia===true
  readonly property bool connected: !!bridge.item?.available
  visible:false

  IdleInhibitor {
    window:root.surface
    enabled:root.keepAwake
  }
  function snapshot() {
    if (!current) return null
    const sample=player.sample()
    // No item, account, session ID, server strings, artwork or routes on IPC.
    return {position:Math.max(0,Math.round(timing.positionMs)),duration:Math.max(0,Math.round(timing.durationMs)),
      paused:paused,speed:timing.speed,volume:sample.muted?0:sample.volume/100,seekable:timing.canSeek}
  }
  function publish() {
    const state=snapshot()
    if (service && service.desktopStatus!==undefined)
      service.desktopStatus=state ? Object.assign({session:session.playSessionId},state) : null
    if (mediaEnabled && connected && bridge.item.owner===session)
      bridge.item.write(JSON.stringify(state)+"\n")
  }
  onCurrentChanged:Qt.callLater(publish)
  onPausedChanged:Qt.callLater(publish)
  onSessionChanged: {
    bridge.active=false
    Qt.callLater(syncBridge)
  }
  onMediaEnabledChanged:syncBridge()
  function syncBridge() {
    bridge.active=mediaEnabled
    Qt.callLater(publish)
  }
  Timer { interval:1000; repeat:true; running:root.current; onTriggered:root.publish() }
  Timer { id:afterSeek; interval:150; onTriggered:root.publish() }
  function seek(ms) {
    if (!solo || !timing.canSeek || !Number.isSafeInteger(ms) || ms<0 || ms>=timing.durationMs) return
    timing.manualSeek()
    timing.jump(ms)
    afterSeek.restart()
  }
  function receive(owner,line) {
    if (!mediaEnabled || owner!==session || line.length>128) return
    let message
    try { message=JSON.parse(line) } catch (_) { return }
    switch(message?.action) {
    case "PlayPause": player.togglePause(); break
    case "Play":
    case "Pause":
      const desired=message.action==="Pause"
      if (session.advanced) player.set("pause",desired)
      else if (paused!==desired) player.togglePause()
      break
    case "Seek": seek(message.ms); break
    case "Stop": service.stop(); break
    }
  }
  Loader {
    id:bridge
    active:false
    sourceComponent: Process {
      id:worker
      property var owner:null
      property bool available:false
      command:["/usr/bin/python3","-I",root.service.pluginDir+"/scripts/mpris.py"]
      stdinEnabled:true
      Component.onCompleted:{owner=root.session; running=true}
      onStarted:{available=true; Qt.callLater(root.publish)}
      stdout:SplitParser {
        onRead:line=>{if(bridge.active && bridge.item===worker)root.receive(worker.owner,line)}
      }
      onExited:{
        available=false
        if (bridge.active && bridge.item===worker && root.mediaEnabled && owner===root.session)
          root.service.notice=qsTr("Desktop media controls unavailable. Check python-gobject and your session bus.")
      }
    }
  }
}
