import QtQuick

Item {
  id: root
  required property var service
  property var items: []
  property var transfers: []
  property string message: ""
  property bool busy: false
  property int generation: 0
  property int revision: 0
  property var attempted: ({})
  readonly property string account: service && service.configured && !service.temporaryConnectionId && service.userId
    ? JSON.stringify([service.server,service.userId]) : ""
  readonly property bool pending: items.some(item => item.pending && !item.conflict)
  signal show()
  onAccountChanged: {
    generation++
    items = []
    transfers = []
    attempted = {}
    message = ""
    busy = false
    if (account && service.backendEnabled) Qt.callLater(bootstrap)
  }
  function bootstrap() { refresh(true) }
  function contains(id) { return items.some(i=>i.id===id) || transfers.some(i=>i.id===id) }
  function refresh(sync) {
    if (!account || !service.backendEnabled) return
    var token = generation, request = ++revision
    service.call("offline",{action:"list"},function(data,error) {
      if (token !== root.generation || request !== root.revision) return
      if (error) {root.message=error;return}
      root.items = data.items || []
      root.transfers = data.transfers || []
      if (sync) root.syncNext()
    })
  }
  function syncNext() {
    if (!account || busy || service.playing || service.serverBusy || service.backendActionPending
        || service.playbackSyncPending || service.playbackRecoveryCount || service.playbackSyncError
        || items.some(i=>i.syncing)) return
    var next = items.find(i=>i.pending && !i.conflict && (!attempted[i.id] || Date.now()-attempted[i.id]>=55000))
    if (next) act("sync",next)
  }
  function act(action,item) {
    if (busy || !account || service.serverBusy) return
    busy = true
    message = ""
    var token = generation
    if (action === "sync") attempted[item.id] = Date.now()
    service.call("offline",{action:action,itemId:item.id,title:item.title,subtitleIndex:service.selectedSubtitle,
                            confirmed:["remove","keepLocal","keepServer"].includes(action)},function(_,error) {
      if (token !== root.generation) return
      root.busy = false
      if (error) root.message = error
      root.refresh(false)
    })
  }
  function changed(event) {
    if (!account || event.server !== service.server || event.user !== service.userId) return
    message = event.error || event.message || ""
    if (event.action === "download" && !service.playing) service.notice = message
    if (!event.error && event.action !== "download" && service.windowOpen && !service.playing)
      service.refreshPlaybackData(event.itemId)
    refresh(true)
  }
  Timer { interval:1000; repeat:true; running:root.transfers.length>0 && root.service.windowOpen; onTriggered:root.refresh(false) }
  Timer { interval:60000; repeat:true; running:!!root.account && root.pending && !root.service.playing; onTriggered:root.refresh(true) }
  Connections {
    target:root.service
    function onWindowOpenChanged() {
      if (root.service.windowOpen) {
        root.attempted = {}
        root.refresh(true)
      }
    }
  }
}
