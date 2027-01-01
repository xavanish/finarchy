import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Theme
import "theme/Contrast.js" as Contrast

Controls.Dialog {
  id: root
  objectName: "finarchyShortcutHelp"
  title: qsTr("Keyboard shortcuts")
  modal: true
  focus: true
  anchors.centerIn: parent
  width: Math.min(Style.space(690), parent.width - Style.space(24))
  height: Math.min(implicitHeight, parent.height - Style.space(24))
  padding: Style.space(18)

  // Place translucent popup colours over the app palette so cover art behind
  // the dialog does not affect the readability of its labels.
  readonly property color surfaceColor: Contrast.over(Theme.Color.popups.background, Theme.Color.background)
  readonly property color popupText: Theme.Color.popups.text
  readonly property color sectionColor: Contrast.mix(surfaceColor, popupText, 0.06)
  readonly property color keyColor: Contrast.mix(surfaceColor, popupText, 0.13)
  readonly property color titleInk: Contrast.readable(popupText, Theme.Color.foreground, surfaceColor, 4.5)
  readonly property color sectionInk: Contrast.readable(popupText, titleInk, sectionColor, 4.5)
  readonly property color keyInk: Contrast.readable(popupText, titleInk, keyColor, 4.5)
  readonly property color accentInk: Contrast.readable(Theme.Color.accent, sectionInk, sectionColor, 4.5)

  background: Rectangle {
    color: root.surfaceColor
    radius: Style.space(12)
    border.width: Style.space(1)
    border.color: Theme.Color.popups.border
  }

  header: RowLayout {
    spacing: Style.space(12)
    DetailText {
      Layout.fillWidth: true
      Layout.topMargin: Style.space(16)
      Layout.leftMargin: Style.space(18)
      text: root.title
      color: root.titleInk
      font.pixelSize: Style.space(22)
      font.bold: true
    }
    Controls.Button {
      id: closeButton
      Layout.topMargin: Style.space(16)
      Layout.rightMargin: Style.space(18)
      text: qsTr("Done")
      onClicked: root.close()
      contentItem: DetailText {
        text: closeButton.text
        color: closeButton.hovered || closeButton.down ? root.sectionInk : root.keyInk
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
      background: Rectangle {
        implicitWidth: Style.space(66)
        implicitHeight: Style.space(32)
        radius: Style.space(16)
        color: closeButton.hovered || closeButton.down ? root.sectionColor : root.keyColor
        border.width: closeButton.visualFocus ? Style.space(2) : 0
        border.color: root.titleInk
      }
    }
  }

  onOpened: closeButton.forceActiveFocus()

  Shortcut {
    enabled: root.opened
    autoRepeat: false
    sequences: ["?", "Return", "Enter"]
    onActivated: root.close()
  }

  contentItem: Controls.ScrollView {
    id: scroll
    clip: true
    contentWidth: availableWidth
    implicitHeight: sections.implicitHeight
    focusPolicy: contentHeight > height ? Qt.TabFocus : Qt.NoFocus
    Controls.ScrollBar.horizontal.policy: Controls.ScrollBar.AlwaysOff
    Controls.ScrollBar.vertical: Controls.ScrollBar {
      policy: Controls.ScrollBar.AsNeeded
      contentItem: Rectangle {
        implicitWidth: Style.space(4)
        radius: width / 2
        color: scroll.activeFocus ? root.titleInk : root.accentInk
      }
    }

    GridLayout {
      id: sections
      width: scroll.availableWidth
      columns: width >= Style.space(585) ? 2 : 1
      columnSpacing: Style.space(12)
      rowSpacing: Style.space(12)

      Repeater {
        model: [
          { title: qsTr("Navigation"), shortcuts: [
            { action: qsTr("Show or hide shortcuts"), keys: ["?"] },
            { action: qsTr("Move between controls"), keys: [qsTr("Tab"), qsTr("Shift+Tab")] },
            { action: qsTr("Submit a search"), keys: [qsTr("Enter")] },
            { action: qsTr("Go back or leave fullscreen"), keys: [qsTr("Esc")] }
          ] },
          { title: qsTr("Playback"), shortcuts: [
            { action: qsTr("Play or pause"), keys: [qsTr("Space")] },
            { action: qsTr("Picture-in-picture (solo playback)"), keys: ["Ctrl+P"] },
            { action: qsTr("Seek backward or forward"), keys: ["←", "→"] },
            { action: qsTr("Slower, faster, normal speed"), keys: ["[", "]", "\\"] },
            { action: qsTr("Set A, loop to B, clear loop"), keys: ["L"] },
            { action: qsTr("Skip intro or recap when offered"), keys: ["S"] }
          ] }
        ]
        Rectangle {
          required property var modelData
          Layout.fillWidth: true
          Layout.preferredWidth: 1
          Layout.alignment: Qt.AlignTop
          implicitHeight: shortcuts.implicitHeight + Style.space(24)
          color: root.sectionColor
          radius: Style.space(8)

          ColumnLayout {
            id: shortcuts
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Style.space(12) }
            spacing: Style.space(8)
            DetailText {
              text: modelData.title
              color: root.accentInk
              font.bold: true
            }
            Repeater {
              model: modelData.shortcuts
              RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Style.space(8)
                DetailText {
                  Layout.fillWidth: true
                  text: modelData.action
                  color: root.sectionInk
                }
                Repeater {
                  model: modelData.keys
                  Rectangle {
                    required property string modelData
                    implicitWidth: Math.max(Style.space(26), keyText.implicitWidth + Style.space(12))
                    implicitHeight: keyText.implicitHeight + Style.space(8)
                    radius: Style.space(4)
                    color: root.keyColor
                    DetailText {
                      id: keyText
                      anchors.centerIn: parent
                      text: modelData
                      color: root.keyInk
                      font.family: Style.fontFamily
                      font.pixelSize: Style.space(12)
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
