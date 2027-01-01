import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import "settings" as Settings

Item {
  id: root
  objectName: "finarchyDashboard"
  required property var service
  property bool showBack: true
  readonly property var overview: service.dashboardData || ({})
  readonly property var serverInfo: overview.server || ({})
  readonly property var sessions: overview.sessions || []
  readonly property var scanStatus: service.dashboardScanStatus || ({})
  property bool showAllSessions: false
  property string sessionFilter: "all"
  property bool issuesOnly: false
  readonly property var filteredSessions: sessions.filter(s=>{
    if (sessionFilter==="active") return s.playing && !s.paused
    if (sessionFilter==="paused") return s.playing && s.paused
    if (sessionFilter==="transcode") return s.playing && !s.paused && s.method==="Transcode"
    if (sessionFilter==="idle") return !s.playing
    return true
  })
  onSessionFilterChanged: showAllSessions=false
  function isIssue(entry) {
    return ["warn","warning","error","fatal","critical"].includes(String(entry.severity || "").toLowerCase())
  }
  readonly property var issues: (overview.activity || []).filter(entry=>isIssue(entry))
  onIssuesChanged: if (!issues.length) issuesOnly=false
  readonly property int sessionPreviewLimit: devices.columns * (panels.columns === 2 ? 2 : 1)

  SettingsHeading {
    id: heading; objectName: "dashboardHeading"; width: parent.width
    title: qsTr("Server overview")
    description: qsTr("Check playback, server activity and library scans.")
  }
  Flow {
    id: toolbar
    anchors.top: heading.bottom; anchors.topMargin: Style.space(16)
    width: parent.width; spacing: Style.space(10)
    Settings.Button { objectName: "dashboardBack"; visible: root.showBack; text: qsTr("← Back to browsing"); onClicked: root.service.closeDashboard() }
    Settings.Button { objectName: "dashboardRefresh"; text: qsTr("Refresh"); bordered: true; enabled: !root.service.dashboardBusy; onClicked: { root.service.refreshDashboard(); root.service.refreshDashboardScanStatus() } }
  }
  Flickable {
    id: scroll
    anchors { left: parent.left; right: parent.right; top: toolbar.bottom; bottom: parent.bottom; topMargin: Style.space(20) }
    contentWidth: width; contentHeight: layout.height + Style.space(16)
    clip: true; boundsBehavior: Flickable.StopAtBounds
    FastScroll { flickable: scroll }
    Column {
      id: layout; width: scroll.width; spacing: Style.space(16)
      DetailText { visible: root.service.dashboardBusy; text: qsTr("Loading dashboard…") }
      DetailText { objectName: "dashboardError"; width: parent.width; visible: root.service.dashboardError !== ""; text: root.service.dashboardError; color: Commons.Color.urgent }
      Grid {
        id: panels
        objectName: "dashboardPanels"
        width: parent.width
        columns: width >= Style.space(870) ? 2 : 1
        spacing: Style.space(16)
        Column {
          id: primaryPanels
          width: panels.columns === 2 && activity.visible ? Math.round((panels.width-panels.spacing)*0.62) : panels.width
          spacing: Style.space(16)
          Settings.Card {
            objectName: "dashboardServerPanel"
            width: parent.width; spacing: Style.space(8)
            visible: !!root.service.dashboardData
            DetailText { text: qsTr("SERVER"); color: Commons.Color.settings.highlight; font.pixelSize: Style.space(11); font.letterSpacing: 1.2; font.weight: Font.DemiBold }
            DetailText { objectName: "dashboardServerName"; width: parent.width; text: String(root.serverInfo.name || qsTr("Jellyfin server")); color: Commons.Color.settings.text; font.pixelSize: Style.space(24); font.weight: Font.DemiBold }
            DetailText { width: parent.width; text: qsTr("Version %1  ·  %2  ·  %3").arg(root.serverInfo.version || "—").arg(root.serverInfo.operatingSystem || "—").arg(root.serverInfo.architecture || "—"); color: Commons.Color.settings.subtle }
          }
          ServerInsights {
            width: parent.width
            visible: !!root.service.dashboardData
            overview: root.overview
            scan: root.scanStatus
            issueCount: root.issues.length
          }
          Column {
            objectName: "dashboardDevices"
            width: parent.width; visible: !!root.service.dashboardData
            spacing: Style.space(10)
            PanelTitle { text: qsTr("Devices") }
            SecondaryText {
              text: root.overview.sessionTotal>root.sessions.length
                ? qsTr("Filters cover the first %1 of %2 sessions, with viewers first. Totals include all sessions.").arg(root.sessions.length).arg(root.overview.sessionTotal)
                : qsTr("Choose a filter to inspect the current snapshot.")
            }
            Flow {
              width: parent.width
              spacing: Style.space(5)
              visible: !!root.sessions.length
              Repeater {
                model: [{key:"all",label:qsTr("All")},{key:"active",label:qsTr("Playing")},
                        {key:"transcode",label:qsTr("Transcoding")},{key:"paused",label:qsTr("Paused")},
                        {key:"idle",label:qsTr("Idle")}]
                Settings.Button {
                  required property var modelData
                  objectName: "dashboardFilter_"+modelData.key
                  text: modelData.label
                  selected: root.sessionFilter===modelData.key
                  bordered: true
                  Accessible.checkable: true
                  Accessible.checked: selected
                  onClicked: root.sessionFilter=modelData.key
                }
              }
            }
            SecondaryText { visible: root.sessions.length>0 && !root.filteredSessions.length; text: qsTr("No matching sessions in this snapshot.") }
            SecondaryText { visible: !root.sessions.length; text: qsTr("No connected sessions.") }
            Settings.Button {
              objectName: "dashboardShowSessions"
              visible: root.filteredSessions.length > root.sessionPreviewLimit
              bordered: true
              text: root.showAllSessions ? qsTr("Show fewer sessions") : qsTr("Show all %1 sessions").arg(root.filteredSessions.length)
              onClicked: root.showAllSessions = !root.showAllSessions
            }
            Grid {
              id: devices
              width: parent.width; spacing: Style.space(12)
              columns: width >= Style.space(750) ? 3 : width >= Style.space(420) ? 2 : 1
              Repeater {
                model: root.showAllSessions ? root.filteredSessions : root.filteredSessions.slice(0,root.sessionPreviewLimit)
                DashboardDevice {
                  required property var modelData
                  session: modelData
                  width: (devices.width-(devices.columns-1)*devices.spacing)/devices.columns
                }
              }
            }
          }
          Settings.Card {
            width: parent.width; spacing: Style.space(10)
            PanelTitle { text: qsTr("Library scan") }
            SecondaryText { text: qsTr("Scan all libraries starts immediately. Progress appears when Jellyfin reports it.") }
            Settings.Button {
              objectName: "dashboardScanAll"
              text: root.service.dashboardScanBusy ? qsTr("Requesting scan…")
                : root.service.dashboardScanRequestPending ? qsTr("Scan request pending…")
                : qsTr("Scan all libraries")
              primary: true
              enabled: root.service.account.administrator === true && !root.service.dashboardBusy
                && !root.service.dashboardScanBusy && !root.service.dashboardScanRequestPending
                && !(root.service.dashboardScanStatus && root.service.dashboardScanStatus.available
                  && ["Running","Cancelling"].includes(root.service.dashboardScanStatus.state))
              onClicked: {
                if(!root.service.requestDashboardScan(root.service.server,root.service.userId,root.service._dashboardRouteGeneration))
                  root.service.dashboardScanError=qsTr("A scan is already running or the Dashboard context changed. Refresh status before trying again.")
              }
            }
            DetailText { objectName: "dashboardScanNotice"; width: parent.width; visible: root.service.dashboardScanNotice !== ""; text: root.service.dashboardScanNotice; color: Commons.Color.settings.highlight }
            DetailText { objectName: "dashboardScanError"; width: parent.width; visible: root.service.dashboardScanError !== ""; text: root.service.dashboardScanError; color: Commons.Color.urgent }
            DetailText {
              objectName: "dashboardScanProgressText"
              width: parent.width
              visible: root.service.dashboardScanStatusBusy || root.service.dashboardScanStatusError !== ""
                || !!root.service.dashboardScanStatus
              text: root.service.dashboardScanStatusError !== "" ? root.service.dashboardScanStatusError
                : root.service.dashboardScanStatusBusy && !root.service.dashboardScanStatus ? qsTr("Checking scan status…")
                : root.scanStatus.available === false ? qsTr("Jellyfin’s RefreshLibrary task is unavailable; scan progress cannot be identified.")
                : root.scanStatus.state === "Running"
                  ? root.scanStatus.progress === null
                    ? qsTr("Library scan reported by Jellyfin · progress not reported")
                    : qsTr("Library scan reported by Jellyfin · %1%").arg(Number(root.scanStatus.progress).toFixed(1))
                : root.scanStatus.state === "Cancelling" ? qsTr("Jellyfin reports that the library scan is being cancelled.")
                : root.scanStatus.lastResult ? qsTr("Last RefreshLibrary result: %1").arg(root.scanStatus.lastResult.status)
                : root.scanStatus.state === "Unknown" ? qsTr("Jellyfin returned an unknown scan state.")
                : qsTr("No library scan is currently reported.")
              color: root.service.dashboardScanStatusError !== "" ? Commons.Color.urgent : Commons.Color.settings.subtle
            }
            Controls.ProgressBar {
              objectName: "dashboardScanProgressBar"
              width: parent.width
              visible: root.scanStatus.available === true
                && (root.scanStatus.state === "Running" || root.scanStatus.state === "Cancelling")
              from: 0
              to: 100
              value: typeof root.scanStatus.progress === "number" ? root.scanStatus.progress : 0
              indeterminate: root.scanStatus.state === "Running" && root.scanStatus.progress === null
              palette.highlight: Commons.Color.accent
            }
          }
        }
        Settings.Card {
          id: activity
          objectName: "dashboardActivityPanel"
          width: panels.columns === 2 ? panels.width-panels.spacing-primaryPanels.width : panels.width
          visible: !!root.service.dashboardData
          PanelTitle { text: qsTr("Recent activity") }
          SecondaryText { text: qsTr("Latest 20 entries · detailed logs and private connection data are not shown") }
          SecondaryText { visible: !(root.overview.activity || []).length; text: qsTr("No recent activity.") }
          Settings.Button {
            objectName: "dashboardIssuesOnly"
            visible: root.issues.length>0
            bordered:true; selected:root.issuesOnly
            text: root.issuesOnly ? qsTr("All activity") : qsTr("Issues only (%1)").arg(root.issues.length)
            onClicked: root.issuesOnly=!root.issuesOnly
          }
          Repeater {
            model: root.issuesOnly ? root.issues : root.overview.activity || []
            Row {
              required property var modelData
              width: parent.width; spacing: Style.space(10)
              Rectangle { width: Style.space(7); height: width; radius: width/2; y: Style.space(6); color: root.isIssue(modelData) ? Commons.Color.urgent : Commons.Color.settings.highlight }
              Column {
                width: Math.max(1,parent.width-Style.space(17)); spacing: Style.space(4)
                DetailText { width: parent.width; text: String(modelData.name || modelData.type || "—"); color: Commons.Color.settings.text }
                SecondaryText { text: [modelData.date,modelData.severity].filter(Boolean).join(" · ") }
              }
            }
          }
        }
      }
    }
  }
  component PanelTitle: DetailText {
    width: parent.width
    font.pixelSize: Style.space(18)
    font.weight: Font.DemiBold
    color: Commons.Color.settings.text
  }
  component SecondaryText: DetailText {
    width: parent.width
    font.pixelSize: Style.space(12)
    color: Commons.Color.settings.subtle
  }
}
