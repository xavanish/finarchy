import QtQuick

// Keep SyncPlay group identity separate from the per-item playback journal.
Item {
  id: root
  required property var service
  property int epoch: 0
  property bool active: false
  property bool listing: false
  property var groups: []
  property string groupId: ""
  property string groupName: ""
  property string playlist: ""
  property string expectedGroup: ""
  property string status: ""
  property string error: ""
  property var members: []
  property var hostItem: null
  property double offset: 0
  property var command: null
  property double emitted: 0
  readonly property string account: service && service.configured
    ? JSON.stringify([service.server,service.userId,service.temporaryConnectionId,service._syncScope]) : ""
  readonly property bool allowed: !!account && service.windowOpen && !service.serverBusy
    && !service.playing && !service.playbackSyncPending && !service.playbackRecoveryCount
    && !service.playbackSyncError && !service.backendActionPending && !service.transitioningNext
  signal show(var item)
  signal instruction()
  onAccountChanged: {
    if (active) leave()
    epoch++
    groups = []
    listing = false
    error = ""
  }
  function key(id) { return String(id || "").replace(/-/g,"").toLowerCase() }
  function timestamp(value) {
    // .NET timestamps can carry seven fractional digits.
    return Date.parse(String(value || "").replace(/(\.\d{3})\d+/, "$1"))
  }
  function now() { return Date.now() + offset }
  function list() {
    if (active || !allowed) return
    var token = ++epoch
    listing = true
    groups = []
    error = ""
    service.call("syncplay",{action:"list",epoch:token},function(result,problem) {
      if (root.epoch !== token) return
      root.listing = false
      root.error = problem || ""
      root.groups = result && Array.isArray(result.groups) ? result.groups.slice(0,100) : []
    })
  }
  function start(item, name, group) {
    if (active || !allowed) return
    epoch++
    active = true
    listing = false
    error = ""
    status = qsTr("Connecting…")
    hostItem = item
    expectedGroup = key(group)
    deadline.restart()
    send(item ? "create" : "join", {name:name,group:group})
  }
  function send(action, args) {
    if (!active) return
    var token = epoch
    service.call("syncplay",Object.assign({action:action,epoch:token},args || {}),function(_,problem) {
      if (problem && root.active && root.epoch === token) root.fail(problem)
    })
  }
  function leave() {
    if (!active) return
    active = false
    deadline.stop()
    service.call("syncplay",{action:"leave",epoch:epoch})
    groupId = groupName = playlist = expectedGroup = status = ""
    command = hostItem = null
    emitted = offset = 0
    groups = members = []
  }
  function fail(problem) {
    if (!active) return
    error = problem
    if (problem) service.notice = problem
    service.stop()
  }
  function queue(data) {
    var entry = (data.Playlist || [])[data.PlayingItemIndex]
    if (!entry) return
    var id = key(entry.ItemId), next = key(entry.PlaylistItemId)
    if (!/^[\da-f]{32}$/.test(id) || !/^[\da-f]{32}$/.test(next)) {
      fail(qsTr("Invalid SyncPlay queue."))
      return
    }
    if (playlist === next) return
    if (playlist || (hostItem && key(hostItem.id) !== id)) {
      fail(qsTr("The group changed titles. Join again to watch the new title."))
      return
    }
    var position = Math.round(Number(data.StartPositionTicks || 0)/10000)
    if (!allowed || !Number.isSafeInteger(position) || position < 0) {
      fail(qsTr("Cannot start group playback. Check your saved progress."))
      return
    }
    playlist = next
    status = qsTr("Preparing video…")
    deadline.restart()
    service.play({id:id,title:hostItem ? hostItem.title : ""},true,
                 {quality:"direct",startPaused:true,together:true,positionMs:position})
  }
  function receive(event) {
    if (event.epoch !== epoch) return
    if (event.event === "closed") {
      if (active) fail(event.error || qsTr("Watch Together ended."))
      else if (event.error) service.notice = event.error
      return
    }
    if (!active) return
    if (event.event === "clock") {
      var delta = (timestamp(event.in)-event.sent + timestamp(event.out)-event.received)/2
      if (Number.isFinite(delta)) offset = Math.round(delta)
      return
    }
    var msg = event.data || {}, data = msg.Data || {}, group = key(msg.GroupId)
    if (groupId && group && group !== groupId && msg.Type !== "NotInGroup") return
    if (event.event === "SyncPlayCommand") {
      if (!groupId || group !== groupId || !playlist) return
      var entry = key(msg.PlaylistItemId)
      if (entry !== playlist && !(msg.Command === "Stop" && /^0*$/.test(entry))) return
      var stamp = timestamp(msg.EmittedAt), when = timestamp(msg.When)
      if (!Number.isFinite(when) || !Number.isFinite(stamp) || stamp < emitted) return
      var position = Math.round(Number(msg.PositionTicks || 0)/10000)
      if (!Number.isSafeInteger(position) || position < 0 || when > now()+30000) return
      if (!["Pause","Seek","Unpause","Stop"].includes(msg.Command)) return
      emitted = stamp
      command = {type:msg.Command,when:when,position:position}
      instruction()
      return
    }
    if (event.event !== "SyncPlayGroupUpdate") return
    switch (msg.Type) {
    case "GroupJoined":
      if (groupId || !group || (expectedGroup && group !== expectedGroup)) return
      groupId = group
      groupName = String(data.GroupName || "SyncPlay").slice(0,64)
      members = Array.isArray(data.Participants) ? data.Participants : []
      status = qsTr("Waiting for a title…")
      if (hostItem) send("queue",{item:hostItem.id,positionMs:0})
      else deadline.stop()
      break
    case "UserJoined": members = members.concat(String(data)); break
    case "UserLeft":
      var i = members.indexOf(String(data))
      if (i >= 0) members = members.slice(0,i).concat(members.slice(i+1))
      break
    case "PlayQueue": if (groupId && group === groupId) queue(data); break
    case "StateUpdate": if (groupId) status = String(data.State || ""); break
    case "GroupLeft": case "NotInGroup": case "GroupDoesNotExist":
    case "LibraryAccessDenied": case "JoinGroupDenied": case "CreateGroupDenied": case "SyncPlayIsDisabled":
      fail(qsTr("Jellyfin ended Watch Together: %1").arg(msg.Type))
    }
  }
  function report(buffering, position, playing) {
    deadline.stop()
    send(buffering ? "buffer" : "ready",{when:new Date(now()).toISOString(),playlist:playlist,
          positionMs:Math.round(position),playing:playing})
  }
  Timer { id:deadline; interval:30000; onTriggered:root.fail(qsTr("Timed out preparing Watch Together.")) }
}
