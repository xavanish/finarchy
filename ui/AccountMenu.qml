import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Controls.Menu {
  id: root
  objectName: "finarchyAccountMenu"
  required property var service
  signal pageRequested(string url)
  signal profileRequested()
  signal settingsRequested()
  signal dashboardRequested()
  signal signOutRequested()
  readonly property bool administrator: !!service && service.configured && service.ready && !loading && !error && account.administrator === true
  readonly property var account: service ? service.account || ({}) : ({})
  readonly property bool loading: !!service && service.accountLoading === true
  readonly property string error: service ? String(service.accountError || "") : ""
  implicitWidth: Style.space(300)
  palette.window: Commons.Color.popups.background
  palette.text: Commons.Color.foreground
  palette.highlight: Commons.Color.accent
  palette.highlightedText: Commons.Color.background
  background: Rectangle { color: Commons.Color.popups.background; border.color: Commons.Color.muted; radius: Style.cornerRadius }

  function pageUrl(page) {
    if (!service || !service.configured || !service.ready || loading || error) return ""
    if (page === "dashboard" && account.administrator !== true) return ""
    var url = String((account.urls || {})[page] || "")
    return /^https?:\/\//i.test(url) ? url : ""
  }
  function openPage(page) {
    var url = pageUrl(page)
    if (url) pageRequested(url)
  }
  onAboutToShow: if (service) service.refreshAccount()

  Controls.MenuItem {
    enabled: false
    contentItem: DetailText {
      text: root.loading ? qsTr("Loading profile…") : root.error || root.account.userName || qsTr("Jellyfin account")
      color: root.error ? Commons.Color.urgent : Commons.Color.muted
      wrapMode: Text.NoWrap
      elide: Text.ElideRight
    }
  }
  Controls.MenuSeparator {}
  Controls.MenuItem {
    id: profile
    objectName: "finarchyOpenProfile"
    enabled: root.pageUrl("profile") !== ""
    text: qsTr("My profile")
    contentItem: DetailText { text: profile.text; color: !profile.enabled ? Commons.Color.muted : profile.highlighted ? Commons.Color.background : Commons.Color.foreground }
    onTriggered: root.profileRequested()
  }
  Controls.MenuItem {
    id: settings
    objectName: "finarchyOpenSettings"
    enabled: root.pageUrl("settings") !== ""
    text: qsTr("All settings")
    contentItem: DetailText { text: settings.text; color: !settings.enabled ? Commons.Color.muted : settings.highlighted ? Commons.Color.background : Commons.Color.foreground }
    onTriggered: root.settingsRequested()
  }
  Controls.MenuItem {
    id: dashboard
    objectName: "finarchyOpenDashboard"
    visible: root.administrator
    height: visible ? implicitHeight : 0
    enabled: root.administrator && !root.service.serverBusy && !root.service.profileSaving && !root.service.usersSaving && !root.service.librariesSaving && !root.service.pluginsSaving && !root.service.tasksSaving
    text: qsTr("Dashboard")
    contentItem: DetailText { text: dashboard.text; color: !dashboard.enabled ? Commons.Color.muted : dashboard.highlighted ? Commons.Color.background : Commons.Color.foreground }
    onTriggered: root.dashboardRequested()
  }
  Controls.MenuSeparator {}
  Controls.MenuItem {
    id: signOut
    objectName: "finarchyMenuSignOut"
    text: qsTr("Sign out")
    enabled: !!root.service && !root.service.serverBusy && !root.service.profileOpen && !root.service.usersOpen && !root.service.librariesOpen && !root.service.pluginsOpen && !root.service.tasksOpen
    contentItem: DetailText { text: signOut.text; color: signOut.enabled ? Commons.Color.foreground : Commons.Color.muted }
    onTriggered: root.signOutRequested()
  }
}
