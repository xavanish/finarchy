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
  width: Math.min(Style.space(870), parent.width - Style.space(24))
  height: Math.min(Style.space(740), parent.height - Style.space(24))
  padding: Style.space(20)
  modal: true
  focus: true
  background: Rectangle {
    color: Commons.Color.background
    radius: Style.space(12)
    border.color: Commons.Color.popups.border
  }
  property string user: ""
  property bool manager: false
  property string mode: "trending"
  property int page: 1
  property bool more: false
  property var rows: []
  property string message: ""
  property string availabilityNotice: ""
  property string operation: ""
  property var review: null
  property var seasons: "all"
  property bool local: false
  property bool alerts: false
  property string query: ""
  readonly property bool busy: operation !== ""
  readonly property bool writing: ["request","approve","decline"].includes(operation)
  readonly property string account: service && service.configured
    ? JSON.stringify([service.server,service.userId,service.temporaryConnectionId,service._syncScope]) : ""

  onAccountChanged: if (client.active || visible) { disconnectSession(); close() }
  onClosed: {
    password.clear()
    if (!writing) review = null
  }
  function disconnectSession() {
    deadline.stop()
    if (availabilityNotice && service && service.notice === availabilityNotice) service.notice = ""
    availabilityNotice = ""
    client.active = false
    user = message = query = operation = ""
    manager = alerts = more = false
    mode = "trending"
    page = 1
    rows = []
    review = null
    password.clear()
    login.clear()
    address.clear()
    search.clear()
  }
  function failed() {
    var uncertain = writing
    disconnectSession()
    message = uncertain ? qsTr("Connection lost. Check request status before retrying.")
                        : qsTr("Seerr connection lost. Check Python 3 and sign in again.")
  }
  function send(data) {
    if (busy || !account || service.serverBusy) return
    operation = data.op
    deadline.restart()
    if (data.op !== "updates") message = ""
    if (data.op === "login") {
      client.active = true
      return
    }
    client.item.write(JSON.stringify(data) + "\n")
  }
  function browse(next, index) {
    if (busy) return
    mode = next
    page = index || 1
    rows = []
    more = false
    review = null
    send({op:"browse", mode:mode, page:page, query:query})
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
    if (!response.connected) disconnectSession()
    if (response.error) {
      if (mutation) review = null
      message = response.error + (mutation ? qsTr(" Check status before trying again.") : "")
      return
    }
    if (action === "login") {
      user = response.name
      manager = response.manager
      browse("trending")
    } else if (action === "browse") {
      rows = response.rows
      more = response.more
      results.positionViewAtBeginning()
    } else if (action === "select") {
      seasons = "all"
      if (visible) review = Object.assign({action:"request"},response)
    } else if (action === "updates") {
      if (response.available.length) {
        message = qsTr("Now available: %1").arg(response.available.join(", "))
        availabilityNotice = message
        service.notice = availabilityNotice
      }
    } else if (mutation) {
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
        if (client.item !== worker || root.operation !== "login") return
        write(JSON.stringify({op:"login",address:address.text.trim(),method:root.local ? "local" : "jellyfin",
                              login:login.text.trim(),password:password.text}) + "\n")
        password.clear()
      }
      stdout: SplitParser { onRead: line => { if (client.active && client.item === worker) root.receive(line) } }
      onExited: if (client.active && client.item === worker) root.failed()
    }
  }
  Timer { id: deadline; interval: 30000; onTriggered: root.failed() }
  Timer {
    running: root.alerts && !!root.user && root.service.windowOpen && !root.service.serverBusy
    interval: 120000
    repeat: true
    onTriggered: if (!root.busy && !root.review && !root.service.playing) root.send({op:"updates"})
  }
  component Action: Button {
    bordered: true
    enabled: !root.busy
  }
  contentItem: ColumnLayout {
    spacing: Style.space(12)
    RowLayout {
      DetailText { text: qsTr("Requests · Seerr"); font.bold: true; font.pixelSize: Style.space(21); Layout.fillWidth: true }
      Action { visible: !!root.user; text: qsTr("Disconnect"); onClicked: root.disconnectSession() }
      Button { text: qsTr("Close"); onClicked: root.close() }
    }
    DetailText {
      Layout.fillWidth: true
      visible: !!text
      color: Commons.Color.accent
      text: root.busy ? qsTr("Contacting Seerr…") : root.message
    }
    Controls.ScrollView {
      visible: !root.user
      Layout.fillWidth: true
      Layout.fillHeight: true
      contentWidth: availableWidth
      Column {
        width: parent.width
        spacing: Style.space(14)
        enabled: !root.busy
        DetailText {
          width: parent.width
          text: qsTr("Enter the address of your trusted Seerr server. Your sign-in details go to this address. Finarchy keeps the session in memory only.")
        }
        TextField { id: address; objectName:"seerrAddress"; width:parent.width; placeholderText:"https://seerr.example.org"; maximumLength:512 }
        Action { text: root.local ? qsTr("Account: Seerr local · Switch") : qsTr("Account: Jellyfin · Switch"); onClicked:{ root.local = !root.local; password.clear() } }
        TextField { id:login; objectName:"seerrLogin"; width:parent.width; placeholderText:root.local ? qsTr("Seerr email") : qsTr("Jellyfin username"); maximumLength:254 }
        PasswordField { id:password; objectName:"seerrPassword"; width:parent.width; placeholderText:qsTr("Password"); maximumLength:512; onAccepted: if (signIn.enabled) signIn.clicked() }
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
      visible: !!root.user && !root.review
      Layout.fillWidth: true
      Layout.fillHeight: true
      spacing: Style.space(10)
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
      }
      Flow {
        Layout.fillWidth: true
        spacing: Style.space(6)
        Repeater {
          model: [{key:"trending",label:qsTr("Trending")},{key:"movies",label:qsTr("Popular movies")},
            {key:"shows",label:qsTr("Popular TV")},{key:"upcoming",label:qsTr("Upcoming movies")},
            {key:"comingTV",label:qsTr("Upcoming TV")},{key:"mine",label:qsTr("My requests")},
            {key:"queue",label:qsTr("Pending approvals")}]
          Action {
            required property var modelData
            visible: modelData.key !== "queue" || root.manager
            text: (root.mode === modelData.key ? "• " : "") + modelData.label
            onClicked: root.browse(modelData.key)
          }
        }
      }
      ListView {
        id:results
        Layout.fillWidth:true
        Layout.fillHeight:true
        clip:true
        spacing:Style.space(8)
        model:root.rows
        Controls.ScrollBar.vertical: Controls.ScrollBar {}
        DetailText { anchors.centerIn:parent; visible: !root.busy && !results.count && !root.message; text:qsTr("No results") }
        delegate: Rectangle {
          required property var modelData
          width:results.width-Style.space(10)
          height:card.implicitHeight+Style.space(24)
          radius:Style.space(8)
          color:Qt.alpha(Commons.Color.foreground,0.06)
          Column {
            id:card
            anchors { left:parent.left; right:parent.right; top:parent.top; margins:Style.space(12) }
            spacing:Style.space(6)
            DetailText { width:parent.width; font.bold:true; text:modelData.title }
            DetailText {
              width:parent.width
              color:Commons.Color.accent
              text:[modelData.kind === "tv" ? qsTr("Series") : qsTr("Movie"),modelData.year,modelData.status,
                    modelData.rid ? "#"+modelData.rid : "",modelData.owner].filter(Boolean).join("  ·  ")
            }
            DetailText { visible:!!text; width:parent.width; text:modelData.overview || "" }
            Row {
              spacing:Style.space(8)
              Action {
                objectName:"seerrRequest"
                visible:!!modelData.canRequest
                text:qsTr("Request…")
                onClicked:root.send({op:"select",kind:modelData.kind,mid:modelData.mid})
              }
              Action { visible:!!modelData.canManage; text:qsTr("Approve…"); onClicked:root.review=Object.assign({action:"approve"},modelData) }
              Action { visible:!!modelData.canManage; text:qsTr("Decline…"); onClicked:root.review=Object.assign({action:"decline"},modelData) }
            }
          }
        }
      }
      RowLayout {
        Action { text:"‹"; enabled:!root.busy && root.page>1; onClicked:root.browse(root.mode,root.page-1) }
        DetailText { text:qsTr("Page %1").arg(root.page) }
        Action { text:"›"; enabled:!root.busy && root.more; onClicked:root.browse(root.mode,root.page+1) }
        Action { text:qsTr("Refresh"); onClicked:root.browse(root.mode,root.page) }
        DetailText { Layout.fillWidth:true; elide:Text.ElideRight; maximumLineCount:1; text:root.user }
        Action {
          text:root.alerts ? qsTr("Alerts: On") : qsTr("Alerts: Off")
          tooltipText:qsTr("Check my recent requests every two minutes while Finarchy is open")
          onClicked:{ root.alerts=!root.alerts; if (root.alerts) root.send({op:"updates"}) }
        }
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
        text: root.seasons === "all" ? qsTr("Request all seasons, or pick individual seasons below.")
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
          Action { text:(root.seasons==="all" ? "✓ " : "")+qsTr("All seasons"); onClicked:root.seasons="all" }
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
          enabled:!root.busy && !!root.review && (root.review.action!=="request" || root.review.kind!=="tv" || root.seasons.length>0)
          text:!root.review ? "" : root.review.action==="approve" ? qsTr("Confirm approval")
            : root.review.action==="decline" ? qsTr("Confirm decline") : qsTr("Submit request")
          onClicked:root.send({op:root.review.action,rid:root.review.rid,seasons:root.seasons})
        }
      }
    }
  }
}
