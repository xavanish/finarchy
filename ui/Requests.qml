import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import Quickshell.Io
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  objectName: "finarchyRequests"
  required property var service
  anchors.centerIn: parent
  readonly property bool browsing: !!user && !review
  width: browsing ? parent.width : Math.min(Style.space(870), parent.width - Style.space(24))
  height: browsing ? parent.height : Math.min(Style.space(740), parent.height - Style.space(24))
  padding: Style.space(browsing && width < Style.space(650) ? 12 : 20)
  modal: true
  focus: true
  background: Rectangle {
    color: Commons.Color.background
    radius: root.browsing ? 0 : Style.space(12)
    border.width: root.browsing ? 0 : 1
    border.color: Commons.Color.popups.border
  }
  property string user: ""
  property bool manager: false
  property string mode: "discover"
  property int page: 1
  property bool more: false
  property var rows: []
  property var shelves: []
  property int matchRevision: 0
  property bool matching: false
  property bool artwork: true
  readonly property SeerrSearch mainSearch: SeerrSearch { panel: root }
  property bool fromSearch: false
  property bool discardReply: false
  property string message: ""
  readonly property SeerrTracking tracking: SeerrTracking { panel:root }
  property var tracked: null
  property string operation: ""
  property var review: null
  property var seasons: "all"
  property bool local: false
  property string savedAddress: ""
  property bool allowLocal: true
  property bool allowJellyfin: true
  property string connectionInfo: ""
  property string sessionWarning: ""
  property bool storageReady: false
  readonly property string scope: service && !service.temporaryConnectionId ? service.seerrScope || "" : ""
  property bool alerts: false
  property bool optionsOpen: false
  property bool customize: false
  property bool listsPersistent: false
  property var personal: ({watchlist:[],favorites:[],feeds:[]})
  function saved(list, card) {
    return personal[list].some(pair => pair[0] === card.kind && pair[1] === card.mid)
  }
  function toggleTitle(list, card) {
    if (!busy && browsing) send({op:"personal",list:list,kind:card.kind,mid:card.mid})
  }
  property string query: ""
  readonly property bool busy: operation !== "" || matching
  readonly property bool writing: ["request","approve","decline"].includes(operation)
  readonly property string account: service && service.configured
    ? JSON.stringify([service.server,service.userId,service.temporaryConnectionId,service._syncScope,scope]) : ""

  onAccountChanged: if (client.active || visible || mainSearch.included || mainSearch.error) { disconnectSession(); close() }
  onAboutToShow: if (!client.active && account) {
    login.text = service.userName || ""
    operation = "profile"
    deadline.restart()
    client.active = true
  }
  // Signing in through main search skips discovery. Load it on the next
  // Home → Requests visit, after any in-flight search or alert has finished.
  property bool discoverOnOpen: false
  onOpened: {
    discoverOnOpen = !!user && mode === "discover" && !shelves.length && (operation !== "browse" || discardReply)
    loadDiscovery()
  }
  onBusyChanged: if (!busy && discoverOnOpen) Qt.callLater(loadDiscovery)
  function loadDiscovery() {
    if (!discoverOnOpen || !visible || !user || busy || service.serverBusy) return
    discoverOnOpen = false
    browse("discover")
  }
  onClosed: {
    customize = false
    optionsOpen = false
    cancelMatch()
    discoverOnOpen = false
    if (operation === "select") discardReply = true
    if (fromSearch && mode === "search") {
      if (operation === "browse") discardReply = true
      search.clear()
      query = ""
      mode = "discover"
      more = false
      page = 1
      rows = []
      catalog.reset()
    }
    fromSearch = false
    mainSearch.signingInFor = ""
    password.clear()
    if (!writing) review = null
  }
  function clearSession() {
    customize = false
    personal = {watchlist:[],favorites:[],feeds:[]}
    listsPersistent = false
    optionsOpen = false
    discardReply = false
    deadline.stop()
    mainSearch.reset()
    tracking.reset()
    tracked = null
    user = message = query = operation = ""
    sessionWarning = ""
    manager = alerts = more = false
    cancelMatch()
    mode = "discover"
    page = 1
    rows = []
    shelves = []
    catalog.reset()
    review = null
    password.clear()
    search.clear()
  }
  function disconnectSession() {
    client.active = false
    clearSession()
    storageReady = false
    artwork = true
    savedAddress = ""
    local = false
    login.clear()
    address.clear()
    resetProbe()
  }
  function resetProbe() {
    connectionInfo = ""
    allowJellyfin = allowLocal = true
    password.clear()
    remember.checked = false
  }
  function chooseMethod(isLocal) {
    if (local === isLocal) return
    local = isLocal
    login.text = local ? "" : service.userName || ""
    password.clear()
  }
  function failed() {
    var uncertain = writing
    var searching = mainSearch.included
    disconnectSession()
    message = uncertain ? qsTr("Connection lost. Check request status before retrying.")
                         : qsTr("Seerr helper stopped. Check Python 3, then reopen Requests.")
    if (searching) mainSearch.error = message
  }
  function send(data) {
    if (busy || !account || service.serverBusy || !client.item) return
    operation = data.op
    deadline.restart()
    if (data.op !== "updates" && data.op !== "titleSearch") message = ""
    if (data.op === "login" || data.op === "restore") data.artwork = artwork
    if (data.op === "login") {
      data.address = address.text.trim()
      data.method = local ? "local" : "jellyfin"
      data.login = login.text.trim()
      data.password = password.text
      data.remember = storageReady && remember.checked && /^https:\/\//i.test(data.address)
      password.clear()
    }
    client.item.write(JSON.stringify(data) + "\n")
  }
  function browse(next, index) {
    if (busy || !user || service.serverBusy) return
    customize = false
    optionsOpen = false
    if (next === "track") {
      if (tracked) showUpdate(tracked)
      return
    }
    tracked = null
    catalog.reset()
    mode = next
    page = index || 1
    rows = []
    shelves = []
    more = false
    review = null
    send({op:"browse", mode:mode, page:page, query:query})
  }
  function showUpdate(item) {
    if (!item || busy || !user || review || service.serverBusy || service.playing) return
    customize = optionsOpen = false
    tracked = item
    mode = "track"
    page = 1
    more = false
    rows = []
    shelves = []
    catalog.reset()
    if (!visible) open()
    send({op:"track",rid:item.rid,kind:item.kind,mid:item.mid})
  }
  function updateProgress(snapshots) {
    var changed = false
    var updated = rows.map(card => {
      var state = snapshots.find(s => s.rid === card.rid && s.mid === card.mid && s.kind === card.kind)
      if (!state || (state.percent === card.percent && state.eta === card.eta
          && state.status === card.status && state.transfers === card.transfers)) return card
      changed = true
      return Object.assign({},card,state)
    })
    if (!changed) return
    rows = updated
    if (catalog.selected) catalog.selected = updated.find(card => card.rid === catalog.selected.rid) || null
  }
  function art(path, wide) {
    if (!artwork || typeof path !== "string"
        || !/^\/[A-Za-z0-9_-]{1,100}\.(jpg|png|webp)$/.test(path)) return ""
    return "https://image.tmdb.org/t/p/" + (wide ? "w1280" : "w342") + path
  }
  function showSearch(card) {
    if (busy || visible || !user || service.serverBusy || !mainSearch.ready) return
    // GridView exposes a modelData copy. Resolve the original from this query.
    var match = card && mainSearch.rows.find(row => row.kind === card.kind && row.mid === card.mid)
    if (card && !match) return
    fromSearch = true
    message = ""
    query = search.text = mainSearch.term
    mode = "search"
    page = 1
    shelves = []
    rows = mainSearch.rows
    more = mainSearch.more
    catalog.reset()
    open()
    if (match) catalog.selectCard(match)
  }
  function cancelMatch() {
    ++matchRevision
    matching = false
  }
  function playAvailable(card) {
    if (!card || !["Available","Partially available"].includes(card.status)
        || !visible || !browsing || busy || service.serverBusy || service.playing) return
    if (service.together.active) {
      message = qsTr("Leave Watch Together before playing a different title.")
      return
    }
    var revision = ++matchRevision, owner = account
    matching = true
    message = ""
    service.call("seerrMatch", {kind:card.kind,mid:card.mid,title:card.title,jellyfinId:card.jellyfinId || ""},
      function(item, error) {
        if (!root || revision !== root.matchRevision) return
        root.matching = false
        if (!root.visible || !root.browsing || owner !== root.account || root.service.serverBusy
            || root.service.playing || root.service.backendActionPending || root.service.together.active) return
        if (error || !item || !item.id || item.type !== (card.kind === "movie" ? "Movie" : "Series")) {
          root.message = error || qsTr("No matching title in this Jellyfin library.")
          return
        }
        root.close()
        root.service.play(item, false)
      })
  }
  function findTitles() {
    if (busy || !search.text.trim()) return
    query = search.text.trim()
    browse("search")
  }
  function receive(line) {
    deadline.stop()
    var response
    try { response = JSON.parse(line) } catch (_) { failed(); return }
    var action = operation, mutation = writing
    operation = ""
    if (discardReply) {
      discardReply = false
      // Session expiry still applies even when the originating view is gone.
      if (response.connected) return
    }
    if (action === "titleSearch") {
      if (!response.connected) {
        var reportExpiry = mainSearch.included
        clearSession()
        if (reportExpiry) mainSearch.error = response.error || qsTr("Sign in to Seerr again.")
      } else mainSearch.receive(response)
      return
    }
    if (!response.connected && (user || action === "forget")) clearSession()
    if (action === "updates" && response.connected) {
      if (response.error) tracking.error = response.error
      else tracking.receive(response)
      return
    }
    if (response.error) {
      if (mutation) review = null
      message = response.error + (mutation ? qsTr(" Check status before trying again.") : "")
      return
    }
    if (action === "profile") {
      storageReady = !!scope
      artwork = response.profile.artwork
      address.text = response.profile.address
      savedAddress = response.profile.saved ? address.text : ""
      chooseMethod(response.profile.method === "local")
    } else if (action === "probe") {
      address.text = response.address
      allowLocal = response.local
      allowJellyfin = response.jellyfin
      if (!allowLocal || !allowJellyfin) chooseMethod(allowLocal)
      connectionInfo = allowLocal && allowJellyfin ? qsTr("Server reachable · Jellyfin and Seerr local sign-in available")
                     : allowLocal ? qsTr("Server reachable · Seerr local sign-in only") : qsTr("Server reachable · Jellyfin sign-in only")
    } else if (action === "forget") {
      savedAddress = ""
      remember.checked = false
      message = qsTr("Disconnected. No saved Seerr session.")
    } else if (action === "login" || action === "restore") {
      password.clear()
      address.text = response.address
      savedAddress = response.savedAddress
      sessionWarning = response.warning || ""
      user = response.name
      personal = response.personal
      listsPersistent = response.listsPersistent
      manager = response.manager
      if (visible && mainSearch.signingInFor && mainSearch.signingInFor === mainSearch.term) {
        mainSearch.included = true
        mainSearch.refresh()
        close()
      } else if (visible) browse("discover")
    } else if (action === "personal") {
      personal = response.personal
      if (response.changed === "feeds") {
        browse("discover")
      } else if (mode === response.changed) {
        browse(mode, rows.length === 1 && page > 1 ? page-1 : page)
      }
    } else if (action === "browse" || action === "track") {
      if (response.partial) message = qsTr("Some titles could not load. Refresh to try again.")
      shelves = response.shelves || []
      rows = response.rows || []
      more = !!response.more
      catalog.reset()
      if (action === "track" && tracked && visible) tracking.markRead(tracked.rid)
    } else if (action === "select") {
      seasons = "all"
      if (visible) review = Object.assign({action:"request"},response)
    } else if (mutation) {
      if (mainSearch.included) mainSearch.refresh()
      browse(action === "request" ? "mine" : "queue")
      message = response.message
    }
  }
  // Destroy the process (including cookies) when the selected account changes.
  Loader {
    id: client
    active: false
    sourceComponent: Process {
      id: worker
      command: ["/usr/bin/python3","-I", root.service.pluginDir + "/scripts/seerr.py"]
      running: true
      stdinEnabled: true
      onStarted: {
        if (client.item !== worker || root.operation !== "profile") return
        write(JSON.stringify({op:"profile",scope:root.scope}) + "\n")
      }
      stdout: SplitParser { onRead: line => { if (client.active && client.item === worker) root.receive(line) } }
      onExited: if (client.active && client.item === worker) root.failed()
    }
  }
  Timer { id: deadline; interval: 30000; onTriggered: root.failed() }
  component Action: Button {
    bordered: true
    focusable: true
    enabled: !root.busy
  }
  contentItem: ColumnLayout {
    spacing: Style.space(root.browsing ? 8 : 12)
    Keys.onEscapePressed: event => {
      if (root.review && !root.writing) root.review = null
      else if (root.browsing && catalog.selected && !root.busy) catalog.back()
      else root.close()
    }
    RowLayout {
      DetailText {
        text: root.browsing ? qsTr("Seerr") : qsTr("Requests · Seerr")
        font.bold: true
        font.pixelSize: Style.space(21)
        Layout.fillWidth: true
        elide: Text.ElideRight
        maximumLineCount: 1
      }
      DetailText {
        visible: root.browsing && root.width >= Style.space(720)
        text: root.user
        Layout.maximumWidth: root.width * 0.25
        elide: Text.ElideRight
        maximumLineCount: 1
        color: Commons.Color.muted
      }
      Action {
        objectName:"seerrAlerts"
        visible: root.browsing
        text:root.alerts ? qsTr("Alerts: On") : qsTr("Alerts: Off")
        tooltipText:qsTr("Watch my 50 recent requests. Use Alert settings for desktop notifications.")
        onClicked:{
          root.alerts=!root.alerts
          root.optionsOpen=false
          if (root.alerts) root.tracking.poll(true)
          else root.tracking.reset()
        }
      }
      Action {
        visible: !!root.user
        objectName: "seerrDisconnect"
        text: qsTr("Disconnect")
        tooltipText: qsTr("End this session and remove its saved login from the keyring")
        onClicked: root.send({op:"forget"})
      }
      Button {
        objectName: "seerrClose"
        text: !root.browsing ? qsTr("Close") : root.fromSearch ? qsTr("Results") : qsTr("Home")
        focusable:true
        onClicked: root.close()
      }
    }
    DetailText {
      Layout.fillWidth: true
      visible: !!text
      text: root.sessionWarning
    }
    DetailText {
      Layout.fillWidth: true
      visible: !!text
      color: Commons.Color.accent
      text: root.operation === "profile" ? qsTr("Loading preferences…")
          : root.matching ? qsTr("Checking your Jellyfin library…")
          : root.busy && root.operation !== "updates" ? qsTr("Contacting Seerr…") : root.message
    }
    Controls.ScrollView {
      visible: !root.user
      Layout.fillWidth: true
      Layout.fillHeight: true
      contentWidth: availableWidth
      Column {
        width: parent.width
        spacing: Style.space(14)
        enabled: !root.busy && client.active
        DetailText {
          width: parent.width
          visible: !!root.mainSearch.signingInFor
          text: qsTr("Signing in will send this search and subsequent main searches to Seerr until you turn off Include Seerr or close Finarchy.")
        }
        DetailText {
          width: parent.width
          text: qsTr("Seerr server")
          font.bold: true
        }
        DetailText {
          width: parent.width
          text: qsTr("Only sign in to a server you trust. Use its HTTPS address without /login or /api/v1.")
        }
        TextField {
          id: address
          objectName:"seerrAddress"
          width:parent.width
          placeholderText:"https://seerr.example.org"
          maximumLength:512
          onTextEdited: { root.resetProbe(); root.message = "" }
          onAccepted: if (probe.enabled) probe.clicked()
        }
        Toggle {
          width: parent.width
          label: qsTr("Show posters and backdrops")
          description: qsTr("Load artwork directly from image.tmdb.org when browsing Seerr.")
          checked: root.artwork
          onClicked: root.artwork = !root.artwork
        }
        Flow {
          width: parent.width
          spacing: Style.space(8)
          Action {
            id: probe
            objectName:"seerrProbe"
            enabled: !root.busy && !!address.text.trim()
            text: qsTr("Test connection")
            onClicked: { root.connectionInfo = ""; root.send({op:"probe",address:address.text.trim()}) }
          }
          Action {
            objectName:"seerrRestore"
            visible: !!root.savedAddress && address.text.trim() === root.savedAddress
            text: qsTr("Use saved session")
            onClicked: { password.clear(); root.send({op:"restore"}) }
          }
          Action {
            visible: !!root.savedAddress
            text: qsTr("Forget saved session")
            onClicked: root.send({op:"forget"})
          }
        }
        DetailText { width:parent.width; visible:!!text; color:Commons.Color.accent; text:root.connectionInfo }
        DetailText { text: qsTr("Sign in with"); font.bold:true }
        Row {
          spacing: Style.space(8)
          Action {
            objectName:"seerrJellyfin"
            enabled: root.allowJellyfin
            opacity: enabled ? 1 : 0.45
            text: (root.local ? "" : "✓ ") + qsTr("Jellyfin")
            onClicked: root.chooseMethod(false)
          }
          Action {
            objectName:"seerrLocal"
            enabled: root.allowLocal
            opacity: enabled ? 1 : 0.45
            text: (root.local ? "✓ " : "") + qsTr("Seerr local")
            onClicked: root.chooseMethod(true)
          }
        }
        TextField { id:login; objectName:"seerrLogin"; width:parent.width; placeholderText:root.local ? qsTr("Seerr email") : qsTr("Jellyfin username"); maximumLength:254 }
        PasswordField { id:password; objectName:"seerrPassword"; width:parent.width; placeholderText:qsTr("Password"); maximumLength:512; onAccepted: if (signIn.enabled) signIn.clicked() }
        Toggle {
          id: remember
          objectName:"seerrRemember"
          width: parent.width
          visible: root.storageReady
          enabled: /^https:\/\//i.test(address.text.trim())
          opacity: enabled ? 1 : 0.65
          label: qsTr("Remember me")
          description: qsTr("Save the HTTPS session in your desktop keyring.")
          onClicked: checked = !checked
        }
        DetailText {
          width: parent.width
          text: root.storageReady
              ? qsTr("Finarchy remembers this address after sign-in. Your password is never saved.")
              : qsTr("This connection is temporary. Finarchy won’t save the address or session.")
        }
        Action {
          id: signIn
          objectName: "seerrConnect"
          enabled: !root.busy && !!address.text.trim() && !!login.text.trim() && !!password.text
          text: qsTr("Sign in to Seerr")
          onClicked: root.send({op:"login"})
        }
      }
    }
    ColumnLayout {
      visible: root.browsing
      Layout.fillWidth: true
      Layout.fillHeight: true
      Layout.minimumHeight: 0
      spacing: Style.space(8)
      RowLayout {
        TextField {
          id:search
          objectName:"seerrSearch"
          Layout.fillWidth:true
          maximumLength:200
          placeholderText:qsTr("Search movies and series…")
          onAccepted: root.findTitles()
        }
        Action { text:qsTr("Search"); onClicked:root.findTitles() }
        Action { text:qsTr("Refresh"); onClicked:root.browse(root.mode,root.page) }
      }
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(6)
        Repeater {
          model: [{key:"discover",label:qsTr("Discover")},{key:"mine",label:qsTr("My requests")},
            {key:"watchlist",label:qsTr("Watchlist")},{key:"favorites",label:qsTr("Favorites")},
            {key:"picks",label:qsTr("For you")},{key:"calendar",label:qsTr("Calendar")},
            {key:"queue",label:qsTr("Pending approvals")}]
          Action {
            required property var modelData
            objectName:"seerrBrowse_"+modelData.key
            visible: modelData.key !== "queue" || root.manager
            text: modelData.label
            background: root.mode === modelData.key ? Commons.Color.accent : Commons.Color.settings.surface
            foreground: root.mode === modelData.key ? Commons.Color.settings.actionText : Commons.Color.foreground
            onClicked: root.browse(modelData.key)
          }
        }
        Action {
          objectName:"seerrCustomize"
          text:root.customize ? qsTr("Cancel") : qsTr("Customize")
          onClicked:{
            root.optionsOpen=false
            if (!root.customize) editor.draft=root.personal.feeds.slice()
            root.customize=!root.customize
          }
        }
        Action {
          objectName:"seerrAlertSettings"
          visible:root.alerts
          text:root.optionsOpen ? qsTr("Done") : qsTr("Alert settings")
          onClicked:{root.customize=false;root.optionsOpen = !root.optionsOpen}
        }
      }
      Controls.ScrollView {
        visible: root.optionsOpen
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
        clip: true
        contentWidth: availableWidth
        Column {
          width: parent.width
          spacing: Style.space(12)
          readonly property var desktop: root.tracking.desktop
          DetailText {
            width: parent.width
            text: qsTr("These settings last for this Seerr session. Desktop alerts never include titles or account names.")
          }
          Toggle {
            objectName:"seerrDesktop"
            width:parent.width
            label:qsTr("Desktop notifications")
            description:qsTr("Click a notification to open the request. Alerts pause during playback.")
            checked:parent.desktop.enabled
            onClicked:parent.desktop.enabled = !checked
          }
          Toggle {
            objectName:"seerrPrivate"
            visible:parent.desktop.enabled
            width:parent.width
            label:qsTr("Hide request status")
            description:qsTr("Show only a generic message, even on a shared screen.")
            checked:parent.desktop.privateMode
            onClicked:parent.desktop.privateMode = !checked
          }
          Toggle {
            objectName:"seerrAvailableOnly"
            visible:parent.desktop.enabled
            width:parent.width
            label:qsTr("Only when available")
            description:qsTr("Keep other updates in the Finarchy bell.")
            checked:parent.desktop.availableOnly
            onClicked:parent.desktop.availableOnly = !checked
          }
          Toggle {
            objectName:"seerrBackground"
            visible:parent.desktop.enabled
            width:parent.width
            label:qsTr("Check while the window is closed")
            description:qsTr("Use this signed-in session every two minutes until you disconnect, exit Finarchy or restart the shell.")
            checked:parent.desktop.background
            onClicked:parent.desktop.background = !checked
          }
        }
      }
      DetailText {
        Layout.fillWidth:true
        visible:!!text
        text:root.tracking.desktop.error
        color:Commons.Color.urgent
      }
      SeerrRows {
        id: editor
        visible: root.customize
        panel: root
        catalogView: catalog
        Layout.fillWidth:true
        Layout.fillHeight:true
        Layout.minimumHeight:0
      }
      SeerrCatalog {
        id: catalog
        visible: !root.optionsOpen && !root.customize
        panel: root
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 0
      }
    }
    ColumnLayout {
      visible: !!root.review
      Layout.fillWidth:true
      Layout.fillHeight:true
      DetailText { Layout.fillWidth:true; font.bold:true; text:(root.review || {}).title || "" }
      DetailText {
        Layout.fillWidth:true
        text: !root.review ? "" : root.review.action === "request"
          ? qsTr("Submit as %1? Seerr may automatically approve this request.").arg(root.user)
          : [root.review.owner,"#"+root.review.rid,root.review.overview].filter(Boolean).join(" · ")
      }
      DetailText {
        Layout.fillWidth:true
        visible: !!root.review && root.review.action === "request" && root.review.kind === "tv"
        text: root.seasons === "all" ? qsTr("Request eligible seasons: %1").arg((root.review?.seasons || []).join(", "))
          : root.seasons.length ? qsTr("Selected seasons: %1").arg(root.seasons.join(", ")) : qsTr("Pick at least one season.")
      }
      Controls.ScrollView {
        Layout.fillWidth:true
        Layout.fillHeight:true
        contentWidth:availableWidth
        Flow {
          width:parent.width
          spacing:Style.space(8)
          visible:!!root.review && root.review.action==="request" && root.review.kind==="tv"
          Action { text:(root.seasons==="all" ? "✓ " : "")+qsTr("All eligible seasons"); onClicked:root.seasons="all" }
          Repeater {
            model:(root.review || {}).seasons || []
            Action {
              required property int modelData
              objectName:"seerrSeason"+modelData
              text:(root.seasons!=="all" && root.seasons.includes(modelData) ? "✓ " : "")+qsTr("Season %1").arg(modelData)
              onClicked:{
                var list=root.seasons==="all" ? [] : root.seasons.slice()
                root.seasons=list.includes(modelData) ? list.filter(n=>n!==modelData) : list.concat(modelData)
              }
            }
          }
        }
      }
      Row {
        spacing:Style.space(8)
        Action { text:qsTr("Cancel"); onClicked:root.review=null }
        Action {
          objectName:"seerrConfirm"
          enabled:!root.busy && !!root.review && (root.review.action!=="request" || root.review.kind!=="tv"
            || (root.review.seasons.length>0 && root.seasons.length>0))
          text:!root.review ? "" : root.review.action==="approve" ? qsTr("Confirm approval")
            : root.review.action==="decline" ? qsTr("Confirm decline") : qsTr("Submit request")
          onClicked:root.send({op:root.review.action,rid:root.review.rid,seasons:root.seasons})
        }
      }
    }
  }
}
