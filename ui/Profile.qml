import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Dialogs
import QtCore
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"
import "settings" as Settings

Item {
  id: root
  objectName: "finarchyProfile"
  required property var service
  readonly property var profile: service.profileData || ({})
  readonly property var user: profile.user || ({})
  property int selectedTab: 0
  readonly property var sections: [qsTr("Your account"), qsTr("Password & security"), qsTr("Access & permissions"), qsTr("Shared account preferences"), qsTr("Display"), qsTr("Home"), qsTr("Playback"), qsTr("Subtitles"), qsTr("Controls"), qsTr("Performance")]
  readonly property string sectionTitle: sections[selectedTab]
  property string pendingKey: ""
  function jump(tab, key) {
    selectedTab = tab
    scroll.contentY = 0
    const identity = search.scope
    Qt.callLater(function() {
      if (!root || identity !== search.scope || tab !== selectedTab || !pane.item) return
      const target = key && preferencesEditor ? preferencesEditor.target(key) : null
      if (!target) { refreshButton.forceActiveFocus(); return }
      target.forceActiveFocus(Qt.TabFocusReason)
      const y = target.mapToItem(layout,0,0).y
      scroll.contentY = Math.max(0, Math.min(scroll.contentHeight-scroll.height, y-scroll.height/3))
    })
  }
  readonly property string sectionDescription: [qsTr("Your profile follows you across Jellyfin clients."), qsTr("Manage how you sign in, without leaving Finarchy."), qsTr("Review your access and protected account permissions."), qsTr("Stored Jellyfin preferences shared with compatible clients."), qsTr("Choose how media cards look in Finarchy."), qsTr("Choose the native Home sections you want to see."), qsTr("Set native starting volume and video framing."), qsTr("Choose subtitle languages, source priority and text appearance."), qsTr("Configure Finarchy's local keyboard and pointer behavior."), qsTr("Manage Home loading and the private artwork cache.")][selectedTab]
  property int pendingTab: 0
  property string pendingAction: ""
  property var leaveCallback: null
  property string confirmationText: ""
  property string imagePath: ""
  readonly property var passwordEditor: selectedTab === 1 && pane.item && pane.item.objectName === "finarchyProfilePassword" ? pane.item : null
  readonly property var policyEditor: selectedTab === 2 && pane.item && pane.item.objectName === "finarchyProfilePolicy" ? pane.item : null
  readonly property var preferencesEditor: selectedTab >= 3 && pane.item && (pane.item.objectName === "finarchyProfilePreferences" || pane.item.objectName === "finarchyNativePreferences") ? pane.item : null
  readonly property bool dirty: (!!passwordEditor && passwordEditor.dirty) || (!!policyEditor && policyEditor.dirty) || (!!preferencesEditor && preferencesEditor.dirty)

  function clearPasswords() { if (passwordEditor) passwordEditor.clear() }
  function confirm(action, message) {
    if (service.profileBusy) return
    pendingAction = action
    confirmationText = message
    confirmation.open()
  }
  function requestLeave(callback) {
    if (service.profileSaving) return
    if (dirty) { leaveCallback = callback; confirm("leave", qsTr("Discard unsaved profile changes and leave this page?")) }
    else { clearPasswords(); callback() }
  }
  function requestBack() {
    if (service.profileSaving) return
    if (dirty) confirm("back", qsTr("Discard unsaved profile changes and return to browsing?"))
    else service.closeProfile()
  }
  function requestTab(tab, key) {
    if (service.profileBusy) return
    if (dirty && tab !== selectedTab) {
      pendingTab = tab
      pendingKey = key || ""
      confirm("tab", qsTr("Discard unsaved profile changes and switch sections?"))
    } else jump(tab, key || "")
  }
  function reload() {
    if (dirty) confirm("reload", qsTr("Discard unsaved profile changes and reload your profile?"))
    else service.refreshProfile()
  }
  function completeConfirmation() {
    var action = pendingAction
    pendingAction = ""
    if (service.profileBusy) return
    if (action === "leave") {
      var callback = leaveCallback
      leaveCallback = null
      clearPasswords()
      if (callback) callback()
    }
    else if (action === "preferences" && preferencesEditor) preferencesEditor.submit()
    else if (action === "preferences.discard" && preferencesEditor) preferencesEditor.discard()
    else if (action === "policy" && policyEditor) policyEditor.submit()
    else if (action === "policy.discard" && policyEditor) policyEditor.discard()
    else if (action === "password" && passwordEditor) passwordEditor.submit()
    else if (action === "reset") { clearPasswords(); service.profileRequest("password.reset", {removePassword:true}) }
    else if (action === "delete") service.profileRequest("image.delete", {})
    else if (action === "upload") {
      var path = imagePath
      imagePath = ""
      service.profileRequest("image.upload", {path:path})
    } else if (action === "back") { clearPasswords(); service.closeProfile() }
    else if (action === "tab") { clearPasswords(); jump(pendingTab, pendingKey) }
    else if (action === "reload") { clearPasswords(); service.refreshProfile() }
  }

  Connections {
    target: root.service
    function onProfileErrorChanged() { if (root.service.profileError) scroll.contentY = 0 }
  }

  Column {
    id: toolbar
    z: 2
    width: parent.width
    spacing: Style.space(12)
    SettingsHeading {
      width: parent.width
      category: root.selectedTab >= 4 ? qsTr("ON THIS DEVICE") : qsTr("YOUR ACCOUNT")
      title: root.sectionTitle
      description: root.sectionDescription
    }
    Flow {
      width: parent.width; spacing: Style.space(10)
      Button { objectName: "profileBack"; text: qsTr("← Back to browsing"); enabled: !root.service.profileSaving; onClicked: root.requestBack() }
      Button { id: refreshButton; objectName: "profileRefresh"; text: qsTr("Refresh"); bordered: true; enabled: !root.service.profileBusy; onClicked: root.reload() }
      SettingsSearch {
        id: search
        width: parent.width >= Style.space(565) ? parent.width-Style.space(320) : parent.width
        availableHeight: Math.max(0,root.height-toolbar.height)
        enabled: !root.service.profileBusy && !!root.service.profileData
        profile: root.service.profileData
        scope: JSON.stringify([root.service.server,root.service.userId])
        sections: root.sections
        onChosen: (tab,key) => root.requestTab(tab,key)
        Shortcut {
          sequence: "Ctrl+F"
          enabled: search.enabled && !confirmation.visible
          onActivated: { search.forceActiveFocus(); search.selectAll() }
        }
      }
    }
  }
  Settings.Card {
    id: saveBar
    objectName: "profileSaveBar"
    anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
    visible: root.dirty && (!!root.preferencesEditor || !!root.policyEditor)
    padding: Style.space(16)
    spacing: Style.space(8)
    z: 1
    DetailText { text: root.service.profileSaving ? qsTr("Saving changes…") : qsTr("You have unsaved changes"); font.weight: Font.DemiBold }
    Flow {
      width: parent.width
      visible: !!root.preferencesEditor && root.preferencesEditor.canEdit
      spacing: Style.space(8)
      Button {
        objectName: "profileSavePreferences"
        text: qsTr("Save preferences")
        primary: true
        enabled: !!root.preferencesEditor && root.preferencesEditor.dirty && !root.service.profileBusy && !root.service.profilePreferencesNeedsRefresh
        onClicked: root.preferencesEditor.requestSave()
      }
      Button {
        objectName: "profileDiscardPreferences"
        text: qsTr("Discard changes")
        bordered: true
        enabled: !!root.preferencesEditor && root.preferencesEditor.dirty && !root.service.profileBusy
        onClicked: root.confirm("preferences.discard", qsTr("Discard your unsaved preference changes?"))
      }
    }
    Flow {
      width: parent.width
      visible: !!root.policyEditor && root.policyEditor.canEdit
      spacing: Style.space(8)
      Button {
        objectName: "profileSavePolicy"
        text: qsTr("Save permissions")
        primary: true
        enabled: !!root.policyEditor && root.policyEditor.dirty && !root.service.profileBusy
        onClicked: root.policyEditor.requestSave()
      }
      Button {
        objectName: "profileDiscardPolicy"
        text: qsTr("Discard changes")
        bordered: true
        enabled: !!root.policyEditor && root.policyEditor.dirty && !root.service.profileBusy
        onClicked: root.confirm("policy.discard",qsTr("Discard your unsaved permission changes?"))
      }
    }
  }
  Flickable {
    id: scroll
    anchors { left: parent.left; right: parent.right; top: toolbar.bottom; bottom: saveBar.visible ? saveBar.top : parent.bottom; topMargin: Style.space(16); bottomMargin: saveBar.visible ? Style.space(12) : 0 }
    contentWidth: width
    contentHeight: layout.height + Style.space(12)
    boundsBehavior: Flickable.StopAtBounds
    clip: true
    FastScroll { flickable: scroll }
    Column {
      id: layout
      width: scroll.width
      spacing: Style.space(16)
      DetailText { visible: root.service.profileBusy; text: qsTr("Working…") }
      DetailText { width: parent.width; visible: root.service.profileError !== ""; text: root.service.profileError; color: Commons.Color.urgent }
      DetailText { width: parent.width; visible: root.service.profileNotice !== ""; text: root.service.profileNotice }
      Loader {
        id: pane
        width: parent.width
        active: !!root.service.profileData
        enabled: !root.service.profileBusy
        sourceComponent: root.selectedTab === 0 ? overview : root.selectedTab === 1 ? passwords : root.selectedTab === 2 ? permissions : root.selectedTab === 3 ? preferences : nativePreferences
        onItemChanged: scroll.contentY = 0
      }
    }
  }

  Component {
    id: overview
    Settings.Card {
      id: accountCard
      spacing: Style.space(22)
      property bool expanded: false
      Row {
        width: parent.width
        spacing: Style.space(20)
        Rectangle {
          width: Style.space(112)
          height: width
          radius: width / 2
          color: Commons.Color.popups.background
          clip: true
          Image { id: avatar; objectName: "profileAvatar"; anchors.fill: parent; source: root.profile.imageUrl || ""; asynchronous: true; sourceSize.width: 224; fillMode: Image.PreserveAspectFit }
          DetailText { anchors.centerIn: parent; visible: avatar.status !== Image.Ready; text: String(root.user.Name || "?").slice(0,1).toUpperCase(); font.pixelSize: Style.space(40) }
        }
        Column {
          width: Math.max(0, parent.width - Style.space(132))
          spacing: Style.space(8)
          DetailText { width: parent.width; text: root.user.Name || ""; font.pixelSize: Style.space(24) }
          DetailText { text: root.profile.policy && root.profile.policy.IsAdministrator ? qsTr("Administrator") : qsTr("User") }
          DetailText { width: parent.width; text: root.profile.serverAddress || ""; color: Commons.Color.muted }
          Flow {
            width: parent.width
            spacing: Style.space(8)
            Button { text: root.profile.imageUrl ? qsTr("Replace picture") : qsTr("Add picture"); bordered: true; visible: root.profile.canEdit === true; onClicked: imagePicker.open() }
            Button { objectName: "profileDeleteImage"; text: qsTr("Delete picture"); bordered: true; visible: root.profile.canEdit === true && !!root.profile.imageUrl; onClicked: root.confirm("delete", qsTr("Delete your Jellyfin profile picture?")) }
          }
        }
      }
      DetailText { width: parent.width; visible: root.profile.canEdit !== true; text: qsTr("Your administrator has made profile preferences read-only."); color: Commons.Color.muted }
      Button { text: accountCard.expanded ? qsTr("Hide advanced account details ↑") : qsTr("Advanced account details ↓"); onClicked: accountCard.expanded = !accountCard.expanded }
      ProfileValues {
        width: parent.width
        visible: accountCard.expanded
        values: root.user
        preferredOrder: ["Name", "Id", "ServerName", "ServerId", "LastLoginDate", "LastActivityDate", "HasConfiguredPassword", "HasPassword", "EnableAutoLogin"]
      }
    }
  }
  Component { id: passwords; ProfilePassword { service: root.service; page: root } }
  Component { id: permissions; ProfilePolicy { service: root.service; page: root } }
  Component { id: preferences; ProfilePreferences { service: root.service; page: root } }
  Component { id: nativePreferences; NativePreferences { service: root.service; page: root; section: root.selectedTab } }
  FileDialog {
    id: imagePicker
    title: qsTr("Choose a profile picture")
    fileMode: FileDialog.OpenFile
    currentFolder: StandardPaths.writableLocation(StandardPaths.PicturesLocation)
    nameFilters: [qsTr("Images (*.png *.jpg *.jpeg *.webp *.gif)")]
    onAccepted: {
      var url = String(selectedFile)
      if (!url.startsWith("file:///")) { root.service.profileError = qsTr("Choose a local image file."); return }
      try { root.imagePath = decodeURIComponent(url.slice(7)) }
      catch (error) { root.service.profileError = qsTr("Invalid local file address."); return }
      root.confirm("upload", root.profile.imageUrl ? qsTr("Replace your Jellyfin profile picture with this image?") : qsTr("Upload this image as your Jellyfin profile picture?"))
    }
  }
  Controls.Dialog {
    id: confirmation
    objectName: "profileConfirmation"
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    width: Math.max(1, Math.min(root.width - Style.space(24), Style.space(480)))
    modal: true
    title: root.selectedTab >= 4 ? qsTr("Confirm Finarchy settings change") : qsTr("Confirm profile change")
    standardButtons: Controls.Dialog.Yes | Controls.Dialog.No
    closePolicy: Controls.Popup.CloseOnEscape
    contentItem: Controls.ScrollView {
      clip: true
      contentWidth: availableWidth
      implicitHeight: Math.min(root.height * 0.48, review.implicitHeight)
      DetailText { id: review; width: parent.width; wrapMode: Text.Wrap; text: root.confirmationText }
    }
    onAccepted: root.completeConfirmation()
    onRejected: { root.pendingAction = ""; root.imagePath = ""; root.leaveCallback = null }
  }
}
