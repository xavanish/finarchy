import QtQuick

// One search at a time on the existing authenticated helper. Keep its catalog,
// request review and alerts separate from the main window's search results.
QtObject {
  id: lookup
  required property var panel
  readonly property var service: panel.service
  readonly property string term: service && service.searchOpen ? service.searchQuery : ""
  property bool included: false
  property string signingInFor: ""
  property string error: ""
  property string requested: ""
  property bool finished: false
  property var rows: []
  property bool more: false
  property int revision: 0
  property int sentRevision: -1
  readonly property bool loading: included && !!term && (requested !== term || !finished)
  readonly property bool ready: included && !!term && requested === term && finished && !error
  readonly property bool canSend: loading && !panel.busy && !panel.visible && !!panel.user
                                  && !service.serverBusy && service.windowOpen && !service.playing

  // Jellyfin temporarily clears its search while changing filters. Compare
  // after navigation settles so this never resends a query on sort or paging.
  onTermChanged: Qt.callLater(sync)
  onCanSendChanged: if (canSend) Qt.callLater(sync)
  function sync() {
    if (requested && requested !== term) clearResults()
    if (!canSend || sentRevision === revision) return
    sentRevision = revision
    requested = term
    panel.send({op:"titleSearch", query:term})
  }
  function clearResults() {
    ++revision
    rows = []
    more = false
    requested = error = ""
    finished = false
  }
  function reset() {
    included = false
    signingInFor = ""
    clearResults()
  }
  function toggle() {
    if (included) {
      reset()
    } else if (term && !service.serverBusy) {
      error = ""
      if (panel.user) {
        included = true
        refresh()
      } else {
        signingInFor = term
        panel.open()
      }
    }
  }
  function refresh() {
    clearResults()
    Qt.callLater(sync)
  }
  function receive(response) {
    if (sentRevision !== revision || !included || !term || requested !== term) return
    rows = response.rows || []
    more = !!response.more
    error = response.error || ""
    finished = true
  }
}
