import QtQuick

// Keep request notifications in this account's live Seerr session. Only the
// existing helper talks to Seerr, serially with catalog reads and approvals.
Timer {
  id: tracker
  required property var panel
  readonly property SeerrDesktop desktop: SeerrDesktop { tracker: tracker }
  property var unread: []
  property string notice: ""
  property string error: ""
  property string checked: ""
  readonly property bool monitoring: panel.visible && ["mine","track"].includes(panel.mode)
  running: panel.alerts && !!panel.user && !!panel.service && !!panel.account
           && (panel.service.windowOpen || (desktop.enabled && desktop.background))
           && !panel.service.serverBusy && !panel.service.backendActionPending && !panel.service.backendStopped
           && !panel.service.playing && !panel.service.transitioningNext && !panel.service.advancedOpening && !panel.review
  interval: monitoring ? 30000 : 120000
  repeat: true
  onTriggered: poll()

  function poll(baseline) {
    if (!running || panel.busy || panel.review || panel.service.playing) return
    panel.send({op:"updates", baseline:!!baseline})
  }
  function clearNotice() {
    if (notice && panel.service && panel.service.notice === notice) panel.service.notice = ""
    if (notice && panel.message === notice) panel.message = ""
    notice = ""
  }
  function reset() {
    desktop.reset()
    clearNotice()
    unread = []
    checked = error = ""
  }
  function markRead(rid) {
    if (!rid || desktop.sender?.entry.rid === rid) desktop.cancel()
    unread = rid ? unread.filter(item => item.rid !== rid) : []
    clearNotice()
  }
  function receive(response) {
    error = ""
    checked = Qt.formatTime(new Date(), "hh:mm:ss")
    if (["mine","track"].includes(panel.mode)) panel.updateProgress(response.snapshots)
    // Keep an unread download's percentage current without creating a new
    // notification or changing the time at which it first appeared.
    var changedProgress = false
    var current = unread.map(item => {
      var update = response.snapshots.find(s => s.rid === item.rid && s.kind === item.kind && s.mid === item.mid)
      if (!update || (update.status === item.status && update.percent === item.percent)) return item
      changedProgress = true
      return Object.assign({}, item, update)
    })
    if (!response.changes.length) {
      if (changedProgress) unread = current
      return
    }
    var changed = response.changes.map(item => Object.assign({seerr:true, added:checked}, item))
    var ids = new Set(changed.map(item => item.rid))
    unread = changed.concat(current.filter(item => !ids.has(item.rid))).slice(0,50)
    desktop.deliver(changed)
    var first = changed[0]
    clearNotice()
    notice = qsTr("Seerr · %1: %2").arg(first.status).arg(first.title)
           + (changed.length > 1 ? qsTr(" (+%1 more)").arg(changed.length-1) : "")
    if (!panel.service.windowOpen || panel.service.playing) return
    if (panel.visible && !panel.message) panel.message = notice
    if (!panel.service.notice) panel.service.notice = notice
  }
}
