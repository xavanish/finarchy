import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  required property var service
  readonly property var store: service ? service.downloads || null : null
  property var confirm: null
  anchors.centerIn: parent
  width: Math.min(Style.space(780),parent.width-Style.space(24))
  height: Math.min(Style.space(650),parent.height-Style.space(24))
  padding: Style.space(20)
  modal:true
  focus:true
  background: Rectangle { radius:Style.space(12); color:Commons.Color.background; border.color:Commons.Color.popups.border }
  Connections {
    target:root.store
    function onShow() { root.store.refreshOnShow(); root.open() }
    function onAccountChanged() { root.close(); search.clear(); filter.currentIndex=0; sort.currentIndex=0 }
  }
  Connections {
    target:root.service
    function onPlayingChanged() { if (root.service.playing) root.close() }
  }
  onClosed: { confirm=null; search.clear(); filter.currentIndex=0; budget.currentIndex=2; captions.currentIndex=0 }
  readonly property bool planning:filter.currentIndex===4
  readonly property var limits:[30,60,90,120,180,240,360]
  readonly property int minutes:limits[budget.currentIndex] || 90
  function remaining(i) {return Math.max(0,(i.durationMs || 0)-(i.positionMs || 0))}
  readonly property int plannedMinutes:planning ? Math.ceil(rows.reduce((sum,i)=>sum+remaining(i),0)/60000) : 0
  readonly property real reviewBytes:filter.currentIndex===2 ? rows.reduce((sum,i)=>sum+i.bytes,0) : 0
  readonly property var rows: {
    if (!store) return []
    const query = search.text.trim().toLowerCase()
    const saved = store.items.filter(i=>{
      if (filter.currentIndex===1) return i.intact
      if (filter.currentIndex===2) return i.intact && i.completed && !i.pending && !i.syncing && !i.conflict
      if (filter.currentIndex===3) return !i.intact || i.pending
      if (planning) return i.intact && !i.completed && !i.conflict && !i.syncing && remaining(i)>0 &&
        (!captions.currentIndex || i.externalSubtitle || i.subtitleCount>0)
      return true
    })
    if (sort.currentIndex===1) saved.sort((a,b)=>b.bytes-a.bytes)
    if (sort.currentIndex===2) saved.sort((a,b)=>a.durationMs-b.durationMs)
    const jobs = filter.currentIndex===0 ? store.transfers.concat(store.waiting,store.failures)
               : filter.currentIndex===3 ? store.failures : []
    const matches=jobs.concat(saved).filter(i=>!query || String(i.title).toLowerCase().includes(query))
    if(!planning)return matches
    // Keep the chosen sort order. Skip an oversized title so a shorter
    // one later in the list can still fit. No playback or queue changes.
    let left=minutes*60000
    return matches.filter(i=>{
      if(remaining(i)>left)return false
      left-=remaining(i)
      return true
    })
  }
  function size(bytes) {
    return bytes>=1073741824 ? qsTr("%1 GiB").arg((bytes/1073741824).toFixed(2))
                             : qsTr("%1 MiB").arg((bytes/1048576).toFixed(1))
  }
  function time(ms) {
    var s=Math.floor(ms/1000)
    return Math.floor(s/60)+":"+String(s%60).padStart(2,"0")
  }
  function progress(i) {
    if (i.cancelling) return qsTr("Cancelling…")
    if (!i.total) return qsTr("Preparing download…")
    if (i.bytes>=i.total) return qsTr("Finishing video and subtitles…")
    let text = qsTr("Downloading · %1% · %2 of %3").arg(Math.floor(100*i.bytes/i.total)).arg(size(i.bytes)).arg(size(i.total))
    if (i.bytesPerSecond>0) {
      const seconds = Math.ceil((i.total-i.bytes)/i.bytesPerSecond)
      const rate = i.bytesPerSecond<1048576 ? qsTr("%1 KiB").arg(Math.ceil(i.bytesPerSecond/1024)) : size(i.bytesPerSecond)
      text += qsTr(" · %1/s · about %2 left").arg(rate).arg(seconds>=60 ? qsTr("%1 min").arg(Math.ceil(seconds/60)) : qsTr("%1 s").arg(seconds))
    }
    return text
  }
  function ask(item,action) {
    confirm={item:item,action:action}
  }
  component Action: Button {
    bordered:true
    enabled:!!root.store && !root.store.busy && !root.service.serverBusy
  }
  contentItem: ColumnLayout {
    spacing:Style.space(12)
    RowLayout {
      DetailText { text:qsTr("Downloads"); Layout.fillWidth:true; font.bold:true; font.pixelSize:Style.space(22) }
      Button { text:qsTr("Close"); onClicked:root.close() }
    }
    DetailText {
      Layout.fillWidth:true
      text:qsTr("%1 · %2 saved · %3 of video").arg(root.service?.userName || "")
          .arg(root.store?.items.filter(i=>i.intact).length || 0)
          .arg(root.size(root.store ? root.store.items.reduce((sum,i)=>sum+(i.intact?i.bytes:0),0) : 0))
          + (root.store?.freeBytes != null ? qsTr(" · %1 free (2 GiB reserved)").arg(root.size(root.store.freeBytes)) : qsTr(" · Free space unknown"))
    }
    Flow {
      Layout.fillWidth:true
      visible:!root.confirm
      spacing:Style.space(8)
      Controls.TextField {
        id:search
        objectName:"downloadSearch"
        width:Math.min(parent.width,Style.space(215))
        placeholderText:qsTr("Find a download")
        Accessible.name:placeholderText
        maximumLength:100
        color:Commons.Color.foreground
        placeholderTextColor:Commons.Color.settings.subtle
        background:Rectangle {radius:Style.space(6);color:Commons.Color.settings.surface;border.color:search.activeFocus?Commons.Color.accent:Commons.Color.settings.border}
        Keys.onEscapePressed:event=>{event.accepted=!!text;clear()}
      }
      Controls.ComboBox {
        id:filter
        objectName:"downloadFilter"
        Accessible.name:qsTr("Filter downloads")
        model:[qsTr("All downloads"),qsTr("Ready offline"),qsTr("Watched and synced"),qsTr("Needs attention"),qsTr("Trip planner")]
        implicitContentWidthPolicy:Controls.ComboBox.WidestText
      }
      Controls.ComboBox {
        id:sort
        objectName:"downloadSort"
        Accessible.name:qsTr("Sort saved videos")
        model:[qsTr("By title"),qsTr("Largest first"),qsTr("Shortest first")]
        implicitContentWidthPolicy:Controls.ComboBox.WidestText
      }
    }
    Flow {
      Layout.fillWidth:true;visible:root.planning && !root.confirm;spacing:Style.space(8)
      Controls.ComboBox {
        id:budget;objectName:"tripBudget";currentIndex:2
        Accessible.name:qsTr("Travel time")
        model:root.limits.map(n=>qsTr("%1 minutes").arg(n))
        implicitContentWidthPolicy:Controls.ComboBox.WidestText
      }
      Controls.ComboBox {
        id:captions;objectName:"tripCaptions"
        Accessible.name:qsTr("Subtitle availability")
        model:[qsTr("Subtitles optional"),qsTr("Subtitles required")]
        implicitContentWidthPolicy:Controls.ComboBox.WidestText
      }
    }
    DetailText {
      Layout.fillWidth:true;visible:!root.confirm && (root.planning || filter.currentIndex===2)
      text:root.planning ? qsTr("%1 of %2 min · Unfinished titles in sort order, using remaining time at 1×. Play each manually.")
        .arg(root.plannedMinutes).arg(root.minutes)
        : qsTr("%1 of watched, synced video shown. Review and remove copies individually.").arg(root.size(root.reviewBytes))
    }
    RowLayout {
      Layout.fillWidth:true
      visible:!root.confirm && (!!root.store?.queueBusy || !!root.store?.paused)
      DetailText {
        Layout.fillWidth:true
        text:qsTr("%1 waiting · One download at a time").arg(root.store?.waiting.length || 0)
          + (root.store?.paused ? qsTr(" · Current transfer will finish") : "")
      }
      Button {
        objectName:"downloadPause"
        bordered:true
        text:root.store?.paused ? qsTr("Resume queue") : qsTr("Pause queue")
        onClicked:root.store.paused=!root.store.paused
      }
    }
    DetailText { Layout.fillWidth:true; color:Commons.Color.accent; visible:!!text; text:root.store?.message || "" }
    ListView {
      id:list
      Layout.fillWidth:true
      Layout.fillHeight:true
      clip:true
      spacing:Style.space(10)
      visible:!root.confirm
      model:root.rows
      Controls.ScrollBar.vertical:Controls.ScrollBar {}
      DetailText {
        anchors.centerIn:parent
        width:parent.width*0.86
        horizontalAlignment:Text.AlignHCenter
        visible:!list.count
        text:search.text || filter.currentIndex ? qsTr("No matching downloads.") :
             qsTr("Open a movie or episode and choose Save offline. Watch progress syncs when Jellyfin is reachable again.")
      }
      delegate: Rectangle {
        id:card
        required property var modelData
        readonly property bool transfer: modelData.total !== undefined
        readonly property bool saved: modelData.intact !== undefined
        width:list.width-Style.space(12)
        height:body.implicitHeight+Style.space(28)
        radius:Style.space(8)
        color:Commons.Color.settings.surface
        Column {
          id:body
          anchors {left:parent.left; right:parent.right; top:parent.top; margins:Style.space(14)}
          spacing:Style.space(8)
          DetailText { width:parent.width; font.bold:true; text:card.modelData.title }
          DetailText {
            width:parent.width
            text:{
              var i=card.modelData
              if (card.transfer) return root.progress(i)
              if (i.queued) return root.store.paused ? qsTr("Queue paused") : qsTr("Waiting to download")
              if (i.failure) return qsTr("Download failed · %1").arg(i.failure)
              var state=!i.intact ? qsTr("File missing or incomplete") : i.syncing ? qsTr("Syncing…")
                : i.conflict ? qsTr("Server position changed") : i.pending ? qsTr("Saved locally · Sync pending") : qsTr("Ready offline")
              const captions=i.externalSubtitle ? qsTr("External subtitle saved") : i.subtitleCount ? qsTr("%1 embedded subtitles").arg(i.subtitleCount) : qsTr("No subtitles")
              return [root.size(i.bytes),root.planning ? qsTr("%1 min left").arg(Math.ceil(root.remaining(i)/60000)) :
                i.completed ? qsTr("Watched") : root.time(i.positionMs)+" / "+root.time(i.durationMs),state,i.intact?captions:""].filter(Boolean).join(" · ")
            }
          }
          Controls.ProgressBar {
            width:parent.width
            visible:card.transfer || card.modelData.positionMs>0
            indeterminate:card.transfer && !card.modelData.total
            value:card.transfer ? card.modelData.bytes/(card.modelData.total || 1) : card.modelData.positionMs/(card.modelData.durationMs || 1)
          }
          DetailText {
            width:parent.width; visible:!!card.modelData.conflict
            text:!visible ? "" : qsTr("This device: %1 · Jellyfin: %2")
              .arg(card.modelData.completed ? qsTr("Watched") : root.time(card.modelData.positionMs))
              .arg(card.modelData.conflict.played ? qsTr("Watched") : root.time(card.modelData.conflict.ticks/10000))
          }
          Flow {
            width:parent.width; spacing:Style.space(8)
            enabled:!card.modelData.syncing
            Action { visible:card.transfer && !card.modelData.cancelling; text:qsTr("Cancel"); onClicked:root.store.act("cancel",card.modelData) }
            Action { visible:!!card.modelData.queued && root.store.waiting[0]?.id!==card.modelData.id; text:qsTr("Download next"); onClicked:root.store.moveNext(card.modelData.id) }
            Action { visible:!!card.modelData.queued; text:qsTr("Remove from queue"); onClicked:root.store.dismiss(card.modelData.id) }
            Action { visible:!!card.modelData.failure; text:qsTr("Retry from start"); onClicked:root.store.retry(card.modelData.id) }
            Action { visible:!!card.modelData.failure; text:qsTr("Dismiss"); onClicked:root.store.dismiss(card.modelData.id) }
            Action {
              objectName:"finarchyOfflinePlay"
              visible:!!card.modelData.intact
              text:card.modelData.positionMs>0 ? qsTr("Resume offline") : qsTr("Play offline")
              onClicked:root.service.play(card.modelData,false,{offline:true})
            }
            Action {
              visible:!!card.modelData.intact && card.modelData.positionMs>0
              text:qsTr("From start")
              onClicked:root.service.play(card.modelData,true,{offline:true})
            }
            Action { visible:!!card.modelData.pending && !card.modelData.conflict; text:qsTr("Sync now"); onClicked:root.store.act("sync",card.modelData) }
            Action { visible:!!card.modelData.conflict; text:qsTr("Keep local"); onClicked:root.ask(card.modelData,"keepLocal") }
            Action { visible:!!card.modelData.conflict; text:qsTr("Keep Jellyfin"); onClicked:root.ask(card.modelData,"keepServer") }
            Action { visible:card.saved && !card.modelData.pending; text:qsTr("Remove"); onClicked:root.ask(card.modelData,"remove") }
          }
        }
      }
    }
    ColumnLayout {
      visible:!!root.confirm
      Layout.fillHeight:true
      Layout.fillWidth:true
      DetailText { Layout.fillWidth:true; font.bold:true; text:root.confirm?.item.title || "" }
      DetailText {
        Layout.fillWidth:true
        text:root.confirm?.action==="remove" ? qsTr("Remove this download from this device? The original stays on Jellyfin.")
          : root.confirm?.action==="keepLocal" ? qsTr("Replace Jellyfin’s watch progress with this device’s position?")
          : qsTr("Discard this device’s watch position and use Jellyfin’s progress?")
      }
      Row {
        spacing:Style.space(8)
        Action { text:qsTr("Cancel"); onClicked:root.confirm=null }
        Action { text:qsTr("Confirm"); onClicked:{root.store.act(root.confirm.action,root.confirm.item);root.confirm=null} }
      }
    }
  }
}
