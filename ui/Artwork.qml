import QtQuick
import "theme" as Commons

Rectangle {
  id: root
  objectName: "finarchyArtwork"
  property var candidates: []
  property int candidateIndex: 0
  property int fillMode: Image.PreserveAspectCrop
  property int requestedWidth: 600
  color: Commons.Color.popups.background
  onCandidatesChanged: candidateIndex = 0
  Image {
    id: artwork
    anchors.fill: parent
    asynchronous: true
    cache: true
    fillMode: root.fillMode
    sourceSize.width: root.requestedWidth
    source: root.candidates && root.candidateIndex < root.candidates.length ? root.candidates[root.candidateIndex] : ""
    onStatusChanged: if (status === Image.Error && root.candidateIndex + 1 < root.candidates.length) root.candidateIndex += 1
  }
  Text {
    anchors.centerIn: parent
    visible: artwork.status !== Image.Ready
    text: artwork.status === Image.Loading ? "…" : "▤"
    color: Commons.Color.muted
    font.pixelSize: 32
  }
}
