import QtQuick
import qs.Commons
import "theme" as Commons

Column {
  id: root
  objectName: "finarchyProfilePreferences"
  required property var service
  required property var page
  readonly property var original: service.profileData ? service.profileData.configuration || ({}) : ({})
  readonly property bool canEdit: !!service.profileData && service.profileData.canEdit === true
  readonly property var descriptors: canEdit && service.profileData ? service.profileData.configurationFields || [] : []
  property int revision: 0
  readonly property bool dirty: {
    var changed = revision
    for (var i=0;i<fields.count;i++) { var field=fields.itemAt(i); if(field && field.changed) return true }
    return false
  }
  readonly property var readOnlyValues: {
    var result = Object.assign({}, original)
    for (var i=0;i<descriptors.length;i++) delete result[descriptors[i].key]
    return result
  }
  spacing: Style.space(14)
  function target(key) { return fields.target(key) }
  function changes() {
    var patch = {}
    try {
      for(var i=0;i<fields.count;i++) {
        var field=fields.itemAt(i)
        if(!field || !field.changed) continue
        var key=field.descriptor.key, value=field.collect()
        if(field.descriptor.kind === "list" && (!Array.isArray(value) || value.length>128 || value.some(v=>typeof v!=="string" || !/^[A-Za-z0-9_-]{1,128}$/.test(v)))) throw new Error(qsTr("Enter a JSON array of up to 128 library IDs."))
        if(field.descriptor.kind === "text" && !/^[A-Za-z-]{0,32}$/.test(value)) throw new Error(qsTr("Enter a language code such as ell or eng, or leave it empty."))
        if(JSON.stringify(value)!==JSON.stringify(original[key])) patch[key]=value
      }
    } catch(error) { service.profileError=qsTr("Invalid preference: %1").arg(error.message); return null }
    if(!Object.keys(patch).length) { service.profileError=qsTr("No preference changes to save."); return null }
    service.profileError=""
    return patch
  }
  function requestSave() {
    if(!canEdit || service.profileBusy || service.profilePreferencesNeedsRefresh) return
    var patch=changes()
    if(patch) page.confirm("preferences",qsTr("Save %1 stored preference change(s) to your Jellyfin account? Other clients may use these settings. Finarchy does not yet apply every stored playback preference.").arg(Object.keys(patch).length) + fields.summary(patch))
  }
  function submit() {
    if(!canEdit || service.profilePreferencesNeedsRefresh) return
    var patch=changes()
    if(patch) service.profileRequest("configuration.save",{changes:patch,expected:original})
  }
  function discard() {
    for(var i=0;i<fields.count;i++) { var field=fields.itemAt(i); if(field) field.reset() }
    service.profileError=""
  }
  DetailText { text: qsTr("Stored Jellyfin preferences"); font.pixelSize: Style.space(20) }
  DetailText {
    width: parent.width
    text: root.canEdit ? qsTr("These are server-stored preferences for your account, not a promise that Finarchy implements each setting. Language codes: ell = Greek, eng = English. Library lists affect organization, not access permissions. Password-related and unsupported fields remain read-only.") : qsTr("Your administrator has made stored preferences read-only.")
    color: Commons.Color.muted
  }
  DetailText { width: parent.width; visible: root.service.profilePreferencesNeedsRefresh; text: qsTr("Refresh your profile before saving again; the last result may be uncertain or stale."); color: Commons.Color.urgent }
  SettingsFieldGrid {
    id: fields
    width: parent.width
    descriptors: root.descriptors
    values: root.original
    onFieldChanged: root.revision++
  }
  ProfileValues { width: parent.width; values: root.readOnlyValues }
}
