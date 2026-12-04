import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import "theme/Contrast.js" as Contrast
import qs.Ui

Rectangle {
  id: root
  required property var service
  property string recoveryAction: ""
  readonly property bool attentionRequired: !!service && (!!service.playbackSyncError || service.playbackRecoveryCount > 0)
  readonly property color surface: Qt.rgba(Commons.Color.popups.background.r, Commons.Color.popups.background.g, Commons.Color.popups.background.b, 1)
  // Leave headroom for QColor channel rounding when the theme needs adjustment.
  readonly property color messageColor: Contrast.readable(Commons.Color.popups.text, Commons.Color.foreground, color, 5.2)
  visible: !!service && service.configured && (attentionRequired || service.playbackSyncPending)
  implicitHeight: visible ? content.implicitHeight + Style.space(28) : 0
  height: implicitHeight
  color: attentionRequired ? Qt.tint(surface, Qt.alpha(Commons.Color.accent, 0.18)) : surface
  border.color: Commons.Color.accent
  border.width: attentionRequired ? Style.space(2) : 0
  radius: attentionRequired ? Style.cornerRadius : 0

  // The card is not dismissible by clicking through it. Recovery still requires
  // the existing explicit Retry/Discard confirmation; never auto-replay a save.
  MouseArea {
    anchors.fill: parent
    onPressed: mouse => { mouse.accepted = true }
    onWheel: wheel => { wheel.accepted = true }
  }
  Flickable {
    id: viewport
    objectName: "finarchyProgressWarningViewport"
    anchors { fill: parent; margins: Style.space(14) }
    contentHeight: content.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    Column {
      id: content
      width: viewport.width
      spacing: Style.space(10)
      DetailText {
        objectName: "finarchyProgressWarningTitle"
        width: parent.width
        visible: root.attentionRequired
        text: qsTr("Unsynced watch progress")
        color: root.messageColor
        font.pixelSize: Style.space(19)
        font.bold: true
      }
      DetailText {
        objectName: "finarchyProgressWarningMessage"
        width: parent.width
        text: root.service.playbackSyncError || (root.service.playbackRecoveryCount > 0
          ? qsTr("Unsynced watch progress was recovered locally. Retry only if you have not continued watching on another device; otherwise discard it.")
          : qsTr("Saving watch progress to Jellyfin…"))
        color: root.service.playbackSyncError ? Contrast.readable(Commons.Color.urgent, root.messageColor, root.color, 5.2) : root.messageColor
      }
      Flow {
        width: parent.width
        spacing: Style.space(8)
        visible: root.service.playbackRecoveryCount > 0
        Button { objectName: "finarchyRecoveryRetry"; text: qsTr("Retry recovered progress"); bordered: true; enabled: !root.service.playing; onClicked: {root.recoveryAction="retry";confirmation.open()} }
        Button { objectName: "finarchyRecoveryDiscard"; text: qsTr("Discard local checkpoints"); bordered: true; enabled: !root.service.playing; onClicked: {root.recoveryAction="discard";confirmation.open()} }
      }
    }
    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
  }
  Controls.Dialog {
    id: confirmation
    objectName: "finarchyPlaybackRecoveryConfirmation"
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    modal: true
    width: Math.min(Style.space(520),parent ? parent.width-Style.space(32) : Style.space(520))
    standardButtons: Controls.Dialog.Yes | Controls.Dialog.Cancel
    contentItem: DetailText {
      text: root.recoveryAction === "retry"
        ? qsTr("Send recovered progress to Jellyfin? This may replace newer watch progress from another device. Only retry if this local progress is the one you want to keep.")
        : qsTr("Discard the unsynced local playback checkpoints? This does not change the watch history already saved on Jellyfin.")
    }
    onAccepted: root.service.recoverPlayback(root.recoveryAction)
  }
}
