import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "theme" as Commons

Item {
  id: root
  objectName: "finarchyAdvancedPlayer"
  required property var service
  readonly property bool headless: !service.backendEnabled && Quickshell.env("QT_QPA_PLATFORM") === "offscreen"
  readonly property bool controlsShown: false
  readonly property var prefs: service.clientSettings || ({})
  property var session
  property var state: ({})
  readonly property bool cpuOnly: String(state.hwdec) === "no"
  readonly property bool hdrHint: state["target-colorspace-hint"] === true
  property bool ready: false
  property bool stopping: false
  property int subtitle: -1
  property int generation: 0
  property string warning: ""
  readonly property int audio: {
    var track = ((session || {}).audioTracks || []).find(t => t.nativeIndex === state.aid - 1)
    return track ? track.index : -1
  }
  readonly property double position: Math.round((state["time-pos"] || 0) * 1000)
  readonly property double duration: Math.round((state.duration || 0) * 1000) || (session || {}).durationMs || 0

  function send(command, id) {
    if (bridge.running && !stopping)
      bridge.write(JSON.stringify({command:command, request_id:id || 0}) + "\n")
  }
  function set(name, value) { send(["set_property", name, value], 1) }
  function launch() {
    var volume = session.startVolume ?? prefs.defaultVolume ?? 80
    set("volume", volume)
    set("mute", !!session.startMuted)
    set("pause", !!session.startPaused)
    var track = (session.audioTracks || []).find(t => t.index === session.defaultAudioIndex && t.nativeIndex >= 0)
    if (track) set("aid", track.nativeIndex + 1)
    set("sub-color", ({Yellow:"#ffff00", Cyan:"#00ffff", Green:"#80ff80"})[prefs.subtitleColor] || "#ffffff")
    set("sub-bold", prefs.subtitleBold !== false)
    set("sub-align-y", prefs.subtitlePosition === "Top" ? "top" : "bottom")
    if (prefs.subtitleBackground !== "None") {
      set("sub-border-style", "background-box")
      set("sub-back-color", prefs.subtitleBackground === "Opaque" ? "#ff000000" : "#99000000")
    }
    set("sub-scale", size.value)
    var properties = ["pause","volume","mute","aid","sid","seekable","duration","time-pos",
                      "hwdec-current","container-fps","display-fps","display-sync-active",
                      "video-params/gamma","video-target-params/gamma","sub-delay","af",
                      "interpolation","hwdec","target-colorspace-hint","video-sync-max-video-change"]
    properties.forEach((key,i) => send(["observe_property", i + 1, key]))
    send(["loadfile", session.url, "replace", -1, {start:String((session.positionMs || 0) / 1000)}], 2)
  }
  function sample() {
    return {playSessionId:session.playSessionId, positionMs:position, durationMs:duration,
            paused:!!state.pause, muted:!!state.mute || !state.volume, userMuted:!!state.mute,
            volume:Math.round(state.volume || 0), restoreVolume:Math.round(state.volume || 0),
            canSeek:!!state.seekable, subtitleIndex:subtitle, audioIndex:audio}
  }
  function report(action) {
    if (ready && !stopping && session.reportProgress) service.reportPlayback(action, sample())
  }
  function finish(failed, ended) {
    if (stopping || service.playing !== session) return
    if (failed) service.lastError = qsTr("Advanced playback stopped unexpectedly. Check mpv and Python 3, or use Play.")
    service.stop(failed ? {failed:true} : ended ? {ended:true} : {})
  }
  function receive(msg) {
    if (stopping) return
    if (msg.error && msg.error !== "success") {
      if (msg.request_id === 2) finish(true, false)
      else if (msg.request_id === generation + 10) {
        subtitle = -1
        warning = qsTr("Subtitle unavailable.")
      } else if (msg.request_id === 1) warning = qsTr("mpv could not apply a player setting.")
      return
    }
    if (msg.event === "property-change" && msg.data !== undefined && msg.data !== null) {
      state = Object.assign({}, state, {[msg.name]:msg.data})
      if (msg.name === "sid" && typeof msg.data === "number" && externalPending) {
        addedTrack = msg.data
        externalPending = false
      }
      if (["pause","aid","sid","volume","mute"].includes(msg.name) && ready) changed.restart()
    }
    if (msg.event === "playback-restart") {
      // Fetch an actual post-seek timestamp before starting Jellyfin reporting.
      send(["get_property","time-pos"], 3)
    } else if (msg.request_id === 3 && typeof msg.data === "number") {
      state = Object.assign({}, state, {"time-pos":msg.data})
      if (!ready) {
        if (position + 1000 < (session.positionMs || 0)) { finish(true,false); return }
        ready = true
        selectSubtitle(session.selectedSubtitle ?? -1)
        report("start")
      } else report("progress")
    } else if (msg.event === "end-file") {
      var eof = msg.reason === "eof"
      var early = eof && duration > 0 && position < duration - 2000
      if (eof && !early && duration > 0) state = Object.assign({}, state, {"time-pos":duration/1000})
      finish(early || msg.reason === "error" || !ready, eof && !early)
    } else if (msg.event === "shutdown") finish(!ready, false)
  }
  function timestamp(ms) {
    function pad(n, width) { return String(Math.floor(n)).padStart(width,"0") }
    return pad(ms/3600000,2)+":"+pad(ms/60000%60,2)+":"+pad(ms/1000%60,2)+","+pad(ms%1000,3)
  }
  property int addedTrack: -1
  property bool externalPending: false
  function selectSubtitle(index) {
    var token = ++generation
    externalPending = false
    subtitle = -1
    set("sid", "no")
    if (addedTrack > 0) send(["sub-remove", addedTrack])
    addedTrack = -1
    var track = (session.subtitles || []).find(t => t.index === index)
    if (!track) return
    if (!track.external && track.nativeIndex >= 0) {
      subtitle = index
      send(["set_property","sid",track.nativeIndex + 1], token + 10)
      return
    }
    if (!track.text) { warning = qsTr("External image subtitles are unavailable."); return }
    service.loadSubtitle(index, function(result, error) {
      if (!root || root.stopping || token !== root.generation) return
      if (error || !result || !result.cues || !result.cues.length) { root.warning = qsTr("Subtitle unavailable."); return }
      var srt = result.cues.map((cue,i) => (i+1)+"\n"+root.timestamp(cue.start)+" --> "
        +root.timestamp(cue.end)+"\n"+cue.text+"\n").join("\n")
      root.subtitle = index
      root.externalPending = true
      root.send(["sub-add","memory://"+srt,"select","Finarchy"],token+10)
    })
  }
  Component.onCompleted: {
    session = service.playing
    bridge.running = true
  }
  Process {
    id: bridge
    command: ["/usr/bin/python3","-I", root.service.pluginDir + "/scripts/mpv-bridge.py"].concat(root.headless ? ["--headless"] : [])
    stdinEnabled: true
    onStarted: root.launch()
    stdout: SplitParser { onRead: line => root.receive(JSON.parse(line)) }
    onExited: (code,status) => root.finish(code !== 0 || !root.ready, false)
  }
  Connections {
    target: root.service
    function onPlaybackStopping() {
      if (root.ready && root.session.reportProgress) root.service.updatePlayback(root.sample())
      root.send(["quit"])
      root.stopping = true
    }
  }
  Timer { interval: 20000; running: !root.ready && !root.stopping; onTriggered: root.finish(true,false) }
  Timer { id: changed; interval: 200; onTriggered: root.report("progress") }
  Timer { interval: 1000; repeat: true; running: root.ready && !root.state.pause; onTriggered: root.report("checkpoint") }

  component Adjustment: Row {
    required property string label
    property alias value: slider.value
    property alias from: slider.from
    property alias to: slider.to
    property alias step: slider.stepSize
    signal adjusted(real amount)
    width: parent.width
    DetailText { width: Style.space(148); anchors.verticalCenter: parent.verticalCenter; text: parent.label }
    Controls.Slider {
      id: slider
      width: parent.width - Style.space(148)
      onMoved: parent.adjusted(value)
    }
  }
  function updateEq(gains = [bass.value, mid.value, treble.value]) {
    var filters = gains.map((gain,i) => "lavfi=[equalizer=f="+[100,1000,8000][i]+":t=o:w=2:g="+gain+"]")
    set("af", gains.some(g => g !== 0) ? filters.join(",") : "")
  }
  Flickable {
    anchors.fill: parent
    clip: true
    contentHeight: panel.height
    boundsBehavior: Flickable.StopAtBounds
    Column {
      id: panel
      anchors.horizontalCenter: parent.horizontalCenter
      width: Math.min(root.width,Style.space(700))
      spacing: Style.space(12)
      DetailText { width: parent.width; text: (root.session || {}).title || "Finarchy"; font.pixelSize: Style.space(24); font.bold: true }
      DetailText {
        width: parent.width
        color: Commons.Color.accent
        text: !root.ready ? qsTr("Opening mpv…") : qsTr("Direct Play  ·  %1  ·  %2 fps  ·  %3 Hz  ·  %4")
          .arg(root.state["hwdec-current"] || "CPU").arg(Number(root.state["container-fps"] || 0).toFixed(2))
          .arg(Number(root.state["display-fps"] || 0).toFixed(2))
          .arg(root.state["display-sync-active"] ? qsTr("Display sync") : qsTr("Audio sync"))
      }
      DetailText {
        width: parent.width
        text: qsTr("Source transfer: %1  ·  Render target: %2")
          .arg(root.state["video-params/gamma"] || "—").arg(root.state["video-target-params/gamma"] || "—")
      }
      DetailText { width: parent.width; visible: !!text; text: root.warning; color: Commons.Color.urgent }
      Adjustment {
        label: root.timestamp(root.position).slice(0,8)
        enabled: root.ready && !!root.state.seekable
        to: Math.max(1,root.duration)
        value: root.position
        onAdjusted: amount => root.send(["seek", amount / 1000, "absolute"])
      }
      Flow {
        width: parent.width
        spacing: Style.space(8)
        Button { bordered:true; text:root.state.pause ? qsTr("Play") : qsTr("Pause"); enabled:root.ready; onClicked:root.send(["cycle","pause"]) }
        Button { bordered:true; text:qsTr("Fullscreen ↗"); enabled:root.ready; onClicked:root.send(["cycle","fullscreen"]) }
        Button { bordered:true; text:root.state.mute ? qsTr("Unmute") : qsTr("Mute"); onClicked:root.send(["cycle","mute"]) }
        Button { bordered:true; text:qsTr("Stop"); onClicked:root.service.stop() }
      }
      Column {
        width: parent.width
        enabled: root.ready
        spacing: Style.space(8)
        Adjustment { label:qsTr("Volume %1%").arg(Math.round(value)); to:100; value:root.state.volume || 0; onAdjusted: amount => root.set("volume",amount) }
        Flow {
          width: parent.width
          spacing: Style.space(8)
          Button {
            bordered: true
            text: root.cpuOnly ? qsTr("Decode: CPU") : qsTr("Decode: Auto")
            onClicked: root.set("hwdec",root.cpuOnly ? "auto-safe" : "no")
          }
          Button {
            bordered: true
            text: root.hdrHint ? qsTr("HDR hint: On") : qsTr("HDR hint: Off")
            onClicked: root.set("target-colorspace-hint",!root.hdrHint)
          }
          Button {
            bordered: true
            text: root.state["video-sync-max-video-change"] > 1 ? qsTr("Cadence: ±5%") : qsTr("Cadence: ±1%")
            onClicked: root.set("video-sync-max-video-change",root.state["video-sync-max-video-change"] > 1 ? 1 : 5)
          }
          Button {
            bordered: true
            text: root.state.interpolation ? qsTr("Interpolation: On") : qsTr("Interpolation: Off")
            onClicked: root.set("interpolation",!root.state.interpolation)
          }
        }
        AudioSelector {
          width: parent.width
          tracks: (root.session || {}).audioTracks || []
          selectedTrack: root.audio
          onChosen: index => root.set("aid",tracks.find(t => t.index === index).nativeIndex + 1)
        }
        DetailText { text: qsTr("Equalizer"); font.bold:true }
        Adjustment { id:bass; label:qsTr("Bass %1 dB").arg(value); from:-12; to:12; step:1; onAdjusted:root.updateEq() }
        Adjustment { id:mid; label:qsTr("Mid %1 dB").arg(value); from:-12; to:12; step:1; onAdjusted:root.updateEq() }
        Adjustment { id:treble; label:qsTr("Treble %1 dB").arg(value); from:-12; to:12; step:1; onAdjusted:root.updateEq() }
        Button { bordered:true; text:qsTr("Reset EQ"); onClicked:{ bass.value=mid.value=treble.value=0; root.updateEq() } }
        SubtitleSelector {
          width: parent.width
          tracks: (root.session || {}).subtitles || []
          selectedTrack: root.subtitle
          onChosen: index => root.selectSubtitle(index)
        }
        Adjustment { id:size; label:qsTr("Scale %1×").arg(value.toFixed(2)); from:0.5; to:2; step:0.05; value:Math.max(0.5,Math.min(2,(root.prefs.subtitleSize || 24)/24)); onAdjusted: amount => root.set("sub-scale",amount) }
        Adjustment { label:qsTr("Delay %1 s").arg(value.toFixed(1)); from:-5; to:5; step:0.1; onAdjusted: amount => root.set("sub-delay",amount) }
      }
    }
  }
}
