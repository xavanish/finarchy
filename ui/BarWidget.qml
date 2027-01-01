import QtQuick
import Quickshell
import qs.Commons
import "theme" as Commons
import qs.Ui

// Left click toggles the window; right click exposes app-scoped actions.
// Never quit/restart the shared desktop shell from this plugin.
BarWidget {
  id: root

  moduleName: "io.github.xavanish.finarchy"

  readonly property var service: bar && bar.shell
    ? bar.shell.serviceFor("io.github.xavanish.finarchy") : null
  readonly property bool drawsIcon: !service || service.showBarIcon
  readonly property string serverName: service && service.serverBranding && service.serverBranding.name ? String(service.serverBranding.name) : "Finarchy"
  function safeTooltip(text) { return String(text).replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;") }

  function pushSettings() {
    if (service && typeof service.applySettings === "function") service.applySettings(settings)
  }
  onSettingsChanged: pushSettings()
  onServiceChanged: pushSettings()
  Component.onCompleted: pushSettings()

  function openWindow() {
    if (!bar || !bar.shell) return
    if (typeof bar.shell.toggle === "function")
      bar.shell.toggle("io.github.xavanish.finarchy", "{}")
  }

  readonly property var trayMenu: contextMenu
  readonly property var trayMenuItems: menuItems
  readonly property bool solo: !!service?.playing && !service.playing.together && !service.backendActionPending
  readonly property bool privateBar:service?.clientSettings?.privateBar===true
  readonly property var status:service?.playing && service.desktopStatus?.session===service.playing.playSessionId
    ? service.desktopStatus || null : null
  function clock(ms) {
    const seconds=Math.floor(ms/1000)
    return Math.floor(seconds/60)+":"+String(seconds%60).padStart(2,"0")
  }
  readonly property string progress:status ? (status.paused?qsTr("Paused"):qsTr("Playing"))+" · "+
    clock(status.position)+(status.duration>0?" / "+clock(status.duration):"")+(status.speed!==1?" · "+status.speed+"×":"") : ""
  function control(action) {
    contextMenu.close()
    if (solo && typeof service.desktopControl==="function") service.desktopControl(action)
  }
  function trayAction(action) {
    if (!["reload", "restart", "exit"].includes(action)) return
    contextMenu.close()
    if (!bar || !bar.shell || typeof bar.shell.summon !== "function") return
    if (action === "exit" && service && service.backendStopped) return
    bar.shell.summon(moduleName, JSON.stringify({trayAction:action}))
  }

  KeyboardPanel {
    id: contextMenu
    objectName: "finarchyTrayMenu"
    anchorItem: button
    bar: root.bar
    focusTarget: root.solo ? pauseAction : reloadAction.enabled ? reloadAction : restartAction
    contentWidth: Style.space(205)
    contentHeight: fittedContentHeight(menuItems.implicitHeight)
    Column {
      id: menuItems
      width: parent.width
      spacing: Style.space(4)
      Keys.onEscapePressed: contextMenu.close()
      Button {
        id: reloadAction
        objectName: "finarchyTrayReload"
        width: parent.width; text: qsTr("Reload"); leftAlign: true; focusable: true
        enabled: !root.service || (!root.service.backendStopped && !root.service.backendActionPending)
        tooltipText: qsTr("Reload Home and server branding")
        KeyNavigation.down: restartAction
        onClicked: root.trayAction("reload")
      }
      Button {
        id: restartAction
        objectName: "finarchyTrayRestart"
        width: parent.width; text: qsTr("Restart Finarchy"); leftAlign: true; focusable: true
        enabled: !root.service || !root.service.backendActionPending
        tooltipText: qsTr("Restart the Finarchy helper and open the window")
        KeyNavigation.up: reloadAction
        KeyNavigation.down: exitAction
        onClicked: root.trayAction("restart")
      }
      Button {
        id: exitAction
        objectName: "finarchyTrayExit"
        width: parent.width; text: qsTr("Quit Finarchy"); leftAlign: true; focusable: true
        enabled: !root.service || (!root.service.backendStopped && !root.service.backendActionPending)
        tooltipText: qsTr("Close Finarchy and stop its background helper")
        KeyNavigation.up: restartAction
        KeyNavigation.down: root.solo ? pauseAction : null
        onClicked: root.trayAction("exit")
      }
      Button {
        id: pauseAction
        objectName: "finarchyTrayPause"
        visible: root.solo
        width:parent.width; text:root.status ? (root.status.paused?qsTr("Resume"):qsTr("Pause")) : qsTr("Play / pause"); leftAlign:true; focusable:true
        KeyNavigation.up:exitAction
        KeyNavigation.down:muteAction
        onClicked:root.control("pause")
      }
      Button {
        id: muteAction
        objectName: "finarchyTrayMute"
        visible: root.solo
        width:parent.width; text:qsTr("Mute / unmute"); leftAlign:true; focusable:true
        KeyNavigation.up:pauseAction
        KeyNavigation.down:pipAction
        onClicked:root.control("mute")
      }
      Button {
        id: pipAction
        objectName: "finarchyTrayPip"
        visible: root.solo
        width:parent.width; text:qsTr("Toggle mini player"); leftAlign:true; focusable:true
        KeyNavigation.up:muteAction
        KeyNavigation.down:backAction.visible ? backAction : null
        onClicked:root.control("pip")
      }
      Button {
        id:backAction
        objectName:"finarchyTrayBack"
        visible:root.solo && !!root.status?.seekable
        width:parent.width; text:qsTr("Back %1 s").arg(root.service?.clientSettings?.seekBack || 15)
        leftAlign:true; focusable:true
        KeyNavigation.up:pipAction; KeyNavigation.down:forwardAction
        onClicked:root.control("back")
      }
      Button {
        id:forwardAction
        objectName:"finarchyTrayForward"
        visible:backAction.visible
        width:parent.width; text:qsTr("Forward %1 s").arg(root.service?.clientSettings?.seekForward || 15)
        leftAlign:true; focusable:true
        KeyNavigation.up:backAction
        onClicked:root.control("forward")
      }
      Column {
        visible:!!root.status
        width:parent.width; spacing:Style.space(4)
        DetailText {
          width:parent.width; maximumLineCount:1; elide:Text.ElideRight
          text:root.privateBar ? "Finarchy" : root.service?.playing?.title || "Finarchy"
          font.bold:true
        }
        DetailText {width:parent.width; text:root.progress}
        Rectangle {
          width:parent.width; height:Style.space(3); color:Commons.Color.settings.surface
          Rectangle {
            height:parent.height; color:Commons.Color.accent
            width:parent.width*(root.status?.duration>0 ? Math.min(1,root.status.position/root.status.duration) : 0)
          }
        }
      }
    }
  }

  visible: drawsIcon
  implicitWidth: drawsIcon ? button.implicitWidth : 0
  implicitHeight: drawsIcon ? button.implicitHeight : 0

  BarIconButton {
    id: button
    objectName: "finarchyBarButton"
    anchors.fill: parent
    bar: root.bar

    tooltipText: {
      if (!root.service) return "Finarchy"
      if (root.service.backendStopped) return qsTr("Finarchy — stopped")
      if (!root.service.ready) return "Finarchy — starting"
      if (!root.service.configured) return "Finarchy — sign in to your server"
      if (root.service.playing) return root.safeTooltip((root.privateBar?"Finarchy":root.service.playing.title || "Finarchy")+" — "+(root.progress || qsTr("Opening…")))
      if (root.privateBar) return "Finarchy"
      return root.safeTooltip(root.serverName + " — " + (root.service.userName || "Jellyfin"))
    }

    iconComponent: Component {
      Item {
        // The bar/tray always identifies Finarchy, never the connected server.
        FinarchyLogo {
          objectName: "finarchyBarLogo"
          anchors.centerIn: parent
          width: Style.bar.iconFont; height: width
        }
        Rectangle {
          objectName: "finarchyPlaybackIndicator"
          visible: !!root.service && root.service.playing !== null
          width: Style.space(5)
          height: width
          radius: width / 2
          color: Commons.Color.accent
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.rightMargin: -Style.space(1)
        }
      }
    }

    onPressed: function (buttonCode) {
      if (buttonCode === Qt.RightButton) contextMenu.open = !contextMenu.open
      else if (buttonCode === Qt.MiddleButton && root.solo) root.control("pause")
      else if (buttonCode === Qt.LeftButton) { contextMenu.close();root.openWindow() }
    }
  }
}
