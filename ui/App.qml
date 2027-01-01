import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"

// One window for sign-in, the library home screen, and embedded playback.
Item {
  id: root

  property var shell: null
  property var manifest: null
  property var service: null
  property bool opened: false
  readonly property bool playbackFullscreen: window.fullscreen
  readonly property bool pictureInPicture: pip.engaged
  readonly property bool pinned: pip.active
  readonly property bool immersive: playbackFullscreen || pictureInPicture
  readonly property bool soloPlayer: opened && !!service?.playing && !service.playing.together &&
    !!body.item && ["finarchyPlayer","finarchyAdvancedPlayer"].includes(body.item.objectName)
  readonly property bool canPin: soloPlayer && pip.supported && !service.nextUpOpen &&
    !service.transitioningNext && !service.playbackSyncError && !service.playbackRecoveryCount &&
    !pendingAccountNavigation && !service.actionMode && !service.backendActionPending
  onCanPinChanged: if (!canPin && pip.engaged) pip.leave()

  function togglePip() {
    if (pip.engaged) pip.leave()
    else if (canPin) {
      if (body.item.settingsPopup?.visible || body.item.playbackPopup?.visible || body.item.chaptersOpen || shortcutHelp.visible ||
          accountMenu.visible || serverMenu.visible || notifications.visible || requests.visible ||
          downloadsDialog.visible || togetherDialog.visible) return
      window.fullscreen = false
      pip.enter()
    }
    if (soloPlayer) body.item.forceActiveFocus()
  }
  function desktopControl(action) {
    if (!soloPlayer || service.backendActionPending || pendingAccountNavigation) return
    if (action==="pip") togglePip()
    else if (action==="pause") body.item.togglePause()
    else if (action==="mute") body.item.toggleMute()
    else if (action==="back" || action==="forward") {
      const t=desktop.timing
      if (!desktop.solo || !t.canSeek) return
      const seconds=action==="back" ? -(service.clientSettings?.seekBack || 15) : (service.clientSettings?.seekForward || 15)
      desktop.seek(Math.round(Math.max(0,Math.min(t.durationMs-1,t.positionMs+seconds*1000))))
    }
  }
  readonly property bool fullscreenHudShown: !playbackFullscreen || !body.item || !service.playing || body.item.controlsShown

  function togglePlaybackFullscreen() {
    if (!opened || !service || !service.playing) return
    if (pictureInPicture) { togglePip(); return }
    window.fullscreen = !window.fullscreen
    if (body.item) body.item.forceActiveFocus()
  }

  property var pendingAccountNavigation: null
  property int initialProfileTab: 0
  readonly property var navigationDrawer: settingsDrawer
  readonly property var notificationPopup: notifications
  readonly property var requestsPopup: requests
  readonly property var togetherPopup: togetherDialog
  readonly property var downloadsPopup: downloadsDialog
  readonly property bool settingsOpen: !!service && (service.profileOpen || service.dashboardOpen || adminEditing)
  readonly property string settingsPage: !service ? "" : service.profileOpen ? "profile" : service.usersOpen ? "users" : service.librariesOpen ? "libraries" : service.pluginsOpen ? "plugins" : service.tasksOpen ? "tasks" : "dashboard"
  readonly property bool compactSettings: content.width < Style.space(820)
  readonly property string serverName: service && service.serverBranding && service.serverBranding.name ? String(service.serverBranding.name) : "Finarchy"
  readonly property string serverLogo: service && service.serverBranding ? String(service.serverBranding.logo || "") : ""

  readonly property string pluginId: manifest && manifest.id
    ? String(manifest.id) : "io.github.xavanish.finarchy"
  readonly property bool ready: !!service && service.ready
  readonly property bool configured: !!service && service.configured
  readonly property bool adminEditing: !!service && (service.usersOpen === true || service.librariesOpen === true || service.pluginsOpen === true || service.tasksOpen === true)
  readonly property bool adminSaving: !!service && (service.usersSaving === true || service.librariesSaving === true || service.pluginsSaving === true || service.tasksSaving === true)
  readonly property var items: service ? service.continueItems : []
  readonly property string errorText: service ? service.lastError : ""

  // A failed sign-in takes over the window until the user acknowledges it.
  property bool loginFailed: false
  property string loginError: ""

  function showLoginFailure(error) {
    var message = String(error || "Sign in failed.")
    var lower = message.toLowerCase()
    if (lower.indexOf("password") !== -1 || lower.indexOf("credential") !== -1)
      message = "Wrong password, try again."
    loginError = message
    loginFailed = true
  }

  function open(payloadJson) {
    var payload={}
    try { payload=JSON.parse(payloadJson || "{}") || {} } catch(error) {}
    if (["reload", "restart", "exit"].includes(payload.trayAction)) {
      if (payload.trayAction !== "exit") {
        opened = true
        if (service) service.windowOpen = true
      }
      requestTrayAction(payload.trayAction)
      Qt.callLater(function() { if(root.opened)content.forceActiveFocus() })
      return
    }
    opened = true
    loginFailed = false
    loginError = ""
    if (service) service.windowOpen = true
    if (service && service.backendStopped) service.startBackend()
    if (service && service.configured && (!service.playing || service.clientSettings?.prioritizePlayback===false)) service.refresh()
    Qt.callLater(function () { content.forceActiveFocus() })
  }

  function requestTrayAction(action) {
    if (!service || service.backendActionPending || service.serverBusy
        || adminSaving || service.profileSaving || service.actionLoading
        || (!configured && service.loading)) return
    if (pip.engaged) pip.leave()
    var proceed = function() {
      if (action === "reload") {
        root.service.refreshBranding()
        root.service.refresh()
        return
      }
      root.service.requestBackendAction(action, function(error) {
        if (error) {
          root.opened = true
          root.service.windowOpen = true
          root.service.notice = error
        } else if (action === "exit") root.finishClose(true)
        else {
          root.loginFailed = false
          root.loginError = ""
        }
      })
    }
    // Reuse the editor safeguards and let the player take its final sample.
    if (opened && configured && ready) navigateMedia(proceed)
    else proceed()
  }

  function dismissLoginError() {
    if (!loginFailed) return
    loginFailed = false
    loginError = ""
    if (body.item && typeof body.item.resetAfterError === "function")
      body.item.resetAfterError()
  }

  function finishAccountNavigation(page, server, user) {
    if (!configured || !ready || service.serverBusy || adminSaving || service.profileSaving || service.server !== server || service.userId !== user) return
    if (["dashboard", "users", "libraries", "plugins", "tasks"].indexOf(page) >= 0 && service.account.administrator !== true) return
    if (service.playing) service.stop()
    if (page === "home") {
      service.closeProfile()
      service.closeDashboard()
      service.closeItemAction()
      service.homeView()
      service.refresh()
    } else if (page === "dashboard") service.openDashboard()
    else if (["users", "libraries", "plugins", "tasks"].indexOf(page) >= 0) {
      // The current editor has already approved leaving. Invalidate its reads
      // before opening a different section; Service rejects overlapping editors.
      service.closeProfile()
      service.closeDashboard()
      if (page === "users") service.openUsers()
      else if (page === "libraries") service.openLibraries()
      else if (page === "plugins") service.openPlugins()
      else service.openTasks()
    } else service.openProfile()
  }

  function navigateAccount(page, tab) {
    if (!configured || !ready || service.serverBusy || adminSaving || service.profileSaving || service.actionLoading) return
    if (["dashboard", "users", "libraries", "plugins", "tasks"].indexOf(page) >= 0 && service.account.administrator !== true) return
    settingsDrawer.close()
    if (page === "profile" && service.profileOpen) { if (body.item) body.item.requestTab(tab === undefined ? 0 : tab); return }
    if (page === settingsPage && settingsOpen) return
    var server = service.server, user = service.userId
    var navigate = function() { root.initialProfileTab = tab === undefined ? 0 : tab; root.finishAccountNavigation(page, server, user) }
    if ((service.profileOpen || adminEditing) && body.item) body.item.requestLeave(navigate)
    else if (service.actionMode === "metadata" && itemActions.activeEditor && itemActions.activeEditor.dirty)
      itemActions.confirm(qsTr("Discard unsaved metadata changes and leave this page?"), navigate)
    else if (service.playing) { root.pendingAccountNavigation = navigate; playbackNavigation.open() }
    else navigate()
  }

  function navigateMedia(action) {
    if (!configured || !ready || service.serverBusy || adminSaving || service.profileSaving || service.actionLoading) return
    var server=service.server,user=service.userId
    var proceed=function(){
      if(!root.configured || root.service.server!==server || root.service.userId!==user)return
      if(root.service.playing)root.service.stop()
      root.service.closeProfile();root.service.closeDashboard();root.service.closeItemAction();root.service.homeView()
      action()
    }
    if((service.profileOpen || adminEditing) && body.item)body.item.requestLeave(proceed)
    else if(service.actionMode==="metadata" && itemActions.activeEditor && itemActions.activeEditor.dirty)itemActions.confirm(qsTr("Discard unsaved metadata changes and leave this page?"),proceed)
    else if(service.playing){root.pendingAccountNavigation=proceed;playbackNavigation.open()}
    else proceed()
  }
  function startSearch(query) {
    query=String(query || "").trim()
    if(query)navigateMedia(function(){
      requests.mainSearch.clearResults()
      root.service.searchMedia(query)
      mediaSearch.clear()
    })
  }
  function selectServer(id) {
    if(!configured){if(ready && !service.serverBusy)service.selectConnection(id);return}
    navigateMedia(function(){root.service.selectConnection(id)})
  }

  function signOut() {
    pendingAccountNavigation = null
    playbackNavigation.close()
    serverMenu.dismiss()
    accountMenu.close()
    loginFailed = false
    loginError = ""
    if (service) service.logout()
  }

  function close() {
    if (!opened) return
    if (adminSaving || (service && (service.profileSaving || service.actionLoading))) { window.visible = Qt.binding(function() { return root.opened }); return }
    if ((adminEditing || (service && service.profileOpen)) && body.item) {
      window.visible = Qt.binding(function() { return root.opened })
      body.item.requestLeave(function() { root.finishClose() })
      return
    }
    if(service && service.actionMode==="metadata" && itemActions.activeEditor && itemActions.activeEditor.dirty) {
      window.visible=Qt.binding(function(){return root.opened})
      itemActions.confirm(qsTr("Discard unsaved metadata changes and close Finarchy?"),function(){root.finishClose()})
      return
    }
    finishClose()
  }

  function finishClose(backendEnded) {
    if (pip.engaged) pip.leave()
    if (backendEnded) requests.disconnectSession()
    downloadsDialog.close()
    togetherDialog.close()
    requests.mainSearch.reset()
    requests.close()
    pendingAccountNavigation = null
    playbackNavigation.close()
    window.fullscreen = false
    opened = false
    serverMenu.dismiss()
    accountMenu.close()
    if (service) {
      if (!backendEnded) service.stop()
      service.closeProfile()
      service.closeDashboard()
      service.windowOpen = false
    }
  }

  function debug() {
    return JSON.stringify({
      opened: opened,
      ready: ready,
      configured: configured,
      items: items.length,
      error: errorText,
      loginFailed: loginFailed,
      loginError: loginError,
      service: service !== null
    })
  }

  FloatingWindow {
    id: window
    title: pip.engaged ? pip.caption : root.serverName
    color: Commons.Color.background
    implicitWidth: Style.space(1100)
    implicitHeight: Style.space(760)
    minimumSize: pip.engaged ? Qt.size(320,180) : Qt.size(Style.space(420), Style.space(320))
    visible: root.opened

    Connections {
      target: root.service
      function onPlayingChanged() {
        if (pip.engaged) pip.leave()
        if (!root.service || (!root.service.playing && !root.service.nextUpOpen && !root.service.transitioningNext)) window.fullscreen = false
      }
      function onNextUpOpenChanged(){if(!root.service.playing&&!root.service.nextUpOpen&&!root.service.transitioningNext)window.fullscreen=false}
      function onTransitioningNextChanged(){if(!root.service.playing&&!root.service.nextUpOpen&&!root.service.transitioningNext)window.fullscreen=false}
      function onServerChanged() {if (pip.engaged) pip.leave();mediaSearch.clear();notifications.close()}
      function onUserIdChanged() {if (pip.engaged) pip.leave();mediaSearch.clear();notifications.close()}
    }

    onVisibleChanged: {
      if (!visible) {
        shortcutHelp.close()
        if (root.opened) root.close()
      }
    }

    FocusScope {
      id: content
      anchors.fill: parent
      focus: true

      Keys.onPressed: event => {
        if (event.key === Qt.Key_Question && root.configured && !root.service.actionMode && !root.loginFailed) {
          if (!event.isAutoRepeat) shortcutHelp.open()
          event.accepted = true
        }
      }
      Keys.onEscapePressed: {
        if (root.pictureInPicture) { root.togglePip(); return }
        if (root.loginFailed) { root.dismissLoginError(); return }
        if (root.service && root.service.actionMode) { if (!root.service.actionLoading) itemActions.cancel(); return }
        if (root.service && root.service.profileOpen) { if (body.item) body.item.requestBack(); return }
        if (root.adminEditing) { if (body.item) body.item.requestBack(); return }
        if (root.service && root.service.dashboardOpen) { root.service.closeDashboard(); return }
        if (root.service && (root.service.nextUpOpen || root.service.transitioningNext)) { root.service.cancelNextUp(); return }
        if (root.service && (root.service.playing || root.service.advancedOpening)) {
          if (window.fullscreen) window.fullscreen = false
          else root.service.stop()
          return
        }
        if (root.service && root.service.detail) { root.service.backDetails(); return }
        if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.pluginId)
        else root.close()
      }

      // Fallback for the failure overlay: if focus lands here instead of on
      // the overlay itself, Enter still acknowledges the message.
      Keys.onReturnPressed: if (root.loginFailed) root.dismissLoginError()
      Keys.onEnterPressed: if (root.loginFailed) root.dismissLoginError()

      // ------------------------------------------------------------ header

      Item {
        id: header
        anchors { left: parent.left; right: parent.right; top: parent.top }
        objectName: "finarchyHeader"
        visible: !root.immersive || !root.service || (!root.service.playing && !root.service.nextUpOpen && !root.service.transitioningNext)
        readonly property bool compactSearch: width < Style.space(1000)
        readonly property bool splitActions: root.configured && width < Style.space(560)
        readonly property bool showBrand: width >= Style.space(560) && bellButton.x >= Style.space(276)
        height: visible ? Style.space(root.configured && compactSearch ? 120 : 72) : 0
        Item{id:headerRow;anchors{left:parent.left;right:parent.right;top:parent.top} height:Style.space(72)}
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Commons.Color.foreground,0.08) }

        FinarchyLogo {
          objectName: "finarchyHeaderFallbackLogo"
          visible: header.showBrand && !wordmark.visible
          x: Style.space(24); y: (headerRow.height-height)/2
          width: Style.space(32); height: width
        }
        Image {
          id: wordmark
          objectName: "finarchyServerLogo"
          x: Style.space(24); y: (headerRow.height-height)/2
          width: Style.space(160); height: Style.space(40)
          source: root.serverLogo
          // Data is already fetched/bounded by the backend. Avoid Qt's negative
          // pixmap cache and retain the previous picture while decoding a refresh.
          cache: false
          retainWhileLoading: true
          property bool hasReadyImage: false
          onStatusChanged: {
            if(status===Image.Ready)hasReadyImage=true
            else if(status===Image.Error || status===Image.Null)hasReadyImage=false
          }
          Connections {
            target: root.service
            function onServerBrandingChanged() {
              if(wordmark.status===Image.Error && root.serverLogo){
                wordmark.source=""
                Qt.callLater(function(){wordmark.source=Qt.binding(function(){return root.serverLogo})})
              }
            }
          }
          // Keep keyboard focus visible without framing the server artwork.
          opacity: homeButton.visualFocus ? 0.75 : 1
          sourceSize.width: 480; sourceSize.height: 120
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          visible: header.showBrand && (status === Image.Ready || (status === Image.Loading && hasReadyImage))
        }
        TextField {
          id:mediaSearch;objectName:"finarchyMediaSearch"
          visible:root.configured
          readonly property real leftEdge:homeButton.x+homeButton.width+Style.space(16)
          readonly property real rightEdge:bellButton.x-Style.space(16)
          width:header.splitActions ? rightEdge-Style.space(16) : header.compactSearch?header.width-Style.space(32):Math.max(0,Math.min(Style.space(480),rightEdge-leftEdge))
          x:header.compactSearch?Style.space(16):Math.max(leftEdge,Math.min((header.width-width)/2,rightEdge-width))
          y:header.compactSearch?Style.space(76):(headerRow.height-height)/2
          height:Style.space(36);rightPadding:Style.space(40)
          placeholderText:requests.mainSearch.included ? qsTr("Search Jellyfin + Seerr…") : qsTr("Search movie and TV-show titles…")
          maximumLength:200;selectByMouse:true
          enabled:root.ready && !root.service.serverBusy && !root.adminSaving && !root.service.profileSaving
          onAccepted:root.startSearch(text)
          Button{
            anchors{right:parent.right;top:parent.top;bottom:parent.bottom}
            text:"⌕";width:Style.space(36);enabled:mediaSearch.text.trim()!==""
            onClicked:root.startSearch(mediaSearch.text)
            Accessible.name:qsTr("Search media")
          }
        }

        Button {
          id: homeButton
          objectName: "finarchyHomeButton"
          anchors.left: parent.left
          anchors.leftMargin: wordmark.visible ? Style.space(24) : header.showBrand ? Style.space(64) : root.settingsOpen && root.compactSettings ? Style.space(56) : Style.space(12)
          anchors.verticalCenter: headerRow.verticalCenter
          text: header.showBrand ? (wordmark.status === Image.Ready ? root.serverName : "Finarchy") : "⌂"
          implicitWidth: wordmark.visible ? Style.space(160) : Math.min(Style.space(200), brandLabel.implicitWidth + Style.space(28))
          contentItem: DetailText {
            id: brandLabel
            text: homeButton.text
            visible: !wordmark.visible
            font.pixelSize: homeButton.fontSize; font.weight: Font.DemiBold
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.NoWrap; elide: Text.ElideRight
          }
          tooltipText: qsTr("Home")
          fontSize: Style.space(header.width >= Style.space(560) ? 20 : 15)
          fontWeight: Font.DemiBold
          focusable: true
          enabled: root.configured && root.ready && !root.service.serverBusy && !root.adminSaving && !root.service.profileSaving && !root.service.actionLoading
          onClicked: root.navigateAccount("home")
          // Keep the logo's Home hit target, but never frame server artwork.
          // Text/compact/fallback Home retains the normal local button styling.
          background: Rectangle {
            radius: Style.space(8)
            color: !wordmark.visible && homeButton.hovered ? Qt.alpha(Commons.Color.foreground,0.08) : "transparent"
            border.width: !wordmark.visible && homeButton.activeFocus ? 1 : 0
            border.color: Commons.Color.accent
          }
        }

        Button {
          objectName: "settingsDrawerButton"
          visible: root.settingsOpen && root.compactSettings
          anchors.left: parent.left; anchors.leftMargin: Style.space(12); anchors.verticalCenter: headerRow.verticalCenter
          text: "☰"; tooltipText: qsTr("Settings navigation"); focusable: true
          onClicked: settingsDrawer.open()
        }

        AccountMenu {
          id: accountMenu
          service: root.service
          onDashboardRequested: root.navigateAccount("dashboard")
          onProfileRequested: root.navigateAccount("profile")
          onSettingsRequested: root.navigateAccount("profile",4)
          onSignOutRequested: root.signOut()
          onPageRequested: url => {
            if (!Qt.openUrlExternally(url)) root.service.notice = qsTr("Could not open Jellyfin in your browser.")
          }
        }

        Button {
          id: profileButton
          objectName: "finarchyProfileButton"
          anchors.right: togetherButton.left
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: headerRow.verticalCenter
          width:visible?implicitWidth:0
          visible: root.configured
          enabled: root.ready && !root.service.serverBusy
          text: qsTr("Profile ▾")
          bordered: true
          onClicked: accountMenu.popup(profileButton.x, profileButton.y + profileButton.height)
        }

        Button {
          id: togetherButton
          objectName: "finarchyJoinGroup"
          anchors.right: closeButton.left
          anchors.rightMargin: visible ? Style.space(8) : 0
          anchors.verticalCenter: headerRow.verticalCenter
          width: visible ? implicitWidth : 0
          visible: root.configured
          enabled: root.ready && !root.settingsOpen && !root.service.actionMode && !!root.service.together && root.service.together.allowed
          text: qsTr("Watch Together")
          bordered: true
          onClicked: root.service.together.show(null)
        }

        Button {
          id: serverButton
          objectName: "finarchyServerButton"
          anchors.right: header.splitActions ? parent.right : profileButton.left
          anchors.rightMargin: Style.space(header.splitActions ? 12 : 8)
          anchors.verticalCenter: header.splitActions ? mediaSearch.verticalCenter : headerRow.verticalCenter
          visible: root.ready
          enabled: root.ready && (root.configured || !root.service.loading) && !root.adminEditing && !root.service.profileOpen && (!root.service.serverBusy || root.service.serverSwitching)
          text: root.service && root.service.serverSwitching ? qsTr("Cancel") : qsTr("Server ▾")
          bordered: true
          onClicked: {
            if(root.service.serverSwitching) root.service.cancelServerSwitch()
            serverMenu.popup(serverButton.x,serverButton.y+serverButton.height)
          }
        }
        ServerMenu {id:serverMenu;service:root.service;onServerSelected:id=>root.selectServer(id)}

        Button {
          id:bellButton;objectName:"finarchyNotificationsButton"
          anchors{right:serverButton.left;rightMargin:Style.space(8);verticalCenter:serverButton.verticalCenter}
          visible:root.configured;width:visible?Style.space(42):0
          text:qsTr("Notifications");tooltipText:qsTr("New media and Seerr requests");bordered:true;focusable:true
          enabled:root.ready&&!root.service.serverBusy&&!root.adminSaving&&!root.service.profileSaving
          contentItem:Item{
            implicitWidth:Style.space(24);implicitHeight:Style.space(24)
            Canvas{
              anchors.centerIn:parent;width:Style.space(24);height:width
              property color stroke:Commons.Color.foreground
              onStrokeChanged:requestPaint()
              onPaint:{var c=getContext("2d");c.reset();c.scale(width/24,height/24);c.strokeStyle=stroke;c.lineWidth=1.7;c.lineCap="round";c.lineJoin="round";c.beginPath();c.moveTo(5,17);c.lineTo(7,14);c.lineTo(7,9);c.bezierCurveTo(7,2,17,2,17,9);c.lineTo(17,14);c.lineTo(19,17);c.closePath();c.stroke();c.beginPath();c.arc(12,18,2,0,Math.PI);c.stroke()}
            }
            Rectangle{
              x:parent.width-Style.space(7);y:-Style.space(6);width:Style.space(17);height:width;radius:width/2;color:"#e50914"
              visible:notifications.unreadCount>0
              DetailText{anchors.centerIn:parent;text:notifications.unreadCount>99?"99+":String(notifications.unreadCount);color:"white";font.pixelSize:Style.space(10);font.bold:true}
            }
          }
          onClicked:notifications.open()
        }
        Notifications{
          id:notifications;service:root.service;parent:content;requests:requests
          x:Math.max(Style.space(12),Math.min(bellButton.x,content.width-width-Style.space(12)));y:header.splitActions ? header.height : headerRow.height
          onItemSelected:item=>{
            if (item.seerr) {
              var owner=requests.account
              root.navigateMedia(function(){
                if (requests.account===owner && requests.tracking.unread.some(entry=>entry.rid===item.rid))
                  requests.showUpdate(item)
              })
            } else root.navigateMedia(function(){root.service.inboxRequest("read",item.id);root.service.inspect({id:item.id})})
          }
        }

        Button {
          id: closeButton
          objectName: "finarchyCloseButton"
          anchors.right: parent.right
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: headerRow.verticalCenter
          text: "Close"
          bordered: true
          enabled: !root.adminSaving && !(root.service && root.service.profileSaving)
          onClicked: root.close()
        }
      }

      Rectangle { anchors.fill: parent; z: -1; color: Commons.Color.background }

      // A single page Loader remains the owner of all editor state. Navigation
      // delegates through requestLeave; the drawer never creates a second editor.
      Rectangle {
        id: settingsSidebar
        objectName: "finarchySettingsSidebar"
        anchors { left: parent.left; top: header.bottom; bottom: playbackSync.top }
        width: root.settingsOpen && !root.compactSettings ? Style.space(238) : 0
        visible: width > 0
        color: Commons.Color.settings.sidebar
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Commons.Color.settings.border }
        Flickable {
          id: sidebarScroll
          anchors.fill: parent; anchors.margins: Style.space(16)
          contentWidth: width; contentHeight: desktopNavigation.height; clip: true
          FastScroll { flickable: sidebarScroll }
          Controls.ScrollBar.vertical: Controls.ScrollBar { }
          Loader { id: desktopNavigation; width: parent.width; active: root.settingsOpen && !root.compactSettings; sourceComponent: settingsNavigation }
        }
      }
      Component {
        id: settingsNavigation
        SettingsNavigation {
          service: root.service
          selectedPage: root.settingsPage
          selectedTab: root.service.profileOpen && body.item && body.item.selectedTab !== undefined ? body.item.selectedTab : 0
          blocked: root.adminSaving || root.service.profileSaving || root.service.serverBusy
          onRequested: (page, tab) => root.navigateAccount(page, tab)
        }
      }
      Controls.Drawer {
        id: settingsDrawer
        objectName: "finarchySettingsDrawer"
        width: Math.min(Style.space(280), content.width-Style.space(40)); height: content.height
        modal: true; edge: Qt.LeftEdge; padding: Style.space(16)
        background: Rectangle { color: Commons.Color.settings.sidebar }
        contentItem: Flickable {
          id: drawerScroll
          contentWidth: width; contentHeight: drawerNavigation.height; clip: true
          FastScroll { flickable: drawerScroll }
          Controls.ScrollBar.vertical: Controls.ScrollBar { }
          Loader { id: drawerNavigation; width: parent.width; active: settingsDrawer.visible; sourceComponent: settingsNavigation }
        }
      }

      // ------------------------------------------------------------ body

      Loader {
        id: body
        objectName: "finarchyBody"
        anchors {
          left: settingsSidebar.right; right: parent.right
          top: header.bottom; bottom: parent.bottom
          leftMargin: root.immersive ? 0 : Style.space(root.settingsOpen && !root.compactSettings ? 32 : 16)
          rightMargin: root.immersive ? 0 : Style.space(root.settingsOpen && !root.compactSettings ? 32 : 16)
          topMargin: root.immersive ? 0 : Style.space(root.settingsOpen ? 28 : 16)
          bottomMargin: root.immersive ? 0 : Style.space(16)
            + (playbackSync.visible && !playbackSync.attentionRequired ? playbackSync.height + Style.space(16) : 0)
            + (resumeInterrupted.visible ? resumeInterrupted.height + Style.space(8) : 0)
        }
        sourceComponent: !root.ready ? starting
          : !root.configured ? login
          : root.service.profileOpen ? profileScreen : root.service.usersOpen ? usersScreen : root.service.librariesOpen ? librariesScreen : root.service.pluginsOpen ? pluginsScreen : root.service.tasksOpen ? tasksScreen : root.service.dashboardOpen ? dashboardScreen
          : root.service.advancedOpening || root.service.playing?.advanced ? advancedPlayback
          : root.service.playing ? playback
          : (root.service.nextUpOpen || root.service.transitioningNext) ? nextUpScreen : root.service.detail ? detailScreen : root.service.searchOpen ? searchScreen : root.service.libraryPath.length ? libraryScreen : homeScreen
        onLoaded: {
          if (root.service && root.service.profileOpen && item) item.selectedTab = root.initialProfileTab
          entrance.stop()
          opacity=1
          if (root.opened && root.configured && !root.settingsOpen && !root.immersive &&
              root.service.clientSettings?.cinematicMotion!==false && Style.duration(180)>0)
            entrance.restart()
        }
        NumberAnimation {
          id:entrance;target:body;property:"opacity"
          from:0.35;to:1;duration:Style.duration(180);easing.type:Easing.OutCubic
        }
      }

      Shortcut {
        sequence: "Ctrl+P"
        autoRepeat: false
        enabled: root.canPin || root.pictureInPicture
        onActivated: root.togglePip()
      }
      Loader {
        id: mini
        anchors { left:body.left; right:body.right; bottom:body.bottom }
        z: 7
        active: root.pictureInPicture && root.soloPlayer
        sourceComponent: PipControls {
          player: body.item
          onRestore: root.togglePip()
          onStop: root.service.stop()
        }
      }

      Row {
        id: resumeInterrupted
        visible: root.configured && !root.service.playing && !!root.service.interruptedPlayback
        anchors.horizontalCenter: body.horizontalCenter
        anchors.bottom: playbackSync.visible && !playbackSync.attentionRequired ? playbackSync.top : parent.bottom
        anchors.bottomMargin: Style.space(16)
        spacing: Style.space(12)
        DetailText {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, Math.max(0, body.width - resumeButton.width - parent.spacing))
          text: qsTr("Direct Play was interrupted.")
          color: Commons.Color.urgent
        }
        Button {
          id: resumeButton
          objectName: "finarchyResumeInterrupted"
          text: qsTr("Resume")
          bordered: true
          enabled: !root.service.playbackSyncPending && !root.service.playbackSyncError && root.service.playbackRecoveryCount === 0
          onClicked: root.service.resumeInterruptedPlayback()
        }
      }

      PlaybackSync {
        id: playbackSync
        objectName:"finarchyPlaybackSync"
        // Keep errors/recovery intact and reveal them with the fullscreen HUD;
        // no permanent banner/strip should survive an idle fullscreen fade.
        opacity:root.fullscreenHudShown?1:0
        enabled:root.fullscreenHudShown
        Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
        visible:root.service.configured && (!!root.service.playbackSyncError || root.service.playbackRecoveryCount>0 || (!root.immersive && root.service.playbackSyncPending)) && (root.fullscreenHudShown || opacity>0)
        width: Math.max(1, Math.min(parent.width - Style.space(32), attentionRequired ? Style.space(600) : parent.width))
        height: Math.min(implicitHeight, Math.max(1, parent.height - Style.space(32)))
        x: (parent.width - width) / 2
        y: attentionRequired ? (parent.height - height) / 2 : parent.height - height - Style.space(16)
        z: attentionRequired ? 8 : 0
        service: root.service
      }

      NextUp {
        id:nextUpCard
        service:root.service
        width:Math.max(1,Math.min(Style.space(380),body.width-Style.space(24)))
        height:implicitHeight
        anchors{right:body.right;bottom:body.bottom;margins:Style.space(12);bottomMargin:root.service && root.service.playing && body.item && body.item.controlsShown?body.item.transportHeight+Style.space(20):Style.space(16)}
        visible:!!root.service && (root.service.nextUpOpen || root.service.transitioningNext)
        z:6
      }

      ItemActions { id: itemActions; anchors.fill: parent; service: root.service }

      ShortcutHelp {
        id: shortcutHelp
        parent: Controls.Overlay.overlay
      }
      Requests {
        id: requests
        parent: Controls.Overlay.overlay
        service: root.service
        Connections {
          target: requests.tracking.desktop
          function onActivated(entry) {
            if (!root.ready || !root.configured || requests.busy || requests.review
                || root.settingsOpen || root.service.actionMode || root.service.playing
                || root.service.serverBusy || root.service.backendActionPending
                || downloadsDialog.visible || togetherDialog.visible || root.pendingAccountNavigation) return
            if (!root.opened) root.open("{}")
            notifications.close()
            requests.optionsOpen = false
            requests.showUpdate(entry)
          }
        }
      }
      TogetherDialog {
        id: togetherDialog
        parent: Controls.Overlay.overlay
        service: root.service
      }
      Downloads {
        id: downloadsDialog
        parent: Controls.Overlay.overlay
        service:root.service
      }

      Controls.Dialog {
        id: playbackNavigation
        objectName: "finarchyPlaybackNavigation"
        parent: Controls.Overlay.overlay
        anchors.centerIn: parent
        width: Math.max(1, Math.min(Style.space(480), content.width - Style.space(24)))
        modal: true
        title: qsTr("Leave playback?")
        standardButtons: Controls.Dialog.Yes | Controls.Dialog.No
        contentItem: Column {
          DetailText { width: parent.width; text: qsTr("Stop playback in Finarchy and open the selected page? Other users' streams are not affected.") }
        }
        onAccepted: {
          var callback = root.pendingAccountNavigation
          root.pendingAccountNavigation = null
          if (callback) callback()
        }
        onRejected: root.pendingAccountNavigation = null
      }

      Rectangle {
        objectName:"finarchyNotice"
        opacity:root.fullscreenHudShown?1:0
        enabled:root.fullscreenHudShown
        Behavior on opacity{NumberAnimation{duration:Style.duration(120);easing.type:Easing.OutCubic}}
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: noticeText.implicitHeight + Style.space(20)
        visible: !!root.service && !!root.service.notice
        z: 5
        color: Commons.Color.popups.background
        DetailText {
          id: noticeText
          anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: Style.space(12) }
          text: root.service ? String(root.service.notice || "") : ""
        }
        MouseArea { anchors.fill: parent; onClicked: root.service.notice = "" }
      }

      // --------------------------------------------------- login failure

      // Covers the whole window so the message reads in the middle, not
      // tucked under the header. Enter acknowledges it and hands focus back
      // to the password field with the form still filled in.
      Rectangle {
        id: loginErrorOverlay
        anchors.fill: parent
        z: 10
        visible: root.loginFailed
        color: Commons.Color.background
        focus: visible

        onVisibleChanged: if (visible) forceActiveFocus()

        Keys.onReturnPressed: root.dismissLoginError()
        Keys.onEnterPressed: root.dismissLoginError()
        Keys.onEscapePressed: root.dismissLoginError()

        Column {
          anchors.centerIn: parent
          width: Math.min(parent.width - Style.space(64), Style.space(440))
          spacing: Style.space(14)

          Text {
            width: parent.width
            text: root.loginError
            color: Commons.Color.urgent
            font.family: Style.fontFamily
            font.pixelSize: Style.space(20)
            font.bold: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
          }

          Text {
            width: parent.width
            text: "Press Enter to try again"
            color: Commons.Color.muted
            font.family: Style.fontFamily
            font.pixelSize: Style.space(13)
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.dismissLoginError()
        }
      }

      // -------------------------------------------------------- components

      Component {
        id: starting
        Item {
          Column {
            anchors.centerIn: parent
            spacing: Style.space(8)
            DetailText {
              anchors.horizontalCenter:parent.horizontalCenter
              text:root.serverName
              font.pixelSize:Style.space(30); font.bold:true
              width:Math.min(implicitWidth,body.width-Style.space(30))
              maximumLineCount:1;elide:Text.ElideRight
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: qsTr("Starting Finarchy…")
              color: Commons.Color.foreground
              font.family: Style.fontFamily
              font.pixelSize: Style.space(13)
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              visible: root.errorText !== ""
              text: root.errorText
              color: Commons.Color.urgent
              font.family: Style.fontFamily
              font.pixelSize: Style.space(12)
            }
          }
        }
      }

      Component { id: profileScreen; Profile { service: root.service } }
      Component { id: dashboardScreen; Dashboard { service: root.service; showBack: root.compactSettings } }
      Component { id: usersScreen; Users { service: root.service } }
      Component { id: librariesScreen; Libraries { service: root.service } }
      Component { id: pluginsScreen; Plugins { service: root.service } }
      Component { id: tasksScreen; Tasks { service: root.service } }

      Component {
        id: login
        Item {
          id: loginScreen
          readonly property string normalizedAddress: serverField.text.trim().replace(/\/+$/, "")
          readonly property string comparableAddress: loginScreen.normalizedAddress.toLowerCase()
          readonly property var savedAddress: root.service
            ? (root.service.connectionEntries || []).find(function (entry) { return String(entry.url).toLowerCase().replace(/\/+$/, "") === loginScreen.comparableAddress })
            : null
          readonly property bool usesHttp: loginScreen.comparableAddress.startsWith("http://")
          readonly property bool addressPermitted: !!loginScreen.savedAddress && loginScreen.savedAddress.allowHttp === true
          readonly property bool needsHttpConsent: loginScreen.usesHttp && !loginScreen.addressPermitted

          Component.onCompleted: {
            if (root.service) {
              if (serverField.text === "") serverField.text = String(root.service.server || "")
              if (userField.text === "") userField.text = String(root.service.userName || "")
            }
            Qt.callLater(function () {
              if (userField.text !== "") passwordField.forceActiveFocus()
              else serverField.forceActiveFocus()
            })
          }

          // Called after the failure overlay is acknowledged.
          function resetAfterError() {
            passwordField.text = ""
            Qt.callLater(function () { passwordField.forceActiveFocus() })
          }

          Column {
            anchors.centerIn: parent
            width: Math.min(parent.width, Style.space(340))
            spacing: Style.space(10)

            Text {
              text: "Sign in to Jellyfin"
              color: Commons.Color.foreground
              font.family: Style.fontFamily
              font.pixelSize: Style.space(14)
              font.bold: true
            }

            TextField {
              id: serverField
              objectName:"finarchyLoginServer"
              width: parent.width
              text: root.service ? root.service.server : ""
              placeholderText: "https://jellyfin.example.com"
              onAccepted: userField.forceActiveFocus()
            }

            TextField {
              id: userField
              objectName:"finarchyLoginUser"
              width: parent.width
              text: root.service ? root.service.userName : ""
              placeholderText: "User name"
              onAccepted: passwordField.forceActiveFocus()
            }

            PasswordField {
              id: passwordField
              objectName:"finarchyLoginPassword"
              width: parent.width
              placeholderText: "Password"
              onAccepted: signIn()
            }

            Connections {
              target: root.service
              function onServerChanged() {
                serverField.text=root.service.server
                userField.text=root.service.userName
                passwordField.text=""
              }
              function onUserNameChanged() {
                userField.text=root.service.userName
                passwordField.text=""
              }
            }

            Button {
              objectName: "finarchyLoginSignIn"
              text: root.service && root.service.loading ? "Signing in…" : qsTr("Sign in")
              enabled: !(root.service && root.service.loading)
              bordered: true
              onClicked: signIn()
            }
          }

          LocalHttpPrompt {
            id: httpPrompt
            objectName: "finarchyLoginHttpPrompt"
            parent: Controls.Overlay.overlay
            anchors.centerIn: parent
            onConfirmed: signInConfirmed()
          }

          function signIn() {
            if (!root.service) return
            if (root.service.loading) return
            var address = loginScreen.normalizedAddress
            if (address === "") { serverField.forceActiveFocus(); return }
            if (loginScreen.needsHttpConsent) {
              httpPrompt.address = address
              httpPrompt.open()
              return
            }
            submitSignIn(address)
          }

          function submitSignIn(address) {
            root.loginFailed = false
            root.loginError = ""
            root.service.login(address, userField.text, passwordField.text,
              function (ok, error) {
                if (ok) return
                root.showLoginFailure(error)
              })
          }

          // Runs only after the HTTP warning was accepted. The saved entry must
          // exist first so the backend can verify the address.
          function signInConfirmed() {
            if (!root.service) return
            var address = loginScreen.normalizedAddress
            var saved = loginScreen.savedAddress
            if (saved) {
              root.service.connectionRequest("edit", {
                id: saved.id,
                expectedName: saved.name,
                expectedUrl: saved.url,
                expectedAllowHttp: saved.allowHttp === true,
                name: saved.name,
                url: address,
                allowHttp: true
              }, function (ok) {
                if (!ok) { root.showLoginFailure(root.service.serverError); return }
                submitSignIn(address)
              })
              return
            }
            var host = address.replace(/^[a-z]+:\/\//i, "").split("/")[0]
            root.service.connectionRequest("add", { name: host, url: address, allowHttp: true }, function (ok) {
              if (!ok) { root.showLoginFailure(root.service.serverError); return }
              submitSignIn(address)
            })
          }
        }
      }

      Component {
        id: libraryScreen
        Library { service: root.service }
      }
      Component {
        id: homeScreen
        Home {
          service: root.service
          requestsOpen: requests.visible
          onShortcutsRequested: shortcutHelp.open()
          onRequestsRequested: requests.open()
        }
      }

      Component {id:searchScreen;SearchResults{service:root.service; panel:requests}}

      Component {
        id: detailScreen
        Details {
          service:root.service
          covered:accountMenu.visible || serverMenu.visible || notifications.visible || requests.visible ||
            downloadsDialog.visible || togetherDialog.visible || shortcutHelp.visible || !!root.pendingAccountNavigation
        }
      }

      Component {id:nextUpScreen;Rectangle{color:"black"}}
      Component {
        id: advancedPlayback
        AdvancedPlayer {
          service: root.service
          compact: root.pictureInPicture
          canPin: root.canPin
          onPipRequested: root.togglePip()
          fullscreen: root.playbackFullscreen
          onFullscreenRequested: root.togglePlaybackFullscreen()
        }
      }
      Component {
        id: playback
        Player {
          service: root.service
          compact: root.pictureInPicture
          canPin: root.canPin
          onPipRequested: root.togglePip()
          fullscreen: root.playbackFullscreen
          nextUpInset: root.service.nextUpOpen ? nextUpCard.height+Style.space(16) : 0
          onFullscreenRequested: root.togglePlaybackFullscreen()
        }
      }

    }
  }
  readonly property alias desktopPlayback:desktop
  DesktopPlayback {
    id:desktop
    service:root.service
    surface:window
    blocked:!!root.pendingAccountNavigation
    player:root.opened && !!root.service?.playing && ["finarchyPlayer","finarchyAdvancedPlayer"].includes(body.item?.objectName) ? body.item : null
  }
  PipWindow {
    id: pip
    onFailed: if (root.service) root.service.notice = qsTr("Could not pin this window. Playback continues here.")
  }
  Connections {
    target: root.service
    ignoreUnknownSignals: true
    function onDesktopControl(action) { root.desktopControl(action) }
  }
}
