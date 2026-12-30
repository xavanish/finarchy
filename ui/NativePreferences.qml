import QtQuick
import qs.Commons
import "theme" as Commons
import "settings"
import "HomeLayout.js" as HomeLayout

Column {
  id: root
  objectName: "finarchyNativePreferences"
  required property var service
  required property var page
  required property int section
  readonly property var original: service.profileData ? service.profileData.clientSettings || ({}) : ({})
  readonly property bool canEdit: !!service.profileData && !!service.profileData.clientSettings && !service.profileData.clientSettingsError
  readonly property var descriptors: canEdit ? (service.profileData.clientSettingsFields || []).filter(field => field.section === section
    && (field.key!=="continueFirst" || !HomeLayout.custom(original))) : []
  property int revision: 0
  function appearanceField(field) {
    return ["subtitleSize","subtitleColor","subtitleBackground","subtitleBold","subtitlePosition"].includes(field.key)
  }
  function target(key) {
    if (key === "clearArtCache") return clearCache
    if (key === "subtitleTiming") return timing
    if (key === "homeOrder") return homeOrder.firstButton
    return general.target(key) || appearance.target(key)
  }
  QtObject {
    id: fields
    readonly property int count: general.count + appearance.count
    function itemAt(index) {
      return index < general.count ? general.itemAt(index) : appearance.itemAt(index-general.count)
    }
  }
  readonly property bool dirty: {
    var changed = revision
    if(section===5 && homeOrder.dirty)return true
    for (var i=0;i<fields.count;i++) if(fields.itemAt(i) && fields.itemAt(i).changed) return true
    return false
  }
  readonly property var preview: {
    var changed = revision, values = Object.assign({},original)
    try { for(var i=0;i<fields.count;i++) { var field=fields.itemAt(i); if(field) values[field.descriptor.key]=field.collect() } } catch(error) {}
    return values
  }
  spacing: Style.space(14)
  function changes() {
    var patch = {}
    try {
      for(var i=0;i<fields.count;i++) {
        var field=fields.itemAt(i)
        if(field && field.changed) patch[field.descriptor.key]=field.collect()
      }
    } catch(error) { service.profileError=String(error.message);return null }
    if(section===5 && homeOrder.dirty)patch.homeOrder=homeOrder.rows.slice()
    if(!Object.keys(patch).length) {service.profileError=qsTr("No Finarchy changes to save.");return null}
    service.profileError=""
    return patch
  }
  function requestSave() {
    if(!canEdit || service.profileBusy || service.profilePreferencesNeedsRefresh) return
    var patch=changes()
    if (!patch) return
    const order = patch.homeOrder ? "\n• " + qsTr("Home row order") + ": " + patch.homeOrder.map(key=>HomeLayout.title(key)).join(" → ") : ""
    page.confirm("preferences",qsTr("Save %1 Finarchy-only setting(s) on this device for this server and account? Jellyfin and other clients will not be changed.").arg(Object.keys(patch).length)
                 + general.summary(patch) + appearance.summary(patch) + order)
  }
  function submit() {
    if(!canEdit || service.profilePreferencesNeedsRefresh) return
    var patch=changes()
    if(patch) service.profileRequest("client.save",{changes:patch,expected:original})
  }
  function discard() {
    homeOrder.reset()
    for(var i=0;i<fields.count;i++) if(fields.itemAt(i)) fields.itemAt(i).reset()
    service.profileError=""
  }
  Card {
    width: parent.width; padding: Style.space(16); spacing: Style.space(6); inset: true
    DetailText { width: parent.width; text: qsTr("Finarchy only · this device, server and account"); color: Commons.Color.settings.highlight; font.weight: Font.DemiBold }
    DetailText { width: parent.width; text: qsTr("These settings don’t change other Jellyfin clients. Appearance follows your Omarchy theme."); color: Commons.Color.settings.subtle }
  }
  DetailText { width: parent.width; visible: !!root.service.profileData && !!root.service.profileData.clientSettingsError; text: root.service.profileData ? String(root.service.profileData.clientSettingsError || "") : ""; color: Commons.Color.urgent }
  DetailText { width: parent.width; visible: root.service.profilePreferencesNeedsRefresh; text: qsTr("Refresh successfully before saving again; the last result may be uncertain or stale."); color: Commons.Color.urgent }
  Card {
    visible:root.section===9
    width:parent.width; padding:Style.space(16); spacing:Style.space(8); inset:true
    property string report:""
    id:cacheCard
    function inspect(clear){
      root.service.call("artCache",{clear:clear},function(result,error){
        if(!cacheCard)return
        cacheCard.report=error || (clear ? qsTr("Artwork cache cleared.") :
          qsTr("%1 images · %2 MiB memory · %3 MiB disk · %4 hits · %5 misses · last Home: %6 ms")
          .arg(result.entries).arg((result.memory/1048576).toFixed(1)).arg((result.disk/1048576).toFixed(1))
          .arg(result.hits).arg(result.misses).arg(root.service.homeMs))
      })
    }
    DetailText {width:parent.width; text:qsTr("Tagged images expire after 15 minutes. Disk overflow is temporary. Set a limit to zero to disable that tier. Clearing the cache leaves downloads and displayed images intact.")}
    Button {id:clearCache; objectName:"clearArtCache"; text:qsTr("Clear artwork cache"); bordered:true; onClicked:cacheCard.inspect(true)}
    Button {objectName:"inspectArtCache"; visible:root.original.performanceStats===true; text:qsTr("Show cache statistics"); bordered:true; onClicked:cacheCard.inspect(false)}
    DetailText {width:parent.width; visible:!!text; text:cacheCard.report}
  }
  DetailText { visible: root.section===7; text: qsTr("Language and track selection"); font.bold: true }
  SettingsFieldGrid {
    id: general
    width: parent.width
    descriptors: root.descriptors.filter(field => !root.appearanceField(field))
    values: root.original
    onFieldChanged: root.revision++
  }
  DetailText {
    id: timing
    visible: root.section===7
    width: parent.width
    activeFocusOnTab: true
    color: activeFocus ? Commons.Color.settings.highlight : Commons.Color.settings.text
    text: qsTr("Timing and second subtitle\nOpen Playback settings while watching. Size and primary delay apply to this title. Choose a primary track and another online text track to enable a second subtitle for this session. Offline playback uses one saved track.")
  }
  DetailText { visible: root.section===7; text: qsTr("Text appearance"); font.bold: true }
  SettingsFieldGrid {
    id: appearance
    width: parent.width
    descriptors: root.descriptors.filter(field => root.appearanceField(field))
    values: root.original
    onFieldChanged: root.revision++
  }
  HomeOrder {
    id:homeOrder
    visible:root.section===5&&root.canEdit
    width:general.columnWidth
    original:root.original
  }
  Rectangle {
    objectName: "finarchySubtitlePreview"
    visible: root.section === 7
    width: parent.width; height: Style.space(150)
    radius: Style.space(10); color: "#24354a"
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      y: root.preview.subtitlePosition === "Top" ? Style.space(16) : parent.height-height-Style.space(16)
      width: Math.min(parent.width-Style.space(24),caption.implicitWidth+Style.space(24))
      height: caption.implicitHeight+Style.space(12)
      color: root.preview.subtitleBackground === "None" ? "transparent" : root.preview.subtitleBackground === "Opaque" ? "#000000" : "#99000000"
      DetailText {
        id: caption
        objectName: "finarchySubtitlePreviewText"
        anchors.centerIn: parent
        width: Math.min(implicitWidth,parent.width-Style.space(24))
        text: qsTr("Subtitle preview — Γεια σου")
        font.pixelSize: Style.space(Math.max(12,Math.min(48,Number(root.preview.subtitleSize)||24)))
        font.bold: root.preview.subtitleBold === true
        color: ({White:"white",Yellow:"yellow",Cyan:"cyan",Green:"#80ff80"})[root.preview.subtitleColor] || "white"
        horizontalAlignment: Text.AlignHCenter
        style: Text.Outline; styleColor: "black"
      }
    }
  }
  DetailText {
    width: parent.width
    visible: root.section === 8
    text: qsTr("Space: play/pause · Escape: back / exit fullscreen · Left/Right: seek · Double-click: fullscreen. Single-click play/pause and volume scrolling can be turned off above.")
    color: Commons.Color.muted
  }
  DetailText {
    width: parent.width
    visible: root.section === 6 || root.section === 7
    text: root.section === 6 ? qsTr("Starting volume and framing apply to the next player session. Direct play is the default; select an HLS quality preset explicitly to transcode. Choose audio tracks in the player. Cast is not supported.") : qsTr("Appearance applies to Finarchy's plain-text subtitles. Image subtitles, full ASS styling and burn-in are not implemented.")
    color: Commons.Color.muted
  }
  Button {
    visible: root.section === 5 || root.section === 6 || root.section === 7
    text: qsTr("Shared Jellyfin account preferences →")
    bordered: true
    onClicked: root.page.requestTab(3)
  }
  DetailText {
    width: parent.width
    visible: root.section === 5 || root.section === 6 || root.section === 7
    text: qsTr("Shared audio/subtitle languages, library lists and other account preferences remain in the existing account editor. They may affect other clients; Finarchy does not implement every stored preference.")
    color: Commons.Color.muted
  }
}
