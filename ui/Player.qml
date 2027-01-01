import QtQuick
import QtMultimedia
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Rectangle {
  id: root
  objectName: "finarchyPlayer"
  required property var service
  property bool fullscreen: false
  property bool compact: false
  property bool canPin: false
  signal pipRequested()
  readonly property bool paused: pausePriming || media.playbackState !== MediaPlayer.PlayingState
  readonly property bool muted: userMuted
  readonly property bool chaptersOpen:timeline.browsing
  readonly property bool immersive: fullscreen || compact
  readonly property real captionInset: immersive && controlsShown ? (compact ? Style.space(48) : controls.height) : 0
  signal fullscreenRequested()
  property bool controlsAwake: true
  property point lastPointerPosition: Qt.point(-1, -1)
  readonly property bool controlsShown: !immersive || controlsAwake || (compact && paused)
  readonly property real hudOpacity: controlsShown ? 1 : 0
  function revealControls() {
    controlsAwake = true
    if (immersive) controlsIdle.restart()
    else controlsIdle.stop()
  }
  function hideControls() {
    if (!immersive || toolsPopup.visible || timeline.browsing) return
    controlsAwake = false
    subtitleSelector.popup.close()
    audioSelector.popup.close()
    qualitySelector.popup.close()
    // Hidden controls must not retain a keyboard grab: any next key can wake us.
    root.forceActiveFocus()
  }
  function pointerActivity(position) {
    // Hover/focus/cursor changes can update HandlerPoint without actual motion.
    // In particular disabling a hovered button must not wake the HUD again.
    if (position.x === lastPointerPosition.x && position.y === lastPointerPosition.y) return
    lastPointerPosition = Qt.point(position.x, position.y)
    revealControls()
  }
  onFullscreenChanged: revealControls()
  onCompactChanged: revealControls()
  Timer { id: controlsIdle; objectName: "finarchyControlsIdle"; interval: 3000; onTriggered: root.hideControls() }
  HoverHandler {
    id: activityHover
    objectName: "finarchyPlayerActivity"
    enabled: root.immersive
    cursorShape: root.controlsShown ? Qt.ArrowCursor : Qt.BlankCursor
    onPointChanged: root.pointerActivity(point.scenePosition)
  }
  Keys.onPressed: event => {
    root.revealControls()
    if (!toolsPopup.visible && !timeline.browsing && transport.shortcut(event)) { event.accepted=true; return }
    event.accepted = event.key === Qt.Key_S && event.modifiers === Qt.NoModifier && !!root.skippableMarker
    if (event.accepted && !event.isAutoRepeat) root.skipSegment()
  }

  function escapePlayback() {
    if (compact) pipRequested()
    else if (fullscreen) fullscreenRequested()
    else service.stop()
  }

  readonly property var session: service.playing
  readonly property var room: session && session.together ? service.together : null
  readonly property bool episodicPlayback: !room && !!session && session.type === "Episode" && !!session.seriesId
  readonly property var preferences: service.clientSettings || ({})
  property bool userMuted: !!session && session.startMuted === true
  function configuredVolume() {
    if(session && typeof session.startVolume === "number")
      return Math.max(0, Math.min(1, session.startVolume / 100))
    return preferences.defaultVolume === undefined
      ? 0.8
      : Math.max(0, Math.min(100, Number(preferences.defaultVolume) || 0)) / 100
  }
  property real rememberedVolume: configuredVolume()
  onSessionChanged: {
    if(!session)return
    rememberedVolume=configuredVolume()
    userMuted=session.startMuted===true
    volumeSlider.value=userMuted?0:rememberedVolume
  }
  readonly property int seekBackMs: (preferences.seekBack || 15) * 1000
  readonly property int seekForwardMs: (preferences.seekForward || 15) * 1000
  readonly property real transportHeight: controls.height
  property real nextUpInset: 0
  readonly property var markers: service.playbackMarkers || []
  readonly property var skippableMarker: {
    if (!media.seekable || !hasPlayed || !resumeApplied || pausePriming || ending || reconnecting) return null
    return markers.find(marker => (marker.type === "Intro" || marker.type === "Recap")
      && marker.startMs <= media.position && media.position < marker.endMs && marker.endMs < durationMs) || null
  }
  readonly property double nextUpStartMs: {
    var credits = markers.reduce((earliest, marker) =>
      marker.type === "Outro" ? Math.min(earliest, marker.startMs) : earliest, durationMs)
    return credits < durationMs ? credits : Math.max(0, durationMs - 5000)
  }
  onNextUpStartMsChanged: updateNextUpPreview()
  function skipSegment() {
    if (!skippableMarker) return
    seek(skippableMarker.endMs)
    forceActiveFocus()
  }
  function updateNextUpPreview() {
    if (room) return
    if(!session || session.type!=="Episode" || !session.seriesId || !resumeApplied || !hasPlayed || ending || reconnecting || durationMs<=0 || (session.startPaused===true && !restorePauseSettled))return
    if (media.position >= nextUpStartMs && media.position < durationMs && media.playbackState === MediaPlayer.PlayingState)
      service.prepareNextUp(session, root.sample())
    else if (media.position < nextUpStartMs && service.nextUpOpen && service._nextUpContext
             && service._nextUpContext.playSessionId === session.playSessionId)
      service.cancelNextUp(false, false)
  }
  readonly property bool progressEnabled: !!session && session.reportProgress === true
  property bool resumeApplied: false
  property double resumeTarget: 0
  property double lastPosition: 0
  property bool hasPlayed: false
  property bool reported: false
  property bool ending: false
  property int selectedSubtitle: -1
  property string audioError: ""
  property bool audioInitialized: false
  property int selectedAudio: -1
  property int requestedAudio: -1
  readonly property double durationMs:media.duration>0?media.duration:((session || {}).durationMs || 0)
  function syncAudio() {
    if(session&&session.playMethod==="Transcode"){selectedAudio=session.selectedAudioIndex===undefined?-1:session.selectedAudioIndex;return}
    var nativeIndex=media.activeAudioTrack
    var track=((session || {}).audioTracks || []).find(t=>t.nativeIndex>=0 && t.nativeIndex===nativeIndex)
    selectedAudio=track?track.index:-1
  }
  function selectAudio(index) {
    if (reconnecting) return
    revealControls()
    var track=((session || {}).audioTracks || []).find(t=>t.index===index)
    if(track && track.available!==false && session && session.playMethod==="Transcode"){
      audioError=""
      service.choosePlayerSetting(session.playSessionId,"audio",index)
      service.changePlaybackOptions(session.autoQuality ? "auto" : session.quality || "direct",index,sample())
      return
    }
    if(!track || track.available===false || track.nativeIndex<0 || track.nativeIndex>=media.audioTracks.length){audioError=qsTr("This audio track is not available in the current stream.");return}
    audioError="";requestedAudio=index;media.activeAudioTrack=track.nativeIndex;root.syncAudio();audioReport.restart()
    if (session) service.choosePlayerSetting(session.playSessionId,"audio",index)
    root.forceActiveFocus()
  }
  function initializeAudio(reapply) {
    if((audioInitialized && reapply !== true) || !media.audioTracks.length)return
    audioInitialized=true
    if(session && session.playMethod !== "Transcode"){
      var index = reconnecting ? reconnectSample.audioIndex : session.defaultAudioIndex
      var track=(session.audioTracks || []).find(t=>t.index===index && t.available!==false && t.nativeIndex>=0 && t.nativeIndex<media.audioTracks.length)
      if(track && media.activeAudioTrack !== track.nativeIndex)media.activeAudioTrack=track.nativeIndex
    }
    root.syncAudio()
  }
  Timer{id:audioReport;interval:200;onTriggered:root.report("progress")}
  property int subtitleGeneration: 0
  property bool subtitleLoading: false
  property string subtitleError: ""
  property var cues: []
  property var cueMaxEnd: []
  readonly property string captionText: captionAt(media.position - tools.delayMs)
  readonly property alias playbackTools: tools
  readonly property alias playbackPopup: toolsPopup
  readonly property alias sessionControls: transport
  Controls.Popup {
    id: toolsPopup
    anchors.centerIn: parent
    width: Math.min(root.width - Style.space(20),Style.space(540))
    height: Math.min(root.height - Style.space(20),toolColumn.height + 2*padding)
    padding:Style.space(16)
    modal:true; focus:true
    background:Rectangle {color:Commons.Color.background; radius:Style.space(12); border.color:Commons.Color.popups.border}
    onOpened:{root.revealControls(); primaryTrack.forceActiveFocus(Qt.TabFocusReason)}
    onClosed:{root.revealControls();optionsButton.forceActiveFocus(Qt.PopupFocusReason)}
    contentItem:Flickable {
      clip:true; contentHeight:toolColumn.height
      boundsBehavior:Flickable.StopAtBounds
      Column {
        id:toolColumn
        width:toolsPopup.availableWidth
        spacing:Style.space(12)
        Button {text:qsTr("Done");bordered:true;onClicked:toolsPopup.close()}
        SessionControls {
          id:transport
          width:parent.width
          session:root.session
          ready:root.hasPlayed && root.resumeApplied && !root.pausePriming && !root.ending && !root.reconnecting && !root.stopping
          seekable:media.seekable
          positionMs:media.position
          durationMs:root.durationMs
          speed:media.playbackRate
          onChangeSpeed:value=>{media.playbackRate=value; root.report("progress")}
          onJump:ms=>root.applySeek(ms)
          onPauseDue:if(!root.paused)root.togglePause()
        }
        SubtitleSelector {
          id: primaryTrack
          objectName: "playbackPrimaryTrack"
          width: parent.width
          tracks: root.session?.subtitles || []
          selectedTrack: root.selectedSubtitle
          enabled: !root.reconnecting && tracks.length > 0
          onChosen: index => { root.service.chooseSubtitle(index); root.selectSubtitle(index) }
        }
        PlaybackTools {
          id:tools
          width:parent.width
          service:root.service
          session:root.session
          audioIndex:root.selectedAudio
          primaryIndex:root.selectedSubtitle
          nativeCaptions:media.activeSubtitleTrack>=0
          resolution:video.videoSink.videoSize.width>0 ? video.videoSink.videoSize.width+"×"+video.videoSink.videoSize.height : ""
          bufferStatus:root.reconnecting ? qsTr("Reconnecting…") : root.streamStalled ? qsTr("Stalled")
            : qsTr("Buffer: %1%").arg(Math.round(media.bufferProgress*100))
        }
      }
    }
  }
  color: "black"
  focus: true

  function sample() {
    if (reconnecting) return reconnectSample
    return {playSessionId: root.session ? root.session.playSessionId : "",
      positionMs: Math.round(ending ? Math.max(lastPosition,durationMs) : media.playbackState === MediaPlayer.StoppedState ? lastPosition : media.position),
      durationMs: Math.round(durationMs), paused: media.playbackState !== MediaPlayer.PlayingState,
      muted: audio.muted || audio.volume === 0, userMuted: root.userMuted,
      volume: Math.round(audio.volume*100), restoreVolume: Math.round(root.rememberedVolume*100),
      playbackRate:media.playbackRate, canSeek: media.seekable, subtitleIndex: selectedSubtitle, audioIndex: selectedAudio}
  }
  function volumeChangedByUser() {
    root.revealControls()
    if (root.session) root.service.chooseVolume(root.session.playSessionId, volumeSlider.value * 100)
    if(volumeSlider.value > 0) {
      root.rememberedVolume = volumeSlider.value
      root.userMuted = false
    } else {
      root.userMuted = true
    }
    if(root.session)root.service.updatePlayback(root.sample())
  }
  function toggleMute() {
    root.revealControls()
    if(!root.userMuted && volumeSlider.value > 0)
      root.rememberedVolume = volumeSlider.value
    root.userMuted = !root.userMuted
    volumeSlider.value = root.userMuted ? 0 : root.rememberedVolume
    if(root.session)root.service.updatePlayback(root.sample())
    root.forceActiveFocus()
  }
  function report(action) {
    if (reported && session && !reconnecting && !(action !== "start" && directSeekTarget >= 0 && wantsPlayback))
      service.reportPlayback(action, sample())
  }
  function beginPlayback() {
    if(!resumeApplied || hasPlayed) return
    if(resumeTarget > 0 && !media.seekable) return
    if(resumeTarget > 0) {
      if (recoverableHttp) directSeekTarget = resumeTarget
      media.setPosition(resumeTarget)
    }
    wantsPlayback = true
    media.play()
    if(root.pausePriming)pauseFrameDeadline.restart()
  }
  property bool restorePauseSettled:false
  readonly property bool pausePriming: !!session && session.startPaused===true && !restorePauseSettled
  // Pausing on the next event-loop turn can precede the decoder's first frame.
  // Prime silently until the sink receives a frame, then retain it while paused.
  Connections {
    target: video.videoSink
    function onVideoFrameChanged() {
      if(!root.pausePriming || media.playbackState!==MediaPlayer.PlayingState || video.videoSink.videoSize.width<=0)return
      if(media.position>=root.resumeTarget-250)restorePause.start()
    }
  }
  Timer{id:restorePause;interval:0;onTriggered:{
    if(!root.pausePriming)return
    root.wantsPlayback = false
    media.pause()
    // HLS may deliver its first frame at the next segment boundary. Restore the
    // requested timeline after priming, rather than saving that warm-up advance.
    if(Math.abs(media.position-root.resumeTarget)>250)media.setPosition(root.resumeTarget)
    root.restorePauseSettled=true;pauseFrameDeadline.stop();root.maybeStart()
    if (root.room) groupPlayback.prepared()
  }}
  Timer{id:pauseFrameDeadline;interval:20000;onTriggered:{
    if(!root.pausePriming)return
    root.service.lastError=qsTr("Could not prepare a paused video frame. Try playing this stream again.")
    root.service.stop({failed:true})
  }}
  function maybeStart() {
    if(progressEnabled && !reported && hasPlayed && resumeApplied && !pausePriming && !ending && !reconnecting && (resumeTarget === 0 || media.position >= resumeTarget-250)) {
      reported=true
      report("start")
    }
  }
  property double hlsObservedPosition: -1
  property int hlsNoProgressTicks: 0
  readonly property bool watchStreamProgress: !!session && session.playMethod === "Transcode" && reported && !pausePriming && !ending && !reconnecting && media.playbackState === MediaPlayer.PlayingState
  readonly property bool streamStalled: watchStreamProgress && hlsNoProgressTicks >= 10
  function resetStreamProgress() {hlsObservedPosition=-1;hlsNoProgressTicks=0}
  function observeStreamProgress(position) {
    if(position !== hlsObservedPosition) {hlsObservedPosition=position;hlsNoProgressTicks=0}
    else hlsNoProgressTicks=Math.min(10,hlsNoProgressTicks+1)
  }
  // Qt's HLS demuxer can skip failed segments yet remain Loaded/Playing with a
  // frozen clock. Do not rely solely on BufferingMedia or invent an end/stop.
  Timer {
    objectName: "finarchyStreamProgressWatch"
    interval: 1000; repeat: true; running: root.watchStreamProgress
    onRunningChanged: if(!running)root.resetStreamProgress()
    onTriggered: root.observeStreamProgress(media.position)
  }

  readonly property bool directHttp: !!session && session.playMethod === "DirectPlay"
    && /^https?:\/\//i.test(String(session.url))
  readonly property bool recoverableHttp: directHttp || (!!session && session.playMethod==="Transcode"
    && /^https?:\/\//i.test(String(session.url)) && !room)
  property bool wantsPlayback: false
  property bool stopping: false
  property double directPosition: -1
  property double directSeekTarget: -1
  property double directProgressAt: 0
  property var reconnectSample: null
  readonly property bool reconnecting: reconnectSample !== null
  property bool reopenAttempted: false
  property bool sourceCleared: false
  readonly property bool directPlaybackEstablished: recoverableHttp && directPosition > 0
  readonly property bool watchDirectProgress: directPlaybackEstablished
    && wantsPlayback && !pausePriming && !ending && !reconnecting && !stopping
    && media.playbackState === MediaPlayer.PlayingState

  function observeDirectPosition(position) {
    if (!recoverableHttp || !hasPlayed || !wantsPlayback || pausePriming || ending || stopping
        || reopenSource.running || sourceCleared
        || media.playbackState !== MediaPlayer.PlayingState || media.mediaStatus === MediaPlayer.EndOfMedia
        || position <= 0 || (durationMs > 0 && position >= durationMs)) return
    // Ignore both the optimistic seek notification and late ticks from the old
    // timeline. Recovery must start from a position the new clock reached.
    if (directSeekTarget >= 0) {
      if (position < directSeekTarget + 250 || position > directSeekTarget + 3000) return
      directSeekTarget = -1
    } else if (position <= directPosition) return
    directPosition = position
    directProgressAt = Date.now()
    if (reconnecting) {
      // Some Qt backends reset the active audio track when the seek starts.
      initializeAudio(true)
      reconnectDeadline.stop()
      reconnectSample = null
      retryCooldown.restart()
      report("progress")
    }
  }

  function interruptedDirectPlayback() {
    if (stopping || sourceCleared || ending || reopenSource.running) return
    if (room) { room.fail(qsTr("Watch Together was interrupted. Rejoin to resume.")); return }
    var checkpoint = reconnecting ? reconnectSample : Object.assign(sample(), {
      positionMs: directPosition,
      audioIndex: requestedAudio >= 0 ? requestedAudio : (selectedAudio >= 0 ? selectedAudio : session.defaultAudioIndex)
    })
    if (reopenAttempted || !wantsPlayback) {
      service.failDirectPlayback(checkpoint)
      return
    }
    // Keep the Jellyfin session and its journal open while replacing only the
    // media connection. Suppress clock samples until the resumed stream advances.
    reopenAttempted = true
    reconnectSample = checkpoint
    service.cancelNextUp(false, false)
    reopenSource.start()
    reconnectDeadline.start()
  }

  // Only re-arm after a minute of uninterrupted playback. Persistent failures
  // still hand control back to the user instead of looping on a dead source.
  Timer {
    id: retryCooldown
    interval: 60000
    onTriggered: if (root.watchDirectProgress && Date.now()-root.directProgressAt<2000) root.reopenAttempted=false
  }
  Timer {
    interval: 1000; repeat: true; running: root.watchDirectProgress
    onRunningChanged: if (running) root.directProgressAt = Date.now()
    onTriggered: if (Date.now() - root.directProgressAt >= 12000) root.interruptedDirectPlayback()
  }
  Timer {
    id: reopenSource
    interval: 100
    onTriggered: {
      if (root.stopping || !root.reconnecting) return
      if (!root.sourceCleared) {
        root.sourceCleared = true
        root.hasPlayed = false
        root.resumeApplied = false
        root.audioInitialized = false
        audioReport.stop()
        seekReport.stop()
        restart()
      } else {
        root.sourceCleared = false
      }
    }
  }
  Timer {
    id: reconnectDeadline
    interval: 20000
    onTriggered: root.service.failDirectPlayback(root.reconnectSample)
  }

  function seek(position) {
    root.revealControls()
    if(reconnecting || !media.seekable || durationMs<=0)return
    var target = Math.max(0,Math.min(durationMs,position))
    if (room) { groupPlayback.requestSeek(target); return }
    transport.manualSeek()
    applySeek(target)
  }
  function applySeek(target) {
    if (recoverableHttp) {
      directSeekTarget = target
      directProgressAt = Date.now()
    }
    media.setPosition(target)
    seekReport.restart()
  }
  Connections {
    target: root.service
    function onPlaybackStopping() {
      root.stopping = true
      reopenSource.stop()
      reconnectDeadline.stop()
      if(root.reported)root.service.updatePlayback(root.sample())
    }
  }
  Timer { interval: 250; repeat: true; running: root.progressEnabled && root.resumeApplied && !root.reported; onTriggered: root.maybeStart() }
  Timer { interval: 1000; repeat: true; running: root.reported && media.playbackState === MediaPlayer.PlayingState; onTriggered: root.report("checkpoint") }
  Timer { id: seekReport; interval: 200; onTriggered: root.report("progress") }
  Timer {
    interval: root.pausePriming ? 20000 : 10000; running: root.progressEnabled && root.resumeApplied && !root.reported
    onTriggered: {root.service.lastError=qsTr("Could not resume this stream safely. Try Play from beginning instead.");root.service.stop({failed:true})}
  }
  // Use physical finger direction even when natural scrolling is enabled.
  function handleVolumeWheel(wheel) {
    root.revealControls()
    if (preferences.wheelVolume === false) { wheel.accepted = false; return }
    var pixel = wheel.pixelDelta
    var delta = pixel && (pixel.x !== 0 || pixel.y !== 0) ? pixel : wheel.angleDelta
    if (!delta || !isFinite(delta.y) || delta.y === 0 || Math.abs(delta.x) > Math.abs(delta.y)) {
      wheel.accepted = false
      return
    }
    var amount = delta.y * (delta === pixel ? 0.002 : 0.05 / 120)
    if (wheel.inverted) amount = -amount
    volumeSlider.value = Math.max(0, Math.min(1, volumeSlider.value + amount))
    volumeFeedback.restart()
    root.volumeChangedByUser()
    wheel.accepted = true
  }
  Timer { id: volumeFeedback; interval: 1200 }
  function togglePause() {
    if (room) {
      if (!pausePriming) room.send(media.playbackState === MediaPlayer.PlayingState ? "pause" : "play")
      return
    }
    root.revealControls()
    if (reconnecting) return
    root.wantsPlayback = root.pausePriming || media.playbackState !== MediaPlayer.PlayingState
    if(root.pausePriming) {restorePause.stop();pauseFrameDeadline.stop();root.restorePauseSettled=true;media.play();root.maybeStart();return}
    if (!root.wantsPlayback) media.pause()
    else media.play()
  }
  Connections {
    target:audioSelector.popup
    function onOpened(){root.revealControls()}
    function onClosed(){if(root.controlsAwake)root.revealControls()}
  }
  Connections {
    target:qualitySelector.popup
    function onOpened(){root.revealControls()}
    function onClosed(){if(root.controlsAwake)root.revealControls()}
  }
  Connections {
    target:subtitleSelector.popup
    function onOpened(){root.revealControls()}
    function onClosed(){if(root.controlsAwake)root.revealControls()}
  }
  function clock(ms) {
    var seconds = Number.isFinite(ms) ? Math.max(0, Math.floor(ms / 1000)) : 0
    function pad(value) { return String(value).padStart(2,"0") }
    return pad(Math.floor(seconds/3600)) + ":" + pad(Math.floor(seconds/60)%60) + ":" + pad(seconds%60)
  }
  property double wallClock: Date.now()
  Timer {
    interval:1000;repeat:true;running:root.visible && !!root.session
    onTriggered:root.wallClock=Date.now()
  }
  function finishTime(now, position, duration, rate) {
    if (!Number.isFinite(duration) || duration<=0) return ""
    var speed=Number.isFinite(rate)&&rate>0?rate:1
    var finish=new Date(now+Math.max(0,duration-Math.max(0,position))/speed)
    return String(finish.getHours()).padStart(2,"0")+":"+String(finish.getMinutes()).padStart(2,"0")
  }
  function selectSubtitle(index) {
    root.revealControls()
    selectedSubtitle = index
    root.service.selectedSubtitle = index
    var generation = ++subtitleGeneration
    cues = []
    cueMaxEnd = []
    subtitleLoading = false
    subtitleError = ""
    media.activeSubtitleTrack = -1
    if (index < 0) return
    var track = (root.session.subtitles || []).find(t => t.index === index)
    if (!track) return
    if ((!track.text || root.session.offline) && !track.external && track.nativeIndex >= 0 && track.nativeIndex < media.subtitleTracks.length) {
      media.activeSubtitleTrack = track.nativeIndex
      return
    }
    if (!track.text) {
      subtitleError = qsTr("This image-based subtitle is not supported by the player.")
      return
    }
    subtitleLoading = true
    root.service.loadSubtitle(index, function(result, error) {
      if (!root || generation !== root.subtitleGeneration) return
      root.subtitleLoading = false
      if (error) { root.subtitleError = error; return }
      var maximum = 0, ends = []
      var loaded = result.cues || []
      for (var i = 0; i < loaded.length; i++) {
        maximum = Math.max(maximum, loaded[i].end)
        ends.push(maximum)
      }
      root.cueMaxEnd = ends
      root.cues = loaded
    })
  }
  function captionAt(position) {
    var low = 0, high = cues.length
    while (low < high) {
      var middle = Math.floor((low + high) / 2)
      if (cues[middle].start <= position) low = middle + 1
      else high = middle
    }
    var lines = []
    for (var i = low - 1; i >= 0 && cueMaxEnd[i] > position; i--) {
      if (cues[i].end > position) lines.unshift(cues[i].text)
    }
    return lines.join("\n")
  }
  Component.onDestruction: subtitleGeneration += 1
  Keys.onSpacePressed: togglePause()
  Keys.onEscapePressed: escapePlayback()
  Keys.onLeftPressed: seek(media.position - seekBackMs)
  Keys.onRightPressed: seek(media.position + seekForwardMs)
  Component.onCompleted: { forceActiveFocus(); revealControls() }

  readonly property var playbackMedia: media
  GroupPlayback {
    id: groupPlayback
    player: root
    media: root.playbackMedia
    room: root.room
  }

  MediaPlayer {
    id: media
    objectName: "finarchyMediaPlayer"
    source: root.session && !root.sourceCleared ? root.session.url : ""
    audioOutput: AudioOutput { id: audio; volume: volumeSlider.value; muted: root.pausePriming || root.reconnecting || root.userMuted }
    videoOutput: video
    autoPlay: false
    activeSubtitleTrack: -1
    onMediaStatusChanged: {
      if (root.stopping || root.sourceCleared) return
      if (mediaStatus === MediaPlayer.LoadedMedia && !root.resumeApplied) {
        root.resumeApplied = true
        root.resumeTarget = root.reconnecting ? root.reconnectSample.positionMs : root.session ? root.session.positionMs || 0 : 0
        root.initializeAudio()
        root.selectSubtitle(root.reconnecting ? root.reconnectSample.subtitleIndex
          : root.session && root.session.selectedSubtitle !== undefined ? root.session.selectedSubtitle : -1)
        root.beginPlayback()
      }
      if (mediaStatus === MediaPlayer.EndOfMedia) {
        var knownPosition = root.directSeekTarget >= 0 ? root.directSeekTarget : root.directPosition
        if (root.reconnecting || (root.directPlaybackEstablished
            && root.durationMs > 0 && knownPosition < root.durationMs - 2000)) {
          root.interruptedDirectPlayback()
          return
        }
        root.ending=true
        if(root.progressEnabled && !root.reported && root.hasPlayed) {root.reported=true;root.report("start")}
        root.service.stop({ended:true})
      }
    }
    onTracksChanged:root.initializeAudio()
    onActiveTracksChanged:root.syncAudio()
    onSeekableChanged: if(root.resumeApplied) root.beginPlayback()
    onPositionChanged: {
      if(playbackState !== MediaPlayer.StoppedState)root.lastPosition=media.position
      root.observeDirectPosition(media.position)
      if (playbackState===MediaPlayer.PlayingState && transport.observe(media.position)) return
      var skip=tools.skipTarget(media.position,root.durationMs,root.hasPlayed && root.resumeApplied
        && root.wantsPlayback && media.seekable && playbackState===MediaPlayer.PlayingState
        && !root.pausePriming && !root.ending && !root.reconnecting && !root.stopping && root.directSeekTarget<0)
      if (skip>=0) {root.applySeek(skip);return}
      root.updateNextUpPreview()
    }
    onPlaybackStateChanged: {
      if(playbackState === MediaPlayer.PlayingState) {root.hasPlayed=true;root.maybeStart();if(root.reported)root.report("progress");root.updateNextUpPreview()}
      else if(playbackState === MediaPlayer.PausedState) root.report("progress")
    }
    onErrorOccurred: function(error, errorString) {
      if (root.stopping || root.sourceCleared) return
      if (root.reconnecting || (root.directPlaybackEstablished
          && (error === MediaPlayer.NetworkError || error === MediaPlayer.ResourceError))) {
        root.interruptedDirectPlayback()
        return
      }
      root.service.lastError = qsTr("Playback failed. Check your connection or try another quality.")
      root.service.stop({failed:true})
    }
  }
  Rectangle {
    anchors.centerIn: video
    width: reconnectLabel.implicitWidth + Style.space(32)
    height: reconnectLabel.implicitHeight + Style.space(20)
    color: "#dd000000"
    radius: Style.space(8)
    visible: root.reconnecting
    z: 8
    Text {
      id: reconnectLabel
      objectName: "finarchyReconnecting"
      anchors.centerIn: parent
      text: qsTr("Reconnecting…")
      color: "white"
      font.family: Style.fontFamily
    }
  }
  AmbientFrame {
    id:ambient
    anchors { left:parent.left; right:parent.right; top:parent.top; bottom:root.immersive?parent.bottom:controls.top }
    video:video
    requested:root.preferences.ambientLight===true && !root.compact
  }
  VideoOutput {
    id: video
    objectName: "finarchyVideoOutput"
    anchors { fill:ambient; margins:ambient.inset }
    fillMode: root.preferences.videoFit === "Fill" ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit
    MouseArea {
      anchors.fill: parent
      objectName: "finarchyVideoPointer"
      onClicked: {
        root.forceActiveFocus()
        root.revealControls()
        if (root.preferences.clickPause !== false) singleVideoClick.restart()
      }
      onDoubleClicked: {
        singleVideoClick.stop()
        root.fullscreenRequested()
      }
      onWheel: wheel => root.handleVolumeWheel(wheel)
    }
    Timer {
      id: singleVideoClick
      // Wait for Qt to distinguish a single click from a fullscreen gesture.
      interval: Qt.styleHints.mouseDoubleClickInterval
      onTriggered: if (root.preferences.clickPause !== false) root.togglePause()
    }
  }
  Controls.ToolButton {
    id: segmentButton
    objectName: "finarchySkipSegment"
    anchors { right: video.right; top: video.top; margins: Style.space(16) }
    z: 10
    visible: !!root.skippableMarker
    text: root.skippableMarker && root.skippableMarker.type === "Recap" ? qsTr("Skip recap") : qsTr("Skip intro")
    Keys.onPressed: event => { root.revealControls(); event.accepted = false }
    background: Rectangle {
      radius: Style.space(4)
      color: segmentButton.hovered || segmentButton.visualFocus ? "#dd222222" : "#99000000"
      border.color: "#99ffffff"
    }
    contentItem: DetailText {
      text: segmentButton.text
      color: "white"
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
    onClicked: root.skipSegment()
  }
  Controls.ToolButton {
    id:backOverlay
    visible: !root.compact
    objectName:"finarchyPlayerBackButton"
    anchors{left:video.left;top:video.top;margins:Style.space(16)}
    width:Style.space(44);height:Style.space(40);z:10
    opacity:root.hudOpacity;enabled:root.controlsShown
    Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
    Accessible.name:qsTr("Back to browsing")
    Keys.onPressed: event => { root.revealControls(); event.accepted = false }
    Controls.ToolTip.visible:root.controlsShown && hovered
    Controls.ToolTip.text:Accessible.name
    background:Rectangle{radius:Style.space(4);color:backOverlay.hovered?"#dd222222":"#99000000";border.color:"#66ffffff"}
    contentItem:Canvas {
      onPaint:{var ctx=getContext("2d");ctx.reset();ctx.strokeStyle="white";ctx.lineWidth=2;ctx.lineCap="round";ctx.lineJoin="round";var x=width/2,y=height/2;ctx.beginPath();ctx.moveTo(x+9,y);ctx.lineTo(x-9,y);ctx.moveTo(x-2,y-7);ctx.lineTo(x-9,y);ctx.lineTo(x-2,y+7);ctx.stroke()}
    }
    onClicked:root.service.stop()
  }
  Controls.ToolButton {
    id:fullscreenOverlay
    visible: !root.compact
    objectName:"finarchyFullscreenButton"
    hoverEnabled: true
    anchors{right:video.right;bottom:video.bottom;margins:Style.space(16)}
    width:Style.space(44);height:Style.space(40);z:10
    opacity:root.hudOpacity;enabled:root.controlsShown
    Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
    Accessible.name:root.fullscreen?qsTr("Exit fullscreen"):qsTr("Fullscreen")
    Keys.onPressed: event => { root.revealControls(); event.accepted = false }
    Controls.ToolTip.visible:root.controlsShown && hovered
    Controls.ToolTip.text:Accessible.name
    background:Rectangle{radius:Style.space(4);color:fullscreenOverlay.hovered?"#dd222222":"#99000000";border.color:"#66ffffff"}
    contentItem:Canvas {
      id:fullscreenIcon
      Connections{target:root;function onFullscreenChanged(){fullscreenIcon.requestPaint()}}
      onPaint:{
        var ctx=getContext("2d");ctx.reset();ctx.strokeStyle="white";ctx.lineWidth=1.8;ctx.lineCap="square";ctx.lineJoin="miter"
        var ox=(width-22)/2,oy=(height-18)/2
        var paths=root.fullscreen?[[2,7,8,7,8,2],[14,2,14,7,20,7],[20,11,14,11,14,16],[8,16,8,11,2,11]]:[[2,7,2,2,8,2],[14,2,20,2,20,7],[20,11,20,16,14,16],[8,16,2,16,2,11]]
        ctx.beginPath();paths.forEach(function(p){ctx.moveTo(ox+p[0],oy+p[1]);ctx.lineTo(ox+p[2],oy+p[3]);ctx.lineTo(ox+p[4],oy+p[5])});ctx.stroke()
      }
    }
    onClicked:root.fullscreenRequested()
  }
  SecondCaption {
    tools: root.playbackTools
    positionMs: media.position
    primaryAtTop: root.preferences.subtitlePosition === "Top" && media.activeSubtitleTrack < 0
    bottomInset: root.captionInset + root.nextUpInset
  }
  Rectangle {
    objectName: "finarchySubtitleBackground"
    anchors.horizontalCenter: video.horizontalCenter
    y: root.preferences.subtitlePosition === "Top" ? Style.space(24) : Math.max(Style.space(12),video.height-height-Style.space(24)-root.captionInset-root.nextUpInset)
    width: Math.min(video.width - Style.space(32), subtitleText.implicitWidth + Style.space(24))
    height: subtitleText.implicitHeight + Style.space(12)
    visible: root.captionText !== ""
    color: root.preferences.subtitleBackground === "None" ? "transparent" : root.preferences.subtitleBackground === "Opaque" ? "#000000" : "#99000000"
    DetailText {
      id: subtitleText
      objectName: "finarchySubtitleText"
      anchors.centerIn: parent
      width: Math.min(implicitWidth, video.width - Style.space(56))
      text: root.captionText
      color: ({White:"white",Yellow:"yellow",Cyan:"cyan",Green:"#80ff80"})[root.preferences.subtitleColor] || "white"
      font.pixelSize: Style.space(tools.captionSize)
      font.bold: root.preferences.subtitleBold !== false
      horizontalAlignment: Text.AlignHCenter
      style: Text.Outline
      styleColor: "black"
    }
  }
  Rectangle {
    anchors.centerIn: video
    width: volumeText.implicitWidth + Style.space(32)
    height: volumeText.implicitHeight + Style.space(20)
    radius: Style.space(8)
    color: "#bb000000"
    visible: volumeFeedback.running
    Text {
      id: volumeText
      anchors.centerIn: parent
      text: qsTr("Volume %1%").arg(Math.round(audio.volume * 100))
      color: "white"
      font.family: Style.fontFamily
      font.pixelSize: Style.space(20)
    }
  }
  Rectangle {
    anchors.fill:controls;anchors.margins:-Style.space(8)
    z:4;visible:root.fullscreen;color:"#bb000000";radius:Style.space(4)
    opacity:root.hudOpacity
    Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
  }
  Column {
    id: controls
    visible: !root.compact
    objectName:"finarchyPlayerControls"
    opacity:root.hudOpacity;enabled:root.controlsShown
    z:5
    Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: Style.space(12);rightMargin:Style.space(root.fullscreen?76:12) }
    spacing: Style.space(8)
    Text {
      width: parent.width
      text: transport.status + (root.session?.title || "")
      textFormat: Text.PlainText
      color: "white"
      font.family: Style.fontFamily
      font.pixelSize: Style.space(15)
      elide: Text.ElideRight
    }
    Controls.Slider {
      id:seekSlider
      objectName:"finarchySeekSlider"
      Keys.onPressed: event => { root.revealControls(); event.accepted = false }
      width: parent.width
      from: 0
      to: Math.max(1, root.durationMs)
      value: root.reconnecting ? root.reconnectSample.positionMs : media.position
      enabled: media.seekable && !root.reconnecting
      onMoved: root.seek(value)
      SeekTimeline {
        id:timeline
        slider:seekSlider; session:root.session
        showing:root.controlsShown && !root.compact
        thumbnails:root.preferences.seekPreviews!==false
        onJump:ms=>root.seek(ms)
        onDismissed:{ root.forceActiveFocus();root.revealControls() }
      }
    }
    Flow {
      width: parent.width
      spacing: Style.space(12)
      Button {
        Keys.onPressed: event => { root.revealControls(); event.accepted = false }
        text: !root.pausePriming && media.playbackState === MediaPlayer.PlayingState ? "Pause" : "Play"
        enabled: !root.reconnecting
        bordered: true
        onClicked: { root.togglePause(); root.forceActiveFocus() }
      }
      Button {
        objectName:"finarchyRewindButton"
        text:"↶ " + root.seekBackMs/1000
        Accessible.name:qsTr("Rewind %1 seconds").arg(root.seekBackMs/1000)
        bordered:true;enabled:media.seekable && !root.reconnecting
        Keys.onPressed:event=>{root.revealControls();event.accepted=false}
        onClicked:{root.seek(media.position-root.seekBackMs);root.forceActiveFocus()}
      }
      Button {
        objectName:"finarchyForwardButton"
        text:root.seekForwardMs/1000 + " ↷"
        Accessible.name:qsTr("Fast forward %1 seconds").arg(root.seekForwardMs/1000)
        bordered:true;enabled:media.seekable && !root.reconnecting
        Keys.onPressed:event=>{root.revealControls();event.accepted=false}
        onClicked:{root.seek(media.position+root.seekForwardMs);root.forceActiveFocus()}
      }
      Repeater {
        model: root.episodicPlayback ? [
          {direction: "previous", label: qsTr("Previous episode"), name: "finarchyPreviousEpisode"},
          {direction: "next", label: qsTr("Next episode"), name: "finarchyNextEpisode"}
        ] : []
        Button {
          required property var modelData
          readonly property var targetEpisode: root.service.episodeNeighbors
            ? root.service.episodeNeighbors[modelData.direction] : null
          objectName: modelData.name
          text: modelData.label
          tooltipText: targetEpisode ? targetEpisode.title || targetEpisode.name || text : text
          bordered: true
          enabled: !!targetEpisode && !root.service.transitioningNext && !root.service.playbackSyncPending
            && !root.service.playbackSyncError && root.service.playbackRecoveryCount === 0
          Keys.onPressed: event => { root.revealControls(); event.accepted = false }
          onClicked: root.service.playNeighbor(modelData.direction, root.sample())
        }
      }
      Text {
        objectName:"finarchyPlaybackTime"
        text: {
          var finish=transport.looping ? "" : root.finishTime(root.wallClock,media.position,root.durationMs,media.playbackRate)
          return root.clock(root.reconnecting ? root.reconnectSample.positionMs : media.position)+" - "+root.clock(root.durationMs)
            +(finish ? " · "+qsTr("Ends at %1").arg(finish) : "")
        }
        textFormat:Text.PlainText
        color: "white"
        font.family: Style.fontFamily
      }
      Controls.ToolButton {
        id: volumeButton
        objectName: "finarchyMuteButton"
        width: Style.space(36)
        height: Style.space(32)
        Accessible.name: root.userMuted ? qsTr("Unmute") : qsTr("Mute")
        Keys.onPressed: event => { root.revealControls(); event.accepted = false }
        Controls.ToolTip.visible: root.controlsShown && hovered
        Controls.ToolTip.text: Accessible.name
        background: Rectangle { radius: Style.space(4); color: volumeButton.hovered ? "#dd222222" : "#99000000"; border.color: "#66ffffff" }
        contentItem: Canvas {
          id: volumeIcon
          Connections {
            target: root
            function onUserMutedChanged() { volumeIcon.requestPaint() }
          }
          Connections {
            target: volumeSlider
            function onValueChanged() { volumeIcon.requestPaint() }
          }
          onPaint: {
            var ctx=getContext("2d");ctx.reset();ctx.fillStyle="white";ctx.strokeStyle="white";ctx.lineWidth=2;ctx.lineCap="round";ctx.lineJoin="round"
            var x=width/2,y=height/2
            ctx.beginPath();ctx.moveTo(x-10,y-4);ctx.lineTo(x-5,y-4);ctx.lineTo(x+1,y-9);ctx.lineTo(x+1,y+9);ctx.lineTo(x-5,y+4);ctx.lineTo(x-10,y+4);ctx.closePath();ctx.fill()
            if(root.userMuted || volumeSlider.value===0) {
              ctx.beginPath();ctx.moveTo(x+5,y-5);ctx.lineTo(x+11,y+5);ctx.moveTo(x+11,y-5);ctx.lineTo(x+5,y+5);ctx.stroke()
            } else {
              ctx.beginPath();ctx.arc(x+1,y,6,-Math.PI/3,Math.PI/3);ctx.stroke()
              ctx.beginPath();ctx.arc(x+1,y,10,-Math.PI/3,Math.PI/3);ctx.stroke()
            }
          }
        }
        onClicked: root.toggleMute()
      }
      Controls.Slider {
        id: volumeSlider
        objectName:"finarchyVolumeSlider"
        Keys.onPressed: event => { root.revealControls(); event.accepted = false }
        onMoved:root.volumeChangedByUser()
        width: Style.space(100)
        from: 0
        to: 1
        value:root.userMuted?0:root.configuredVolume()
      }
      QualitySelector {
        id:qualitySelector
        visible:!root.room && !root.session?.offline
        quality:root.session?.autoQuality ? "auto" : (root.session || {}).quality || "direct"
        width:Math.min(parent.width,Style.space(360))
        enabled:root.controlsShown && !root.reconnecting
        onQualityChosen:value=>{root.revealControls();if(value!==quality)root.service.changePlaybackOptions(value,root.selectedAudio,root.sample())}
        Keys.onPressed:event=>{root.revealControls();event.accepted=false}
      }
      Button {
        objectName:"finarchyChapters"
        visible:timeline.chapters.length>0
        enabled:seekSlider.enabled
        bordered:true; text:qsTr("Chapters")
        onClicked:timeline.browse()
      }
      Button {
        objectName:"finarchyPipButton"
        visible:root.canPin
        text:qsTr("PiP")
        tooltipText:qsTr("Picture-in-picture (Ctrl+P)")
        bordered:true
        onClicked:root.pipRequested()
      }
      Button {
        id: optionsButton
        objectName:"finarchyPlaybackOptions"
        text:qsTr("Playback settings")
        bordered:true
        enabled:!root.reconnecting && !!root.session
        onClicked:toolsPopup.open()
      }
      Button {
        visible:!!root.room
        objectName:"finarchyLeaveGroup"
        text:qsTr("Leave group")
        bordered:true
        onClicked:root.service.stop()
      }
      DetailText { visible:!!root.session?.offline; text:qsTr("Offline"); color:"white" }
      DetailText {
        visible:!!root.room
        width:Math.min(parent.width,Style.space(320))
        color:"white"
        text:root.room ? [root.room.groupName,root.room.status,root.room.members.join(", ")].filter(Boolean).join(" · ") : ""
        maximumLineCount:2
        elide:Text.ElideRight
      }
      AudioSelector {
        id:audioSelector
        width:Math.min(Style.space(280),parent.width)
        tracks:root.session?root.session.audioTracks || []:[]
        selectedTrack:root.selectedAudio
        enabled: !root.reconnecting
        Keys.onPressed:event=>{root.revealControls();event.accepted=false}
        onHighlightedIndexChanged:if(popup.visible)root.revealControls()
        onChosen:trackIndex=>root.selectAudio(trackIndex)
      }
      SubtitleSelector {
        id:subtitleSelector
        Keys.onPressed: event => { root.revealControls(); event.accepted = false }
        onHighlightedIndexChanged:if(popup.visible)root.revealControls()
        width: Math.min(Style.space(280), parent.width)
        tracks: root.session ? root.session.subtitles || [] : []
        selectedTrack: root.selectedSubtitle
        enabled: !root.reconnecting
        onChosen: trackIndex => {
          root.service.chooseSubtitle(trackIndex)
          root.selectSubtitle(trackIndex)
          root.forceActiveFocus()
        }
      }
    }
    DetailText {
      width: parent.width
      visible: root.episodicPlayback && !!root.service.episodeNavigationError
      text: root.service.episodeNavigationError || ""
      color: "white"
    }
    DetailText {
      width: parent.width
      visible: root.subtitleLoading || root.subtitleError !== "" || root.audioError !== ""
      text: root.audioError || (root.subtitleLoading ? qsTr("Loading subtitles…") : root.subtitleError)
      color: root.subtitleError !== "" ? Commons.Color.urgent : "white"
    }
    Text {
      objectName: "finarchyPlaybackStatus"
      width: parent.width
      wrapMode: Text.WordWrap
      visible: !root.reconnecting && (root.streamStalled || media.mediaStatus === MediaPlayer.LoadingMedia || media.mediaStatus === MediaPlayer.BufferingMedia)
      text: root.streamStalled ? qsTr("Playback stalled. Check your connection or go back and try again.") : qsTr("Loading video…")
      color: "white"
      font.family: Style.fontFamily
    }
  }
}
