import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

// Each player owns one instance. All timestamps are media milliseconds;
// only the pause deadline uses wall time.
Column {
  id: root
  required property var session
  required property bool ready
  required property bool seekable
  required property double positionMs
  required property double durationMs
  required property real speed
  signal changeSpeed(real value)
  signal jump(double ms)
  signal pauseDue()
  readonly property bool solo: !!session && !session.together
  readonly property bool canSeek: solo && ready && seekable && durationMs>0
  readonly property bool repeatAllowed: canSeek && (session.offline || session.playMethod==="DirectPlay")
  readonly property var rates:[0.5,0.75,1,1.25,1.5,1.75,2]
  property double markA:-1
  property double markB:-1
  property double deadline:0
  property int remaining:0
  readonly property bool looping: markA>=0 && markB>markA
  readonly property string status: {
    const labels=[]
    if (speed!==1) labels.push(speed+"×")
    if (looping) labels.push(qsTr("Loop %1–%2").arg(stamp(markA)).arg(stamp(markB)))
    else if (markA>=0) labels.push(qsTr("A: %1").arg(stamp(markA)))
    if (deadline) labels.push(qsTr("Pause in %1:%2").arg(Math.floor(remaining/60)).arg(String(remaining%60).padStart(2,"0")))
    return labels.length ? labels.join(" · ")+"   |   " : ""
  }
  readonly property double target: parseTime(timestamp.text)
  visible:solo
  enabled:ready
  spacing:Style.space(8)
  onSessionChanged:{ clearLoop(); cancelTimer(); timestamp.clear() }
  onRepeatAllowedChanged:if(!repeatAllowed)clearLoop()
  function setRate(rate) {
    if (solo && ready && rates.includes(rate)) changeSpeed(rate)
  }
  function shortcut(event) {
    if (!solo || !ready || event.modifiers!==Qt.NoModifier || event.isAutoRepeat) return false
    switch(event.key) {
    case Qt.Key_BracketLeft: setRate(speed-0.25); break
    case Qt.Key_BracketRight: setRate(speed+0.25); break
    case Qt.Key_Backslash: setRate(1); break
    case Qt.Key_L:
      if (!repeatAllowed) return false
      if (looping) clearLoop()
      else if (markA<0) startSection()
      else endSection()
      break
    default:return false
    }
    return true
  }
  function parseTime(text) {
    if (!/^(?:\d{1,3}:)?\d{1,2}:[0-5]\d$/.test(text)) return -1
    const parts=text.split(":").map(Number)
    if (parts.length===3 && parts[1]>=60) return -1
    const ms=parts.reduce((seconds,n)=>seconds*60+n,0)*1000
    return ms<durationMs ? ms : -1
  }
  function stamp(ms) {
    const seconds=Math.floor(ms/1000)
    return Math.floor(seconds/60)+":"+String(seconds%60).padStart(2,"0")+"."+Math.floor(ms%1000/100)
  }
  function clearLoop() {
    markB=-1
    markA=-1
    returnWatch.stop()
  }
  function startSection() {
    if (!repeatAllowed || positionMs<0 || positionMs>durationMs-1500) return
    clearLoop()
    markA=positionMs
  }
  function endSection() {
    if (!repeatAllowed || markA<0 || positionMs<markA+1000 || positionMs>durationMs-500) return
    markB=positionMs
    returnWatch.restart()
    jump(markA)
  }
  // Ignore late samples from before the seek. Abandon an unsuccessful
  // return rather than flooding a slow decoder with more seeks.
  Timer { id:returnWatch; interval:5000; onTriggered:root.clearLoop() }
  onPositionMsChanged:if(returnWatch.running && positionMs>=markA-250 && positionMs<markB)returnWatch.stop()
  function observe(ms) {
    if (!looping || !repeatAllowed) return false
    if (!returnWatch.running && ms>=markB) {
      returnWatch.restart()
      jump(markA)
    }
    return true
  }
  function manualSeek() { if (looping) clearLoop() }
  function cancelTimer() { deadline=0; remaining=0 }
  function arm(minutes) {
    if (!solo || !ready || ![5,15,30,45,60,90].includes(minutes)) return
    deadline=Date.now()+minutes*60000
    remaining=minutes*60
  }
  function tick(now) {
    if (!deadline) return
    remaining=Math.max(0,Math.ceil((deadline-now)/1000))
    if (!remaining && ready && solo) { cancelTimer(); pauseDue() }
  }
  Timer { interval:500; repeat:true; running:root.deadline>0; onTriggered:root.tick(Date.now()) }
  DetailText { text:qsTr("Playback speed · %1×").arg(root.speed); font.bold:true }
  Flow {
    width:parent.width; spacing:Style.space(6)
    Repeater {
      model:root.rates
      Button {
        required property real modelData
        text:modelData+"×"; bordered:true; enabled:root.speed!==modelData
        onClicked:root.setRate(modelData)
      }
    }
  }
  Flow {
    width:parent.width; spacing:Style.space(8)
    Controls.TextField {
      id:timestamp
      width:Style.space(138); maximumLength:9
      enabled:root.canSeek
      placeholderText:"H:MM:SS"; Accessible.name:qsTr("Jump to time")
      color:Commons.Color.foreground; placeholderTextColor:Commons.Color.muted
      background:Rectangle {radius:Style.space(6);color:Commons.Color.settings.surface;border.color:timestamp.activeFocus?Commons.Color.accent:Commons.Color.settings.border}
      onAccepted:if(go.enabled)go.clicked()
    }
    Button {
      id:go; text:qsTr("Jump to time"); bordered:true
      enabled:root.canSeek && root.target>=0
      onClicked:{root.manualSeek(); root.jump(root.target)}
    }
  }
  DetailText {
    width:parent.width; visible:timestamp.text.length>0 && root.target<0
    text:qsTr("Enter M:SS or H:MM:SS before the end of the video.")
  }
  Flow {
    visible:root.repeatAllowed; width:parent.width; spacing:Style.space(8)
    Button {
      text:qsTr("Set A"); bordered:true; enabled:root.positionMs<=root.durationMs-1500
      onClicked:root.startSection()
    }
    Button {
      text:qsTr("Loop to B"); bordered:true
      enabled:!root.looping && root.markA>=0 && root.positionMs>=root.markA+1000 && root.positionMs<=root.durationMs-500
      onClicked:root.endSection()
    }
    Button { text:qsTr("Clear A–B"); bordered:true; enabled:root.markA>=0; onClicked:root.clearLoop() }
  }
  DetailText {
    visible:root.markA>=0; width:parent.width
    text:root.looping ? qsTr("Repeating %1 – %2").arg(root.stamp(root.markA)).arg(root.stamp(root.markB))
      : qsTr("Start: %1 · Set B at least one second later.").arg(root.stamp(root.markA))
  }
  Flow {
    width:parent.width; spacing:Style.space(8)
    Controls.ComboBox { id:minutes; model:[5,15,30,45,60,90]; currentIndex:2; Accessible.name:qsTr("Pause after (minutes)") }
    Button { text:qsTr("Pause in %1 min").arg(minutes.currentText); bordered:true; onClicked:root.arm(Number(minutes.currentText)) }
    Button {
      visible:root.deadline>0; bordered:true
      text:qsTr("Cancel · %1:%2").arg(Math.floor(root.remaining/60)).arg(String(root.remaining%60).padStart(2,"0"))
      onClicked:root.cancelTimer()
    }
  }
  DetailText { width:parent.width; text:qsTr("These controls reset when this playback session ends."); color:Commons.Color.muted }
}
