import QtQuick
import QtMultimedia

VideoOutput {
  id:root
  objectName:"finarchyMutedTrailer"
  required property string route
  signal finished()
  fillMode:VideoOutput.PreserveAspectCrop
  // Dedicated preview decoder. No watch reporting, player volume or autoplay queue.
  MediaPlayer {
    id:preview
    objectName:"mutedTrailerMedia"
    source:root.route
    videoOutput:root
    audioOutput:AudioOutput { muted:true; volume:0 }
    onMediaStatusChanged:{
      if(mediaStatus===MediaPlayer.LoadedMedia && root.route) play()
      if(mediaStatus===MediaPlayer.EndOfMedia) root.finished()
    }
    onErrorOccurred:if(root.route)root.finished()
  }
  Timer { interval:30000; running:true; onTriggered:root.finished() }
  Component.onDestruction:preview.stop()
}
