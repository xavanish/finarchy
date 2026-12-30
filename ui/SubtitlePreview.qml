import QtQuick
import qs.Commons
import qs.Ui

Column {
  id: preview
  required property var service
  required property var item
  property bool expanded: false
  property string sample: ""
  property int revision: 0
  property int selected: -1
  readonly property var tracks: (item?.subtitles || []).filter(t => t.text && t.index >= 0)
  readonly property string scope: JSON.stringify([service?.browsingScope,item?.id,item?.editionId])
  spacing: Style.space(6)
  onScopeChanged: reset()
  function reset() {
    ++revision
    selected = -1
    sample = ""
    expanded = false
  }
  function inspect(index) {
    var seq = ++revision
    selected = index
    sample = ""
    if (index < 0) return
    var params = service.detailsParams(item.id)
    params.index = index
    sample = qsTr("Loading preview…")
    service.call("subtitlePreview",params,function(result,error) {
      if (!preview || seq !== preview.revision) return
      preview.sample = error || !result?.cues?.length ? qsTr("No preview available.")
        : result.cues.map(cue => cue.text).join("\n")
    })
  }
  Button {
    bordered: true
    visible: preview.tracks.length > 0
    enabled: !preview.service.detailLoading
    text: preview.expanded ? qsTr("Close preview") : qsTr("Preview subtitles")
    onClicked: if (preview.expanded) preview.reset(); else preview.expanded = true
  }
  SubtitleSelector {
    objectName: "previewTrack"
    width: parent.width
    visible: preview.expanded
    tracks: preview.tracks
    selectedTrack: preview.selected
    onChosen: index => preview.inspect(index)
  }
  DetailText {
    width: parent.width
    visible: preview.expanded
    text: preview.sample || qsTr("Choose a text track to sample its first three lines without changing playback.")
  }
}
