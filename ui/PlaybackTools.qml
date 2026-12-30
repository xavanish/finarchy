import QtQuick
import qs.Commons
import qs.Ui
import "theme" as Commons

Column {
  id: tools
  objectName: "finarchyPlaybackTools"
  required property var service
  required property var session
  required property int audioIndex
  required property string bufferStatus
  property string resolution: ""
  property bool nativeCaptions: false
  property int primaryIndex: -1
  property int secondIndex: -1
  property int secondDelay: 0
  property int secondGeneration: 0
  property string secondStatus: ""
  property var secondCues: []
  readonly property var alternatives: session?.offline ? [] :
    (session?.subtitles || []).filter(t => t.text && t.index >= 0 && t.index !== primaryIndex)
  onSessionChanged: chooseSecond(-1)
  onPrimaryIndexChanged: if (primaryIndex === secondIndex || primaryIndex < 0) chooseSecond(-1)
  function chooseSecond(index) {
    var seq = ++secondGeneration
    secondCues = []
    secondDelay = 0
    secondStatus = ""
    secondIndex = -1
    if (primaryIndex < 0 || !alternatives.some(t=>t.index===index)) return
    secondIndex = index
    secondStatus = qsTr("Loading second track…")
    service.loadSubtitle(index,function(result,error) {
      if (!tools || seq !== tools.secondGeneration) return
      if (error || !result?.cues?.length) {
        tools.secondStatus = qsTr("Second track unavailable.")
        tools.secondIndex = -1
        return
      }
      tools.secondStatus = ""
      tools.secondCues = result.cues
    })
  }
  function secondAt(ms) {
    var low = 0, high = secondCues.length
    while (low < high) {
      var middle = (low + high) >> 1
      if (secondCues[middle].start <= ms) low = middle + 1
      else high = middle
    }
    var cue = secondCues[low-1]
    return cue && ms < cue.end ? cue.text : ""
  }
  readonly property var info: session?.diagnostics || ({})
  readonly property var saved: session?.playerChoices || ({})
  readonly property int defaultSize: service.clientSettings?.subtitleSize || 24
  property int captionSize: saved.size ?? defaultSize
  property int delayMs: saved.delayMs || 0
  property bool skipIntro: saved.skipIntro === true
  property bool skipCredits: saved.skipCredits === true
  property var skipped: ({})
  readonly property bool series: session?.type === "Episode" && !!session.seriesId && !session.together && !session.offline
  readonly property var audio: (session?.audioTracks || []).find(t => t.index === audioIndex)
  spacing: Style.space(10)

  function choose(key, value) {
    if (!session) return
    if (key === "size") captionSize = value ?? defaultSize
    if (key === "delayMs") delayMs = value
    if (key === "skipIntro") skipIntro = value
    if (key === "skipCredits") skipCredits = value
    service.choosePlayerSetting(session.playSessionId, key, value)
  }
  // Consume each real, bounded marker only once. A rewind lets the viewer
  // watch it. Never synthesize an ended event or skip post-credit scenes.
  function skipTarget(position, duration, advancing) {
    if (!advancing || !series || !(duration > 0) || !(position >= 0)) return -1
    for (var marker of service.playbackMarkers || []) {
      if (!(marker.type === "Intro" && skipIntro || marker.type === "Outro" && skipCredits)) continue
      var end = Math.min(duration - 350, marker.endMs)
      if (skipped[marker.type] || !(marker.startMs >= 0 && marker.startMs <= position
          && marker.endMs <= duration + 250 && end > position + 500)) continue
      skipped[marker.type] = true
      return end
    }
    return -1
  }
  function rate(bps) {
    return bps ? qsTr("%1 Mb/s").arg((bps / 1000000).toFixed(2)) : "—"
  }
  DetailText {
    width: parent.width
    visible: tools.primaryIndex < 0 || !tools.alternatives.length
    text: tools.session?.offline ? qsTr("Offline playback uses one saved subtitle.") :
          tools.primaryIndex < 0 ? qsTr("Select a primary subtitle to pair a second online text track.") :
          qsTr("No other online text track is available for a second subtitle.")
  }
  Column {
    width: parent.width
    spacing: Style.space(6)
    visible: tools.primaryIndex >= 0 && tools.alternatives.length > 0
    DetailText { width:parent.width; text: qsTr("Second subtitle · this session"); font.bold:true }
    SubtitleSelector {
      objectName: "secondTrack"
      Accessible.name: qsTr("Second subtitle")
      width: parent.width
      tracks: tools.alternatives
      selectedTrack: tools.secondIndex
      prefix: false
      onChosen: index => tools.chooseSecond(index)
    }
    DetailText { width:parent.width; visible:!!text; text:tools.secondStatus }
    Flow {
      visible: tools.secondIndex >= 0
      width: parent.width
      spacing: Style.space(6)
      Button { text: qsTr("Earlier"); bordered:true; enabled:tools.secondDelay > -5000; onClicked:tools.secondDelay-=100 }
      Button { text: qsTr("Later"); bordered:true; enabled:tools.secondDelay < 5000; onClicked:tools.secondDelay+=100 }
      Button { text: qsTr("Reset"); bordered:true; onClicked:tools.secondDelay=0 }
      DetailText { text:qsTr("Delay %1 s").arg((tools.secondDelay/1000).toFixed(1)) }
    }
  }
  DetailText { width:parent.width; text: qsTr("Primary size and timing · this title"); font.bold: true; color: Commons.Color.accent }
  Flow {
    width: parent.width; spacing: Style.space(6)
    Button { text: "A−"; Accessible.name:qsTr("Smaller subtitles"); bordered:true; enabled:tools.captionSize>12; onClicked:tools.choose("size",tools.captionSize-1) }
    Button { text: "A+"; Accessible.name:qsTr("Larger subtitles"); bordered:true; enabled:tools.captionSize<48; onClicked:tools.choose("size",tools.captionSize+1) }
    Button { text: qsTr("−1 s"); bordered:true; enabled:tools.delayMs > -5000; onClicked:tools.choose("delayMs",Math.max(-5000,tools.delayMs-1000)) }
    Button { text: qsTr("Earlier"); bordered:true; enabled:tools.delayMs > -5000; onClicked:tools.choose("delayMs",tools.delayMs-100) }
    Button { text: qsTr("Later"); bordered:true; enabled:tools.delayMs < 5000; onClicked:tools.choose("delayMs",tools.delayMs+100) }
    Button { text: qsTr("+1 s"); bordered:true; enabled:tools.delayMs < 5000; onClicked:tools.choose("delayMs",Math.min(5000,tools.delayMs+1000)) }
    Button { text: qsTr("Reset"); bordered:true; onClicked:{ tools.choose("size",null);tools.choose("delayMs",0) } }
  }
  DetailText {
    width:parent.width
    text:qsTr("Size %1  ·  Delay %2 s").arg(tools.captionSize).arg((tools.delayMs/1000).toFixed(1))
  }
  DetailText {
    width:parent.width; visible:tools.nativeCaptions
    text:qsTr("These adjustments apply to text cues. Qt renders the current embedded track itself.")
  }
  DetailText { visible:tools.series; text:qsTr("This series · Jellyfin markers only"); font.bold:true; color:Commons.Color.accent }
  Flow {
    width:parent.width; visible:tools.series; spacing:Style.space(6)
    Button { bordered:true; text:tools.skipIntro ? qsTr("Skip intro: On") : qsTr("Skip intro: Off"); onClicked:tools.choose("skipIntro",!tools.skipIntro) }
    Button { bordered:true; text:tools.skipCredits ? qsTr("Skip credits: On") : qsTr("Skip credits: Off"); onClicked:tools.choose("skipCredits",!tools.skipCredits) }
  }
  DetailText { visible:!!tools.service.temporaryConnectionId; text:qsTr("Temporary account: changes last for this playback."); width:parent.width }
  DetailText { text:qsTr("Playback diagnostics"); font.bold:true; color:Commons.Color.accent }
  DetailText {
    objectName:"finarchyDiagnostics"
    width:parent.width
    text:{
      var d=tools.info, s=tools.session || {}, transcode=s.playMethod==="Transcode"
      var lines=[(s.offline ? qsTr("Offline") : transcode ? qsTr("Transcode · %1 · H.264 / AAC").arg(s.quality) : qsTr("Direct Play"))
                 + (tools.resolution ? "  ·  "+tools.resolution : "")]
      if (d.videoCodec || d.width || d.sourceBitrate)
        lines.push(qsTr("Source: %1  ·  %2  ·  %3").arg(d.width && d.height ? d.width+"×"+d.height : "—").arg(d.videoCodec || "—").arg(tools.rate(d.sourceBitrate)))
      if (tools.audio) lines.push(qsTr("Source audio: %1").arg(tools.audio.label || tools.audio.codec || "—"))
      if (d.targetBps) lines.push(qsTr("Maximum output: %1").arg(tools.rate(d.targetBps)))
      if (d.connectionBps) lines.push(qsTr("Connection at start: %1").arg(tools.rate(d.connectionBps)))
      var reason=({manual:qsTr("Manual quality preset"),bandwidth:qsTr("Auto: connection speed"),limit:qsTr("Auto: account bitrate limit"),
                   fits:qsTr("Auto: original quality preferred"),unknown:qsTr("Auto: unknown source bitrate"),
                   unavailable:qsTr("Auto: conversion unavailable"),unmeasured:qsTr("Auto: speed test unavailable")})[d.reason]
      if (reason) lines.push(reason)
      lines.push(tools.bufferStatus)
      return lines.join("\n")
    }
  }
}
