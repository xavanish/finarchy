import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

Column {
  id: root
  objectName: "finarchyMetadataEditor"
  required property var controller
  readonly property var service: controller.service
  property var draft: ({})
  property string original: ""
  property bool advanced: false
  property bool touched: false
  readonly property bool dirty: original !== "" && (touched || (advanced ? jsonEditor.text !== original : JSON.stringify(draft, null, 2) !== original))
  spacing: Style.space(12)
  function load() {
    if (!service.actionData.fields) return
    draft = Object.assign({}, service.actionData.fields)
    original = JSON.stringify(draft, null, 2)
    jsonEditor.text = original
    touched = false
  }
  function collectFields() {
    var fields = Object.assign({}, draft)
    for (var i = 0; i < commonFields.count; i++) {
      var field = commonFields.itemAt(i)
      var value = field.valueText
      if (field.modelData.numeric && value.trim() !== "") {
        if (!isFinite(Number(value))) { service.actionError = qsTr("Enter a valid number for %1.").arg(field.modelData.label); return null }
        value = Number(value)
      } else if (value.trim() === "" && field.modelData.key !== "Name") value = null
      fields[field.modelData.key] = value
    }
    for (var j = 0; j < listFields.count; j++) {
      var list = listFields.itemAt(j)
      fields[list.modelData.key] = list.valueText.split(",").map(v => v.trim()).filter(v => v !== "")
    }
    fields.Overview = overview.text
    fields.LockData = locked.checked
    return fields
  }
  function save() {
    var fields = advanced ? draft : collectFields()
    if (!fields) return
    if (advanced) {
      try { fields = JSON.parse(jsonEditor.text) }
      catch (error) { service.actionError = qsTr("Invalid metadata JSON: %1").arg(error); return }
    }
    controller.mutate("metadata.save", {fields: fields}, false, "")
  }
  Component.onCompleted: load()
  Connections { target: root.service; function onActionDataChanged() { root.load() } }
  Controls.CheckBox {
    text: qsTr("Advanced: edit all metadata fields as JSON")
    checked: root.advanced
    onToggled: {
      if (checked) {
        var fields = root.collectFields()
        if (!fields) { checked = false; return }
        root.draft = fields
        jsonEditor.text = JSON.stringify(fields, null, 2)
      }
      else {
        try { root.draft = JSON.parse(jsonEditor.text) }
        catch (error) { root.service.actionError = qsTr("Fix the metadata JSON before leaving the advanced editor."); checked = true; return }
      }
      root.advanced = checked
    }
  }
  Column {
    width: parent.width
    visible: !root.advanced
    spacing: Style.space(10)
    Repeater {
      id: commonFields
      model: [
        {key:"Name",label:qsTr("Title")}, {key:"OriginalTitle",label:qsTr("Original title")},
        {key:"ForcedSortName",label:qsTr("Sort title override (optional)")}, {key:"ProductionYear",label:qsTr("Production year"),numeric:true},
        {key:"OfficialRating",label:qsTr("Content rating")}, {key:"CustomRating",label:qsTr("Custom rating")},
        {key:"CommunityRating",label:qsTr("Community rating"),numeric:true}, {key:"CriticRating",label:qsTr("Critic rating"),numeric:true},
        {key:"PremiereDate",label:qsTr("Premiere date (ISO 8601)")}, {key:"EndDate",label:qsTr("End date (ISO 8601)")},
        {key:"IndexNumber",label:qsTr("Episode/season number"),numeric:true}, {key:"ParentIndexNumber",label:qsTr("Parent season number"),numeric:true},
        {key:"PreferredMetadataLanguage",label:qsTr("Metadata language")}, {key:"PreferredMetadataCountryCode",label:qsTr("Metadata country")}
      ]
      Column {
        required property var modelData
        property alias valueText: fieldInput.text
        width: parent.width
        spacing: Style.space(4)
        DetailText { text: modelData.label }
        Controls.TextField {
          id: fieldInput
          objectName: "metadataField_" + modelData.key
          width: parent.width
          text: root.draft[modelData.key] === null || root.draft[modelData.key] === undefined ? "" : String(root.draft[modelData.key])
          onTextEdited: root.touched = true
        }
      }
    }
    DetailText { text: qsTr("Overview") }
    Controls.TextArea {
      id: overview
      width: parent.width
      text: root.draft.Overview || ""
      wrapMode: TextEdit.Wrap
      textFormat: TextEdit.PlainText
      onTextChanged: if (activeFocus) root.touched = true
    }
    Repeater {
      id: listFields
      model: [{key:"Genres",label:qsTr("Genres (comma separated)")},{key:"Tags",label:qsTr("Tags (comma separated)")},{key:"Taglines",label:qsTr("Taglines (comma separated)")}]
      Column {
        required property var modelData
        property alias valueText: listInput.text
        width: parent.width
        DetailText { text: modelData.label }
        Controls.TextField {
          id: listInput
          objectName: "metadataList_" + modelData.key
          width: parent.width
          text: (root.draft[modelData.key] || []).join(", ")
          onTextEdited: root.touched = true
        }
      }
    }
    Controls.CheckBox { id: locked; text: qsTr("Lock metadata against automatic updates"); checked: root.draft.LockData === true; onToggled: root.touched = true }
    DetailText { width: parent.width; text: qsTr("Provider IDs, cast, studios, individual locked fields, and other metadata are available in the advanced editor.") }
  }
  Controls.TextArea {
    id: jsonEditor
    width: parent.width
    visible: root.advanced
    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    font.family: Style.fontFamily
    selectByMouse: true
    onTextChanged: if (activeFocus) root.touched = true
  }
}
