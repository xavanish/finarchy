import QtQuick
import Quickshell
import Quickshell.Io
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  function find(item,name) {
    if (item.objectName===name) return item
    for (var child of item.children || []) {
      var found=find(child,name)
      if (found) return found
    }
    return null
  }
  Finarchy.Service { id:viewer; windowOpen:true }
  Finarchy.App { id:app; service:viewer; opened:true }
  Process {
    id: connectServer
    command:["touch",Quickshell.env("FINARCHY_TEST_DIR")+"/connected"]
    onExited:viewer.windowOpen=true
  }
  Timer {
    interval:80; running:true; repeat:true
    onTriggered:{
      var body=app.data[0].contentItem, store=viewer.downloads, item=store.items[0]
      var player=test.find(body,"finarchyPlayer")
      switch(test.step) {
      case 0:
        if (!viewer.configured || viewer.loading) return
        viewer.clientSettings={defaultVolume:0}
        viewer.detail={id:"abc",title:"Synthetic",type:"Movie",canDownload:true}
        break
      case 1:
        test.find(body,"finarchySaveOffline").clicked()
        break
      case 2:
        if (!item || !app.downloadsPopup.visible) return
        if (!item.intact || item.positionMs!==1000) throw new Error("Missing offline video or resume position")
        test.find(app.downloadsPopup.contentItem,"finarchyOfflinePlay").clicked()
        break
      case 3:
        if (!player || player.playbackMedia.position<1800) return
        if (!viewer.playing.offline || !viewer.playing.url.startsWith("file:")) throw new Error("Expected local playback")
        viewer.stop()
        break
      case 4:
        if (!item.pending || item.syncing || !store.message.includes("Cannot reach")) return
        viewer.homeView()
        viewer.windowOpen=false
        connectServer.running=true
        break
      case 5:
        if (!viewer.windowOpen) return
        test.find(body,"finarchyDownloads").clicked()
        break
      case 6:
        if (!item || item.pending || !app.downloadsPopup.visible) return
        console.log("OFFLINE_DONE")
        Qt.quit()
        return
      }
      console.log("offline step",++test.step)
    }
  }
}
