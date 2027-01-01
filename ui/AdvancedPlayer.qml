import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

Item {
  id: root
  objectName: "finarchyAdvancedPlayer"
  required property var service
  property bool fullscreen: false
  property bool compact: false
  property bool canPin: false
  signal pipRequested()
  readonly property bool paused: !!state.pause
  readonly property bool muted: !!state.mute
  readonly property bool chaptersOpen:timeline.browsing
  function togglePause() { if (ready) { send(["cycle","pause"]); reveal() } }
  function toggleMute() { if (ready) { send(["cycle","mute"]); reveal() } }
  onCompactChanged: reveal()
  readonly property alias settingsPopup: settings
  readonly property alias sessionControls: timing
  function updateDisplay() {
    if (!launched || !surface.item) return
    var rate = surface.item.refreshRate()
    if (rate > 0) set("display-fps-override",rate)
  }
  Connections {
    target:root.Window.window
    function onScreenChanged() { root.updateDisplay() }
  }
  function positionCaptions() {
    if (launched && prefs.subtitlePosition !== "Top" && height > 0)
      set("sub-pos", controlsShown ? Math.max(50, 100 - Math.ceil(transportHeight*100/height)) : 100)
  }
  onControlsShownChanged:positionCaptions()
  onTransportHeightChanged:positionCaptions()
  onHeightChanged:positionCaptions()
  signal fullscreenRequested()
  property bool awake: true
  readonly property bool controlsShown: awake || !ready || !!state.pause || settings.opened || hudHover.hovered || timeline.browsing
  readonly property real transportHeight: compact ? Style.space(48) : transport.height
  property bool initialized: false
  property bool launched: false
  property bool unavailable: false
  readonly property var prefs: service.clientSettings || ({})
  property var session: null
  property var state: ({})
  readonly property bool cpuOnly: String(state.hwdec) === "no"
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
    if (surface.item && !stopping)
      surface.item.write(JSON.stringify({command:command, request_id:id || 0}) + "\n")
  }
  function set(name, value) { send(["set_property", name, value], 1) }
  property real chosenVolume: 80
  function changeVolume(value) {
    if (!session || stopping) return
    chosenVolume = Math.max(0, Math.min(100, value))
    set("volume", chosenVolume)
    service.chooseVolume(session.playSessionId, chosenVolume)
  }
  function launch() {
    if (!service.playing?.advanced || stopping || launched) return
    session = service.playing
    if (unavailable) { finish(true,false); return }
    if (!initialized) return
    launched = true
    updateDisplay()
    positionCaptions()
    chosenVolume = session.startVolume ?? prefs.defaultVolume ?? 80
    set("volume", chosenVolume)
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
    set("sub-scale", tools.captionSize / 24)
    set("sub-delay", tools.delayMs / 1000)
    var properties = ["pause","volume","mute","aid","sid","seekable","duration","time-pos","speed",
                      "hwdec-current","container-fps","display-fps","display-sync-active",
                      "video-params/gamma","video-target-params/gamma","sub-delay","af",
                      "interpolation","hwdec","tone-mapping","video-sync-max-video-change",
                      "demuxer-cache-duration","paused-for-cache","width","height","seeking"]
    properties.forEach((key,i) => send(["observe_property", i + 1, key]))
    send(["loadfile", session.url, "replace", -1, {start:String((session.positionMs || 0) / 1000)}], 2)
  }
  function sample() {
    return {playSessionId:session.playSessionId, positionMs:position, durationMs:duration,
            paused:!!state.pause, muted:!!state.mute || !state.volume, userMuted:!!state.mute,
            volume:Math.round(state.volume || 0), restoreVolume:Math.round(state.volume || 0),
            playbackRate:state.speed || 1, canSeek:!!state.seekable, subtitleIndex:subtitle, audioIndex:audio}
  }
  function report(action) {
    if (ready && !stopping && session.reportProgress) service.reportPlayback(action, sample())
  }
  function finish(failed, ended) {
    if (stopping || !session || service.playing !== session) return
    if (failed) service.lastError = unavailable ? qsTr("Embedded mpv is unavailable. Build the video module with make advanced, or choose Play.") : qsTr("Advanced playback stopped unexpectedly. Try Play.")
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
      if (msg.name === "time-pos" && ready && state.seekable && !state.pause && !state.seeking && !state["paused-for-cache"]) {
        if (timing.observe(position)) return
        var target = tools.skipTarget(position, duration, true)
        if (target >= 0) send(["seek",target/1000,"absolute+exact"])
      }
      if (msg.name === "sid" && typeof msg.data === "number" && externalPending) {
        addedTrack = msg.data
        externalPending = false
      }
      if (["pause","aid","sid","volume","mute","speed"].includes(msg.name) && ready) changed.restart()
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
  Component.onCompleted: { forceActiveFocus(); Qt.callLater(launch) }
  Rectangle { anchors.fill: parent; color:"black" }
  AmbientFrame {
    id:ambient
    anchors.fill:parent
    video:surface
    requested:root.prefs.ambientLight===true && !root.compact
  }
  Loader {
    id: surface
    anchors.fill: parent
    anchors.margins:ambient.inset
    // Load through the real file URL: Quickshell's virtual qs: imports
    // cannot resolve a local native Qt plugin.
    source: "file://" + root.service.pluginDir + "/ui/MpvSurface.qml"
    onStatusChanged: if (status===Loader.Error) {root.unavailable=true; Qt.callLater(root.launch)}
  }
  Connections {
    target: surface.item
    function onInitialized() { root.initialized=true; root.launch() }
    function onLine(text) { root.receive(JSON.parse(text)) }
    function onFailed() {
      if (root.launched) root.finish(!root.ready,false)
      else { root.unavailable=true; root.launch() }
    }
  }
  Connections {
    target: root.service
    function onPlayingChanged() { root.launch() }
    function onPlaybackStopping() {
      if (root.ready && root.session.reportProgress) root.service.updatePlayback(root.sample())
      root.send(["quit"])
      root.stopping = true
    }
  }
  Timer { interval: 20000; running: !!root.session && !root.ready && !root.stopping; onTriggered: root.finish(true,false) }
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
  function reveal() { awake=true; hide.restart() }
  function seek(seconds,mode) {
    if (!state.seekable) return
    timing.manualSeek()
    send(["seek",seconds,mode || "relative"])
  }
  Timer { id:hide; interval:2600; running:true; onTriggered:root.awake=false }
  Keys.onPressed: event => {
    if (settings.visible) return
    if (!timeline.browsing && timing.shortcut(event)) { event.accepted=true; root.reveal(); return }
    switch(event.key) {
    case Qt.Key_Space: root.send(["cycle","pause"]); break
    case Qt.Key_Left: root.seek(-(prefs.seekBack || 15)); break
    case Qt.Key_Right: root.seek(prefs.seekForward || 15); break
    case Qt.Key_Up: case Qt.Key_Down: root.changeVolume(root.chosenVolume + (event.key===Qt.Key_Up ? 5 : -5)); break
    case Qt.Key_F: root.fullscreenRequested(); break
    case Qt.Key_M: root.send(["cycle","mute"]); break
    case Qt.Key_Q: root.service.stop(); break
    default:return
    }
    event.accepted=true
    root.reveal()
  }
  MouseArea {
    anchors.fill:parent
    hoverEnabled:true
    cursorShape:root.controlsShown ? Qt.ArrowCursor : Qt.BlankCursor
    onPositionChanged:root.reveal()
    onClicked:{root.forceActiveFocus();root.reveal();if(root.ready && root.prefs.clickPause!==false) singleClick.restart()}
    onDoubleClicked:{singleClick.stop();root.fullscreenRequested()}
    onWheel:event=>{if(root.prefs.wheelVolume!==false) root.changeVolume(root.chosenVolume + (event.angleDelta.y>0 ? 5 : -5));root.reveal()}
  }
  Timer { id:singleClick; interval:Qt.styleHints.mouseDoubleClickInterval; onTriggered:root.send(["cycle","pause"]) }
  DetailText {
    anchors.centerIn:parent; visible:!root.ready
    text:qsTr("Opening video…"); color:"white"
  }
  SecondCaption {
    tools: captionTools
    positionMs: root.position
    primaryAtTop: root.prefs.subtitlePosition === "Top"
    bottomInset: root.controlsShown ? root.transportHeight : 0
  }
  readonly property alias captionTools: tools
  Rectangle {
    id:transport
    anchors { left:parent.left; right:parent.right; bottom:parent.bottom }
    height:bar.height+Style.space(24)
    color:Qt.alpha(Commons.Color.background,0.93)
    opacity:root.controlsShown ? 1 : 0
    visible:!root.compact && opacity>0
    Behavior on opacity { NumberAnimation { duration:Style.duration(140) } }
    HoverHandler {id:hudHover}
    Column {
      id:bar
      anchors.centerIn:parent
      width:parent.width-Style.space(24)
      spacing:Style.space(4)
      DetailText {width:parent.width; maximumLineCount:1; elide:Text.ElideRight; text:root.warning || timing.status+(root.session?.title || "")}
      Row {
        width:parent.width; spacing:Style.space(8)
        DetailText {id:elapsed; anchors.verticalCenter:parent.verticalCenter; text:root.timestamp(root.position).slice(0,8)}
        Controls.Slider {
          id:seekSlider
          width:Math.max(1,parent.width-elapsed.width-total.width-parent.spacing*2)
          enabled:root.ready && !!root.state.seekable
          to:Math.max(1,root.duration)
          value:root.position
          live:false
          onMoved:if(!pressed)root.seek(value/1000,"absolute")
          onPressedChanged:if(!pressed)root.seek(valueAt(position)/1000,"absolute")
          SeekTimeline {
            id:timeline
            slider:seekSlider; session:root.session
            showing:root.controlsShown && !root.compact
            thumbnails:root.prefs.seekPreviews!==false
            onJump:ms=>root.seek(ms/1000,"absolute+exact")
            onDismissed:{root.forceActiveFocus();root.reveal()}
          }
        }
        DetailText {id:total; anchors.verticalCenter:parent.verticalCenter; text:root.timestamp(root.duration).slice(0,8)}
      }
      Flow {
        width:parent.width
        spacing:Style.space(6)
        Button { bordered:true; text:root.state.pause ? qsTr("Play") : qsTr("Pause"); enabled:root.ready; onClicked:root.send(["cycle","pause"]) }
        Button { objectName:"advancedStop"; bordered:true; text:qsTr("Stop"); onClicked:root.service.stop() }
        Button { bordered:true; text:root.state.mute ? qsTr("Unmute") : qsTr("Mute"); onClicked:root.send(["cycle","mute"]) }
        Controls.Slider { visible:bar.width>Style.space(620); width:Style.space(126); to:100; value:root.state.volume || 0; onMoved:root.changeVolume(value) }
        Button { objectName:"advancedSettings"; bordered:true; text:qsTr("Settings"); enabled:root.ready; onClicked:settings.open() }
        Button { objectName:"finarchyChapters"; visible:timeline.chapters.length>0; enabled:seekSlider.enabled; text:qsTr("Chapters"); bordered:true; onClicked:timeline.browse() }
        Button { objectName:"advancedPip"; visible:root.canPin; bordered:true; text:qsTr("PiP"); tooltipText:qsTr("Picture-in-picture (Ctrl+P)"); enabled:root.ready; onClicked:root.pipRequested() }
        Button { objectName:"advancedFullscreen"; bordered:true; text:root.fullscreen ? qsTr("Exit fullscreen") : qsTr("Fullscreen"); enabled:root.ready; onClicked:root.fullscreenRequested() }
      }
    }
  }
  Controls.Popup {
    id:settings
    objectName:"advancedSettingsPopup"
    anchors.centerIn:parent
    width:Math.min(root.width-Style.space(20),Style.space(620))
    height:Math.min(root.height-Style.space(20),Style.space(660))
    padding:Style.space(16)
    modal:true; focus:true
    background:Rectangle {color:Commons.Color.background; radius:Style.space(12); border.color:Commons.Color.popups.border}
    onClosed:{root.forceActiveFocus();root.reveal()}
    contentItem:Flickable {
    clip: true
    contentHeight: panel.height
    boundsBehavior: Flickable.StopAtBounds
    Column {
      id: panel
      anchors.horizontalCenter: parent.horizontalCenter
      width: settings.availableWidth
      spacing: Style.space(12)
      Button {text:qsTr("Done");bordered:true;onClicked:settings.close()}
      SessionControls {
        id:timing
        width:parent.width
        session:root.session
        ready:root.ready && !root.stopping
        seekable:!!root.state.seekable
        positionMs:root.position
        durationMs:root.duration
        speed:root.state.speed || 1
        onChangeSpeed:value=>root.set("speed",value)
        onJump:ms=>root.send(["seek",ms/1000,"absolute+exact"])
        onPauseDue:if(!root.paused)root.set("pause",true)
      }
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
      Column {
        width: parent.width
        enabled: root.ready
        spacing: Style.space(8)
        Adjustment { label:qsTr("Volume %1%").arg(Math.round(value)); to:100; value:root.state.volume || 0; onAdjusted: amount => root.changeVolume(amount) }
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
            text: root.state["tone-mapping"]==="hable" ? qsTr("HDR mapping: Hable") : qsTr("HDR mapping: Auto")
            onClicked: root.set("tone-mapping",root.state["tone-mapping"]==="hable" ? "auto" : "hable")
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
          onChosen: index => {
            root.set("aid",tracks.find(t => t.index === index).nativeIndex + 1)
            root.service.choosePlayerSetting(root.session.playSessionId,"audio",index)
          }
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
          onChosen: index => {
            root.service.chooseSubtitle(index)
            root.selectSubtitle(index)
          }
        }
        PlaybackTools {
          id: tools
          width: parent.width
          service: root.service
          session: root.session
          audioIndex: root.audio
          primaryIndex: root.subtitle
          resolution: root.state.width && root.state.height ? root.state.width+"×"+root.state.height : ""
          bufferStatus: root.state["paused-for-cache"] ? qsTr("Buffering…")
            : qsTr("Buffered: %1 s").arg(Number(root.state["demuxer-cache-duration"] || 0).toFixed(1))
          onCaptionSizeChanged: if (root.ready) root.set("sub-scale",captionSize/24)
          onDelayMsChanged: if (root.ready) root.set("sub-delay",delayMs/1000)
        }
      }
    }
    }
  }
}
