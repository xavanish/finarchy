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
    focusTarget: reloadAction.enabled ? reloadAction : restartAction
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
        onClicked: root.trayAction("exit")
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
      if (root.service.playing) return root.safeTooltip("Playing: " + root.service.playing.title)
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
      else if (buttonCode === Qt.LeftButton) { contextMenu.close();root.openWindow() }
    }
  }
}
