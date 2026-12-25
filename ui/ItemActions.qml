import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Dialogs as Dialogs
import QtCore
import qs.Commons
import "theme" as Commons
import qs.Ui

Item {
  id: root
  objectName: "finarchyItemActionController"
  required property var service
  readonly property string mode: service ? String(service.actionMode || "") : ""
  readonly property var activeEditor: content.item
  readonly property var entry: service && service.actionItem ? service.actionItem : ({})
  readonly property var titles: ({collection: qsTr("Add to collection"), playlist: qsTr("Add to playlist"), download: qsTr("Download"), link: qsTr("Copy Jellyfin Link"), delete: qsTr("Delete media"), metadata: qsTr("Edit metadata"), images: qsTr("Edit images"), subtitles: qsTr("Edit subtitles"), identify: qsTr("Identify"), info: qsTr("Media Info"), refresh: qsTr("Refresh metadata")})
  property var pendingConfirmation: null
  property string confirmationText: ""
  property string confirmationItemId: ""
  property string confirmationMode: ""
  property string fileIntent: ""
  property string fileItemId: ""
  property var fileArgs: ({})

  function confirm(message, callback) {
    confirmationText = message
    confirmationItemId = String(entry.id || "")
    confirmationMode = mode
    pendingConfirmation = callback
    confirmation.open()
  }
  function cancel() {
    if (mode === "metadata" && content.item && content.item.dirty) {
      confirm(qsTr("Discard your unsaved metadata edits?"), function() { root.service.closeItemAction() })
    } else service.closeItemAction()
  }
  function mutate(action, args, keepOpen, reload) {
    service.actionRequest(action, Object.assign({}, args || {}, {confirmed: true}), function(result) {
      if (action === "delete") root.service.homeView()
      root.service.actionSaved(action === "download" ? qsTr("Download started.") : qsTr("Changes saved."), keepOpen)
      if (keepOpen && reload) root.service.actionRequest(reload, {})
    })
  }
  function pickFile(intent, args) {
    fileIntent = intent
    fileItemId = entry.id
    fileArgs = args || ({})
    upload.open()
  }
  function localPath(url) {
    var value = String(url)
    if (value.indexOf("file:///") !== 0) return ""
    return decodeURIComponent(value.slice(7))
  }
  Connections {
    target: root.service
    function onActionModeChanged() {
      if (root.mode === "") {
        root.pendingConfirmation = null
        confirmation.close()
        upload.close()
        save.close()
      }
      if (root.mode === "download") {
        var name = String(root.entry.name || root.entry.title || "video").replace(/[\\/:*?"<>|]/g, "_")
        var ext = String(root.entry.container || "mkv").replace(/[^a-zA-Z0-9]/g, "")
        save.currentFile = "file://" + StandardPaths.writableLocation(StandardPaths.DownloadLocation) + "/" + encodeURIComponent(name + "." + ext)
        Qt.callLater(function() { if (root.mode === "download") save.open() })
      }
    }
  }
  Dialogs.FileDialog {
    id: save
    title: qsTr("Save media download")
    fileMode: Dialogs.FileDialog.SaveFile
    onAccepted: root.mutate("download", {path: root.localPath(selectedFile), overwrite: true}, false, "")
    onRejected: root.service.closeItemAction()
  }
  Dialogs.FileDialog {
    id: upload
    title: root.fileIntent === "images" ? qsTr("Choose an image") : qsTr("Choose a subtitle file")
    fileMode: Dialogs.FileDialog.OpenFile
    nameFilters: root.fileIntent === "images" ? [qsTr("Images (*.jpg *.jpeg *.png *.webp *.gif)")] : [qsTr("Subtitles (*.srt *.vtt *.ass *.ssa *.sub)")]
    onAccepted: {
      if (root.entry.id !== root.fileItemId || root.mode !== root.fileIntent) return
      var args = Object.assign({}, root.fileArgs, {path: root.localPath(selectedFile)})
      root.confirm(root.fileIntent === "images" ? qsTr("Upload this image to Jellyfin? Existing artwork of the selected type may be replaced.") : qsTr("Upload this subtitle file to Jellyfin?"), function() { root.mutate(root.fileIntent + ".upload", args, true, root.fileIntent + ".get") })
    }
  }
  Controls.Dialog {
    id: confirmation
    objectName: "finarchyItemActionConfirmation"
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(Style.space(500), parent ? parent.width - Style.space(40) : Style.space(500))
    modal: true
    title: qsTr("Confirm action")
    standardButtons: Controls.Dialog.Yes | Controls.Dialog.No
    contentItem: DetailText { text: root.confirmationText }
    onAccepted: {
      var callback = root.pendingConfirmation
      root.pendingConfirmation = null
      if (callback && String(root.entry.id || "") === root.confirmationItemId && root.mode === root.confirmationMode) callback()
    }
    onRejected: root.pendingConfirmation = null
  }
  Controls.Popup {
    id: panel
    objectName: "finarchyItemActions"
    parent: Controls.Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(Style.space(840), parent ? parent.width - Style.space(32) : Style.space(840))
    modal: true
    focus: true
    closePolicy: Controls.Popup.NoAutoClose
    visible: root.mode !== "" && root.mode !== "download"
    padding: Style.space(18)
    background: Rectangle { color: Commons.Color.background; border.color: Commons.Color.muted; radius: Style.cornerRadius }
    contentItem: Column {
      focus: true
      Keys.onEscapePressed: event => { if (!root.service.actionLoading) root.cancel(); event.accepted = true }
      spacing: Style.space(12)
      DetailText { width: parent.width; text: root.titles[root.mode] || root.mode; font.pixelSize: Style.space(22); font.bold: true }
      DetailText { width: parent.width; text: root.entry.name || root.entry.title || ""; color: Commons.Color.muted }
      DetailText { visible: !!root.service && !!root.service.actionLoading; text: qsTr("Working…") }
      DetailText { width: parent.width; visible: !!root.service && !!root.service.actionError; text: root.service ? root.service.actionError || "" : ""; color: Commons.Color.urgent }
      Controls.ScrollView {
        id: scroll
        width: parent.width
        height: Math.min(content.implicitHeight, Math.max(Style.space(80), (panel.parent ? panel.parent.height : Style.space(760)) - Style.space(260)))
        contentWidth: availableWidth
        contentHeight: content.implicitHeight
        clip: true
        Loader {
          id: content
          width: scroll.availableWidth
          active: root.mode !== "" && root.mode !== "download"
          enabled: !!root.service && !root.service.actionLoading
          sourceComponent: root.mode === "metadata" ? metadata : root.mode === "images" ? images
            : root.mode === "subtitles" ? subtitles : root.mode === "identify" ? identify
            : root.mode === "collection" || root.mode === "playlist" ? destination : simple
        }
      }
      Flow {
        width: parent.width
        spacing: Style.space(8)
        Button {
          text: qsTr("Save metadata")
          bordered: true
          visible: root.mode === "metadata"
          enabled: root.mode === "metadata" && !root.service.actionLoading && !!content.item && content.item.original !== ""
          onClicked: content.item.save()
        }
        Button { text: root.mode === "metadata" ? qsTr("Cancel") : qsTr("Close"); bordered: true; enabled: !root.service || !root.service.actionLoading; onClicked: root.cancel() }
      }
    }
  }
  Component { id: metadata; ActionMetadata { controller: root } }
  Component { id: images; ActionImages { controller: root } }
  Component { id: subtitles; ActionSubtitles { controller: root } }
  Component { id: identify; ActionIdentify { controller: root } }
  Component { id: destination; ActionDestination { controller: root } }
  Component { id: simple; ActionSimple { controller: root } }
}
