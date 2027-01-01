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
  QtObject {
    id:mock
    property bool configured:true
    property string server:"https://synthetic.invalid"
    property string userId:"abcdef"
    property string temporaryConnectionId:""
    property bool backendEnabled:true
    property bool serverBusy:false
    property bool backendActionPending:false
    property bool windowOpen:false
    property bool playing:false
    property int selectedSubtitle:2
    property string notice:""
    property var sent:[]
    property var reply:null
    property var transferReply:null
    property int polls:0
    property bool hold:false
    property var lists:[]
    property int syncs:0
    function call(method,args,callback) {
      if (method!=="offline") throw new Error("Unexpected RPC")
      if (hold && args.action==="list") {lists=lists.concat([callback]);return}
      if (args.action==="sync") {syncs++;return}
      if (args.action==="transfers") { polls++;transferReply=callback;return }
      if (args.action==="list") { callback({items:[],transfers:[],freeBytes:9876543210},"");return }
      if (args.action!=="download") throw new Error("Unexpected action")
      sent=sent.concat([args])
      reply=callback
    }
    function complete(id,error) {
      queue.changed({server:server,user:userId,itemId:id,action:"download",error:error})
    }
  }
  Finarchy.OfflineStore { id:queue; service:mock }
  function verifyQueue() {
    mock.windowOpen=true
    queue.items=[{id:"saved"}]
    queue.transfers=[{id:"active",bytes:1}]
    queue.pollTransfers()
    queue.pollTransfers()
    mock.transferReply({transfers:[{id:"active",bytes:2}],freeBytes:7000},"")
    if (mock.polls!==1 || queue.items[0].id!=="saved" || queue.transfers[0].bytes!==2 || queue.freeBytes!==7000)
      throw new Error("Progress poll replaced library or overlapped")
    queue.pollTransfers()
    queue.refresh(false)
    mock.transferReply({transfers:[{id:"stale"}]},"")
    if (queue.transfers.length) throw new Error("Late progress replaced fresh list")
    mock.windowOpen=false
    queue.paused=true
    queue.enqueue({id:"aaa",title:"A"})
    queue.enqueue({id:"aaa",title:"Duplicate"})
    mock.selectedSubtitle=-1
    queue.enqueue({id:"bbb",title:"B"})
    queue.enqueue({id:"ccc",title:"C"})
    queue.dismiss("ccc")
    if (mock.sent.length || queue.waiting.length!==2) throw new Error("Paused queue, removal or duplicate guard failed")
    queue.moveNext("bbb")
    queue.paused=false
    if (mock.sent.length!==1 || mock.sent[0].itemId!=="bbb" || mock.sent[0].subtitleIndex!==-1) throw new Error("Priority failed")
    mock.complete("bbb","Interrupted")
    if (mock.sent.length!==1 || queue.failures.length!==1) throw new Error("Early worker result raced reply")
    mock.reply({started:true},"")
    if (mock.sent.length!==2 || mock.sent[1].subtitleIndex!==2) throw new Error("Saved subtitle choice lost")
    mock.reply({started:true},"")
    mock.playing=true
    queue.retry("bbb")
    mock.complete("aaa","")
    if (mock.sent.length!==2 || queue.waiting.length!==1) throw new Error("Playback did not hold queue")
    mock.playing=false
    if (mock.sent.length!==3 || mock.sent[2].expectedUser!==mock.userId || mock.sent[2].subtitleIndex!==-1) throw new Error("Retry identity failed")
    queue.enqueue({id:"ccc",title:"C"})
    mock.userId="fedcba"
    mock.reply(null,"Late failure")
    queue.changed({server:mock.server,user:"abcdef",itemId:"bbb",action:"download",error:"Stale"})
    if (queue.queueBusy || queue.failures.length || queue.message || mock.sent.length!==3) throw new Error("Account switch leaked queued work")
    mock.hold=true
    queue.refresh(true)
    queue.refreshOnShow()
    if(mock.lists.length!==1)throw new Error("Opening Downloads duplicated the catalog read")
    queue.refresh(false)
    mock.lists[0]({items:[],transfers:[]},"")
    if(!queue.listing || !queue.syncRequested)throw new Error("Old list consumed pending sync")
    mock.lists[1]({items:[{id:"A-BC",pending:true}],transfers:[]},"")
    if(queue.listing || mock.syncs!==1 || !queue.contains("abc"))throw new Error("Fresh list lost pending sync or canonical ID")
    mock.userId="aaaa"
    if(queue.contains("abc") || queue.listing || queue.syncRequested)throw new Error("Account switch retained offline state")
    console.log("QUEUE_DONE")
  }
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
        test.verifyQueue()
        viewer.clientSettings={defaultVolume:0}
        viewer.detail={id:"abc",title:"Synthetic",type:"Movie",canDownload:true}
        break
      case 1:
        test.find(body,"finarchySaveOffline").clicked()
        break
      case 2:
        if (!item || !app.downloadsPopup.visible) return
        if (!item.intact || item.positionMs!==1000) throw new Error("Missing offline video or resume position")
        if (!(store.freeBytes>0) || !app.downloadsPopup.progress({bytes:1048576,total:2097152,bytesPerSecond:1048576}).includes("1.0 MiB/s")) throw new Error("Missing disk or speed information")
        var search=test.find(app.downloadsPopup.contentItem,"downloadSearch")
        search.text="missing"
        if (app.downloadsPopup.rows.length) throw new Error("Search did not filter")
        search.text="SYNTHETIC"
        if (app.downloadsPopup.rows.length!==1) throw new Error("Case insensitive search failed")
        var filter=test.find(app.downloadsPopup.contentItem,"downloadFilter")
        filter.currentIndex=2
        if (app.downloadsPopup.rows.length) throw new Error("Unwatched title offered as watched")
        filter.currentIndex=0
        break
      case 3:
        test.find(app.downloadsPopup.contentItem,"finarchyOfflinePlay").clicked()
        break
      case 4:
        if (!player || player.playbackMedia.position<1800) return
        if (!viewer.playing.offline || !viewer.playing.url.startsWith("file:")) throw new Error("Expected local playback")
        viewer.stop()
        break
      case 5:
        if (!item.pending || item.syncing || !store.message.includes("Cannot reach")) return
        viewer.homeView()
        viewer.windowOpen=false
        connectServer.running=true
        break
      case 6:
        if (!viewer.windowOpen) return
        test.find(body,"finarchyDownloads").clicked()
        break
      case 7:
        if (!item || item.pending || !app.downloadsPopup.visible) return
        console.log("OFFLINE_DONE")
        Qt.quit()
        return
      }
      console.log("offline step",++test.step)
    }
  }
}
