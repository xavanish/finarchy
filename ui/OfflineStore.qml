import QtQuick

Item {
  id: root
  required property var service
  property var items: []
  property var transfers: []
  property var freeBytes: null
  property var waiting: []
  property var failures: []
  property var current: null
  property bool paused: false
  readonly property bool queueBusy: !!current || waiting.length>0 || transfers.length>0
  readonly property int slots:Math.max(0,24-waiting.length-failures.length-(current?1:0))
  property string message: ""
  property bool busy: false
  property int generation: 0
  property int revision: 0
  property bool listing:false
  property bool syncRequested:false
  property bool polling: false
  property var attempted: ({})
  readonly property string account: service && service.configured && !service.temporaryConnectionId && service.userId
    ? JSON.stringify([service.server,service.userId]) : ""
  readonly property bool pending: items.some(item => item.pending && !item.conflict)
  signal show()
  function refreshOnShow() { if(!listing)refresh(false) }
  onAccountChanged: {
    generation++
    listing=false
    syncRequested=false
    polling = false
    items = []
    transfers = []
    waiting = []
    failures = []
    current = null
    paused = false
    freeBytes = null
    attempted = {}
    message = ""
    busy = false
    if (account && service.backendEnabled) Qt.callLater(bootstrap)
  }
  function bootstrap() { refresh(true) }
  function canonical(id) { return String(id || "").replace(/-/g,"").toLowerCase() }
  // Keep the large saved catalog independent of the one-second transfer updates.
  readonly property var savedIds:new Set(items.map(item=>canonical(item.id)))
  readonly property var jobIds:{
    const ids=new Set()
    if(current)ids.add(canonical(current.id))
    for(const rows of [transfers,waiting,failures])for(const row of rows)ids.add(canonical(row.id))
    return ids
  }
  function contains(id) {
    const key=canonical(id)
    return savedIds.has(key) || jobIds.has(key)
  }
  function candidates(season) {
    if(!account || !season?.id || season.type!=="Season")return []
    const seen=new Set()
    return (season.children || []).filter(item=>{
      const key=canonical(item.id)
      if(item.type!=="Episode" || item.offlineSeason!==season.id || !key || seen.has(key) || savedIds.has(key) || jobIds.has(key))return false
      seen.add(key)
      return true
    }).sort((a,b)=>(a.offlineNumber ?? Infinity)-(b.offlineNumber ?? Infinity))
  }
  function enqueueEpisodes(owner,seasonId,ids) {
    if(!account || owner!==account || !seasonId || service.detail?.id!==seasonId ||
       service.detailLoading || service.playing || service.serverBusy || service.backendActionPending ||
       !ids.length || ids.length>slots)return false
    const rows=candidates(service.detail).filter(item=>ids.includes(item.id))
    if(rows.length!==ids.length)return false
    // Let the helper choose each original edition's own preferred subtitle.
    waiting=waiting.concat(rows.map(item=>({id:item.id,title:String(item.title || item.name || "").slice(0,240),
      expectedSeason:seasonId,queued:true})))
    message=""
    refresh(false)
    return true
  }
  function enqueue(item) {
    if (!account || !item || !item.id || contains(item.id)) return
    if (!slots) {
      message = qsTr("Queue full. Remove a waiting or failed download first.")
      return
    }
    // Keep only the selected track and display metadata, never a media URL.
    waiting = waiting.concat([{id:item.id,title:String(item.title || "").slice(0,240),
                               subtitleIndex:service.selectedSubtitle,queued:true}])
    message = ""
    refresh(false)
  }
  function moveNext(id) {
    const row = waiting.find(i=>i.id===id)
    if (row) waiting = [row].concat(waiting.filter(i=>i.id!==id))
  }
  function dismiss(id) {
    waiting = waiting.filter(i=>i.id!==id)
    failures = failures.filter(i=>i.id!==id)
    if (!waiting.length) paused = false
  }
  function retry(id) {
    const row = failures.find(i=>i.id===id)
    if (!row) return
    failures = failures.filter(i=>i.id!==id)
    waiting = waiting.concat([Object.assign({},row,{failure:"",queued:true})])
    refresh(false)
  }
  function finish(id,error) {
    if (current?.id!==id) return
    if (error && error!=="Download cancelled.")
      failures = failures.concat([Object.assign({},current,{queued:false,failure:error})])
    current = null
  }
  // Dispatch only after a fresh list. A completion notification can arrive
  // before the reply to the request that started the worker.
  function advance() {
    if (!account || paused || !waiting.length || current || transfers.length || busy ||
        service.serverBusy || service.backendActionPending || service.playing) return
    const job = waiting[0], token = generation
    current = job
    waiting = waiting.slice(1)
    busy = true
    const params={action:"download",itemId:job.id,title:job.title,
                  expectedServer:service.server,expectedUser:service.userId}
    if(job.expectedSeason)params.expectedSeason=job.expectedSeason
    else params.subtitleIndex=job.subtitleIndex
    service.call("offline",params,
      function(_,error) {
        if (token!==root.generation) return
        root.busy = false
        if (error) { root.finish(job.id,error); root.message=error }
        root.refresh(false)
      })
  }
  onPausedChanged: if (!paused && waiting.length) refresh(false)
  function refresh(sync) {
    if (!account || !service.backendEnabled) return
    listing=true
    if(sync)syncRequested=true
    var token = generation, request = ++revision
    service.call("offline",{action:"list"},function(data,error) {
      if (token !== root.generation || request !== root.revision) return
      root.listing=false
      if (error) {root.message=error;return}
      root.items = data.items || []
      root.transfers = data.transfers || []
      root.freeBytes = data.freeBytes ?? null
      const saved=root.savedIds
      root.waiting = root.waiting.filter(job=>!saved.has(root.canonical(job.id)))
      root.failures = root.failures.filter(job=>!saved.has(root.canonical(job.id)))
      root.advance()
      if(root.syncRequested && !root.busy) {
        root.syncRequested=false
        root.syncNext()
      }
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
    if (action==="download") { enqueue(item); return }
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
    if (event.action === "download") {
      finish(event.itemId,event.error)
      if (!service.playing) service.notice = message
    }
    if (!event.error && event.action !== "download" && service.windowOpen && !service.playing)
      service.refreshPlaybackData(event.itemId)
    refresh(true)
  }
  function pollTransfers() {
    if (polling || !account || !service.backendEnabled || !transfers.length || !service.windowOpen) return
    const token=generation, snapshot=revision
    polling=true
    service.call("offline",{action:"transfers"},function(data,error) {
      if (token!==root.generation) return
      root.polling=false
      if (snapshot!==root.revision || !root.service.windowOpen) return
      if (error) { root.message=error; return }
      if (!data.transfers?.length) { root.refresh(false); return }
      root.transfers=data.transfers
      root.freeBytes=data.freeBytes ?? null
    })
  }
  Timer { interval:1000; repeat:true; running:root.transfers.length>0 && root.service.windowOpen; onTriggered:root.pollTransfers() }
  Timer { interval:60000; repeat:true; running:!!root.account && root.pending && !root.service.playing; onTriggered:root.refresh(true) }
  Connections {
    target:root.service
    function onPlayingChanged() { if (!root.service.playing && root.waiting.length) root.refresh(false) }
    function onServerBusyChanged() { if (!root.service.serverBusy && root.waiting.length) root.refresh(false) }
    function onBackendActionPendingChanged() { if (!root.service.backendActionPending && root.waiting.length) root.refresh(false) }
    function onWindowOpenChanged() {
      if (root.service.windowOpen) {
        root.attempted = {}
        root.refresh(true)
      }
    }
  }
}
