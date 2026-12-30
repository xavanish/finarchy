import QtQuick
import qs.Commons
import "theme" as Commons

Column {
  id: root
  objectName: "finarchyProfilePolicy"
  required property var service
  required property var page
  readonly property var original: service.profileData ? service.profileData.policy || ({}) : ({})
  readonly property bool canEdit: !!service.profileData && service.profileData.canEditPolicy === true
  property int revision: 0
  readonly property bool dirty: {
    var changed=revision
    for(var i=0;i<fields.count;i++){var field=fields.itemAt(i);if(field&&field.changed)return true}
    return false
  }
  spacing: Style.space(14)
  function changes() {
    var result={}
    try {
      for(var i=0;i<fields.count;i++) {
        var field=fields.itemAt(i)
        if(!field || !field.changed) continue
        var value=field.collect()
        if(JSON.stringify(value)!==JSON.stringify(original[field.descriptor.key]===undefined?null:original[field.descriptor.key])) result[field.descriptor.key]=value
      }
    } catch(error) { service.profileError=qsTr("Invalid permission value: %1").arg(error.message); return null }
    if(Object.keys(result).length===0){service.profileError=qsTr("No permission changes to save.");return null}
    service.profileError=""
    return result
  }
  function requestSave() {
    if(!canEdit || service.profileBusy) return
    var patch=changes()
    if(patch) page.confirm("policy",qsTr("Save %1 permission change(s) to your Jellyfin account? Access restrictions may affect playback or signing in. Your own administrator access and active-account status remain protected.").arg(Object.keys(patch).length) + fields.summary(patch))
  }
  function submit() {
    if(!canEdit) return
    var patch=changes()
    if(patch) service.profileRequest("policy.save",{changes:patch,expected:original})
  }
  function discard() {
    for(var i=0;i<fields.count;i++){var field=fields.itemAt(i);if(field)field.reset()}
    service.profileError=""
  }
  DetailText { text: qsTr("Permissions and access policy"); font.pixelSize: Style.space(20) }
  DetailText {
    width: parent.width
    text: root.canEdit ? qsTr("Administrator editing: changes apply to your currently signed-in account only. Save requires confirmation. Your own admin/disabled flags, authentication providers, and server-managed login count are protected here.")
      : qsTr("Read-only account policy. Only administrators can edit permissions.")
    color: Commons.Color.muted
  }
  ProfileValues {
    width: parent.width
    visible: !root.canEdit
    values: root.canEdit ? ({}) : root.original
    preferredOrder: ["IsAdministrator","IsDisabled","IsHidden","EnableUserPreferenceAccess","EnableMediaPlayback","EnableContentDownloading","EnableContentDeletion"]
  }
  SettingsFieldGrid {
    id: fields
    width: parent.width
    descriptors: root.canEdit && root.service.profileData ? root.service.profileData.policyFields || [] : []
    values: root.original
    onFieldChanged: root.revision++
  }
}
