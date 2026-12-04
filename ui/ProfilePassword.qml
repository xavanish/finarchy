import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings" as Settings

Settings.Card {
  id: root
  objectName: "finarchyProfilePassword"
  required property var service
  required property var page
  readonly property var profileData: service.profileData || ({})
  readonly property bool dirty: current.text !== "" || password.text !== "" || repeat.text !== ""
  spacing: Style.space(12)
  function clear() { current.text = ""; password.text = ""; repeat.text = "" }
  function validate() {
    if (profileData.requiresCurrentPassword && current.text === "") { service.profileError = qsTr("Enter your current password."); return false }
    if (password.text === "") { service.profileError = qsTr("Enter a new password."); return false }
    if (password.text !== repeat.text) { service.profileError = qsTr("The new passwords do not match."); return false }
    service.profileError = ""
    return true
  }
  function requestSave() { if (validate()) page.confirm("password", qsTr("Change your Jellyfin account password? Other devices may be signed out; this session is normally kept.")) }
  function focusPassword() { if (profileData.canEdit) { if (current.visible) current.forceActiveFocus(); else password.forceActiveFocus() } }
  Component.onCompleted: Qt.callLater(root.focusPassword)
  function submit() {
    if (!validate()) return
    var args = {currentPassword:current.text, newPassword:password.text, confirmPassword:repeat.text}
    clear()
    service.profileRequest("password.change", args)
  }
  DetailText { text: qsTr("Password"); font.pixelSize: Style.space(22) }
  DetailText {
    width: parent.width
    visible: !root.profileData.canEdit
    text: qsTr("Your Jellyfin policy does not allow changing profile preferences. Contact your administrator.")
  }
  Column {
    width: Math.min(parent.width, Style.space(520))
    visible: root.profileData.canEdit === true
    spacing: Style.space(10)
    DetailText { visible: root.profileData.requiresCurrentPassword; text: qsTr("Current password") }
    Controls.TextField {
      id: current
      maximumLength: 1024
      onAccepted: password.forceActiveFocus()
      objectName: "profileCurrentPassword"
      width: parent.width
      visible: root.profileData.requiresCurrentPassword
      echoMode: TextInput.Password
      inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
      selectByMouse: true
    }
    DetailText { text: qsTr("New password") }
    Controls.TextField {
      id: password
      maximumLength: 1024
      onAccepted: repeat.forceActiveFocus()
      objectName: "profileNewPassword"
      width: parent.width
      echoMode: TextInput.Password
      inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
      selectByMouse: true
    }
    DetailText { text: qsTr("Confirm new password") }
    Controls.TextField {
      id: repeat
      maximumLength: 1024
      onAccepted: root.requestSave()
      objectName: "profileConfirmPassword"
      width: parent.width
      echoMode: TextInput.Password
      inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
      selectByMouse: true
    }
    DetailText {
      width: parent.width
      color: Commons.Color.muted
      text: qsTr("Changes your Jellyfin account password on the server. Password fields are cleared when submitted or when you leave this page.")
    }
    Button {
      objectName: "profileSavePassword"
      text: qsTr("Save password")
      bordered: true
      enabled: !root.service.profileBusy
      onClicked: root.requestSave()
    }
    Button {
      objectName: "profileResetPassword"
      visible: root.profileData.canResetPassword === true
      text: qsTr("Reset / remove password")
      bordered: true
      enabled: !root.service.profileBusy
      onClicked: root.page.confirm("reset", qsTr("This resets your account to having NO password. It does not send a password-reset email. Your account may be accessible without a password. Continue?"))
    }
  }
}
