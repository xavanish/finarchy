import QtQuick

AudioSelector {
  id:root
  objectName:"finarchyQualitySelector"
  property string quality:"direct"
  signal qualityChosen(string value)
  tracks:[{index:0,value:"direct",label:qsTr("Direct play (default)")},{index:1,value:"1080p",label:qsTr("1080p · up to 8 Mb/s · server transcode")},{index:2,value:"720p",label:qsTr("720p · up to 4 Mb/s · server transcode")},{index:3,value:"480p",label:qsTr("480p · up to 1.5 Mb/s · server transcode")},
          {index:4,value:"auto",label:qsTr("Auto · test speed and allow server transcode")}]
  selectedTrack:Math.max(0,tracks.findIndex(t=>t.value===quality))
  displayText:qsTr("Quality: %1").arg(currentText)
  onChosen:trackIndex=>qualityChosen(tracks[trackIndex].value)
}
