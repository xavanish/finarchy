import QtQuick
import QtQuick.Window
import QtMultimedia
import QtTest as Testing
import QtQuick.Controls as Controls
import Quickshell
import qs.Commons as Commons
import "ui" as Finarchy
import "ui/theme/Contrast.js" as Contrast
ShellRoot {
  id: harness
  readonly property string fixtureDir: Quickshell.env("FINARCHY_TEST_DIR")
  property int failures: 0
  property bool profileBusy: false
  property int suppressedReentries: 0
  property int waitStep: -1
  property double waitStarted: 0
  function stepReady(step,condition,label) {
    if(waitStep!==step){waitStep=step;waitStarted=Date.now()}
    if(condition)return true
    if(Date.now()-waitStarted>3000)throw new Error("Readiness deadline at "+step+": "+label)
    return false
  }
  readonly property int diagnosticEventDelay: Math.min(1000,Math.max(0,Number(Quickshell.env("FINARCHY_TEST_EVENT_DELAY")) || 0))
  readonly property int callbackDelay: Math.min(1000,Math.max(0,Number(Quickshell.env("FINARCHY_TEST_CALLBACK_DELAY")) || 0))
  property var pendingUiCallback: null
  function afterUiFrame(callback) {
    if(!callbackDelay){Qt.callLater(callback);return}
    if(pendingUiCallback)throw new Error("UI callback phases overlapped")
    pendingUiCallback=callback;deferredUiCallback.restart()
  }
  Timer {
    id:deferredUiCallback;interval:harness.callbackDelay
    onTriggered:{var callback=harness.pendingUiCallback;harness.pendingUiCallback=null;callback()}
  }
  property int capturesPending: 0
  property bool dashboardChecked: false
  property bool hudChecked: false
  property int uiPhase: 0
  property double phaseStarted: Date.now()
  property bool uiBusy: false
  function mediaReady() {
    var p=currentPage(),m=p&&p.objectName==="finarchyPlayer"?p.data.find(x=>x.objectName==="finarchyMediaPlayer"):null
    return m&&p.reported&&m.hasVideo&&m.audioTracks.length===2&&m.position>=1750
  }
  function checkProgressWarning() {
    var sync=find(app.data[0].contentItem,x=>x.objectName==="finarchyPlaybackSync")
    var body=find(app.data[0].contentItem,x=>x.objectName==="finarchyBody")
    var bodyHeight=body.height
    fake.playbackRecoveryCount=1;fake.playbackSyncError="Synthetic unsynced watch progress — no server changes."
    capturesPending++
    afterUiFrame(function(){
      verify(sync.visible&&sync.attentionRequired&&sync.z>6,"unsynced progress is a raised attention card")
      verify(Math.abs(sync.x+sync.width/2-sync.parent.width/2)<1&&Math.abs(sync.y+sync.height/2-sync.parent.height/2)<1,"unsynced progress is centered in the app, not a footer")
      verify(Math.abs(body.height-bodyHeight)<1,"centered progress warning does not shrink the page")
      verify(sync.color.a===1&&sync.border.width>0,"progress warning has an opaque accented surface")
      var text=find(sync,x=>x.objectName==="finarchyProgressWarningMessage")
      verify(text!==null&&text.textFormat===Text.PlainText&&Contrast.ratio(text.color,sync.color)>=4.5,"progress warning is plain text with readable contrast")
      var retry=find(sync,x=>x.objectName==="finarchyRecoveryRetry")
      var discard=find(sync,x=>x.objectName==="finarchyRecoveryDiscard")
      var dialog=sync.data.find(x=>x.objectName==="finarchyPlaybackRecoveryConfirmation")
      verify(retry.enabled&&discard.enabled&&fake.recoveryRequests.length===0,"displaying recovery never retries or discards automatically")
      var scheduled=sync.parent.grabToImage(function(result){
        verify(result.saveToFile(fixtureDir+"/progress-warning.png"),"centered recovery warning preview captured")
        verify(pointer.mouseClick(retry,retry.width/2,retry.height/2,Qt.LeftButton,Qt.NoModifier,0),"recovery Retry button receives actual pointer input")
        verify(dialog.visible&&dialog.contentItem.text.indexOf("newer watch progress")>=0&&fake.recoveryRequests.length===0,"Retry still requires the newer-progress confirmation")
        dialog.reject()
        afterUiFrame(function(){
          verify(fake.recoveryRequests.length===0&&fake.playbackRecoveryCount===1,"Cancel preserves unsynced progress without any recovery request")
          discard.clicked()
          verify(dialog.visible&&dialog.contentItem.text.indexOf("does not change the watch history")>=0&&fake.recoveryRequests.length===0,"Discard still needs explicit confirmation")
          dialog.accept()
          verify(fake.recoveryRequests.length===1&&fake.recoveryRequests[0]==="discard","confirmed Discard sends exactly one explicit request")
          fake.playbackSyncError=new Array(500).join("Synthetic long progress error. ")
          progressLayoutWait.multiline=true
          progressLayoutWait.card=sync
          progressLayoutWait.readyCallback=function(){
            var scroll=find(sync,x=>x.objectName==="finarchyProgressWarningViewport")
            verify(sync.height<=sync.parent.height&&scroll.clip&&scroll.contentHeight>scroll.height,"long progress errors stay inside the window with scrollable content")
            fake.playbackRecoveryCount=0;fake.playbackSyncError="";fake.playbackSyncPending=true
            progressLayoutWait.multiline=false
            progressLayoutWait.readyCallback=function(){
              verify(sync.visible&&!sync.attentionRequired&&sync.y>sync.parent.height/2&&sync.y+sync.height<=sync.parent.height,"ordinary saving stays a quiet footer, not a central alert")
              fake.playbackSyncPending=false;capturesPending--
            }
            progressLayoutWait.started=Date.now();progressLayoutWait.restart()
          }
          progressLayoutWait.started=Date.now();progressLayoutWait.restart()
        })
      })
      verify(scheduled,"recovery preview capture can be scheduled")
      if(!scheduled){fake.playbackRecoveryCount=0;fake.playbackSyncError="";capturesPending--}
    })
  }
  function homeReady() {
    return !fake.dashboardOpen&&!fake.detail&&!fake.playing&&find(currentPage(),x=>x.objectName==="finarchyMediaCard"&&!x.library&&x.entry.type==="Movie")!==null
  }
  // These phases share one window. A timer deadline is not a completion signal:
  // native map/input events can process other timers before a callLater callback.
  Timer {
    interval:25;running:harness.uiPhase<14;repeat:true
    onTriggered:{
      if(harness.uiBusy)return
      harness.uiBusy=true
      try {
        if(Date.now()-harness.phaseStarted>3000)throw new Error("UI readiness deadline: phase "+harness.uiPhase)
        if(harness.capturesPending)return
        var ready=false,action=null
        switch(harness.uiPhase){
          case 0:ready=harness.find(barFixture,x=>x.objectName==="finarchyBarLogo").status===Image.Ready;action=barChecks;break
          case 1:ready=app.opened&&harness.homeReady();action=headerChecks;break
          case 2:ready=harness.dashboardChecked&&harness.homeReady();action=homeChecks;break
          case 3:ready=harness.homeReady();action=posterChecks;break
          case 4:ready=!!fake.detail&&harness.find(harness.currentPage(),x=>x.objectName==="finarchyArtwork"&&x.candidateIndex===1)!==null;action=detailsChecks;break
          case 5:ready=!!fake.detail;action=serverChecks;break
          case 6:ready=true;action=serverCapture;break
          case 7:ready=true;action=playbackStart;break
          case 8:ready=harness.mediaReady()&&fake.playbackReports.some(x=>x.action==="checkpoint");action=playerChecks;break
          case 9:ready=harness.hudChecked;action=subtitleOpen;break
          case 10:ready=harness.find(harness.currentPage(),x=>x.objectName==="finarchySubtitleSelector").popup.visible;action=subtitleCapture;break
          case 11:ready=true;action=fullscreenChecks;break
          case 12:ready=fake.playbackReports.some(x=>x.action==="progress"&&x.sample.paused&&Math.abs(x.sample.positionMs-2000)<100);action=closePlayback;break
          case 13:ready=app.opened&&!!fake.detail;action=actionStart;break
        }
        if(!ready)return
        action.triggered()
        harness.uiPhase++;harness.phaseStarted=Date.now()
      }catch(error){harness.verify(false,String(error));Qt.exit(1)}finally{harness.uiBusy=false}
    }
  }
  Testing.TestEvent { id: pointer }
  Timer {
    id: progressLayoutWait
    property var card: null
    property var readyCallback: null
    property bool multiline: true
    property double started: 0
    interval: 16; repeat: true
    onTriggered: {
      if(Date.now()-started>2000){harness.verify(false,"long progress text/layout readiness deadline");Qt.exit(1);return}
      var text=harness.find(card,x=>x.objectName==="finarchyProgressWarningMessage")
      var scroll=harness.find(card,x=>x.objectName==="finarchyProgressWarningViewport")
      // callLater is not a rendered-frame promise: wait for text wrapping and
      // the positioner's content size, then assert the independent viewport cap.
      if(multiline ? (text.lineCount<2||scroll.contentHeight<text.height) : (text.lineCount!==1||Math.abs(scroll.contentHeight-text.height)>1))return
      stop();var callback=readyCallback;readyCallback=null;callback()
    }
  }
  property bool actionTestsReady: false
  property bool profileTestsReady: false
  Item {
    width: 40; height: 32
    QtObject {
      id: fakeBar
      property bool vertical: false
      property string position: "top"
      property var activePopout: null
      function requestPopout(owner) { activePopout=owner }
      function releasePopout(owner) { if(activePopout===owner)activePopout=null }
      property int barSize: 32
      property string fontFamily: "sans-serif"
      property color barForeground: "#ffffff"
      property color urgent: "#ff0000"
      property bool foregroundAnimationEnabled: false
      property QtObject shell: QtObject {
        property int toggles: 0
        property var summons: []
        function isPluginOpen(id) { return app.opened }
        function summon(id,args) { summons=summons.concat([{id:id,args:args}]);if(id==="io.github.xavanish.finarchy")app.open(args) }
        function serviceFor(pluginId) { return fake }
        function toggle(pluginId, args) { if (pluginId === "io.github.xavanish.finarchy" && args === "{}") toggles++ }
      }
      function hideTooltip(item) {}
      function showTooltip() {}
    }
    Finarchy.BarWidget { id: barFixture; bar: fakeBar }
  }
  Timer {
    id: barChecks
    interval: 150; running: false
    onTriggered: {
      var logo=harness.find(barFixture,x=>x.objectName==="finarchyBarLogo")
      harness.verify(logo!==null&&logo.status===Image.Ready&&String(logo.source).endsWith("/assets/finarchy-logo.png"),"bar loads the bundled Finarchy logo without server branding")
      harness.find(barFixture,x=>x.objectName==="finarchyBarButton").pressed(Qt.LeftButton)
      harness.verify(fakeBar.shell.toggles===1,"Finarchy bar icon preserves the existing window toggle")
    }
  }
  Finarchy.Service {
    id: nativeState
    backendEnabled: false
    property var capturedCalls: []
    function call(method,params,callback) { capturedCalls=capturedCalls.concat([{method:method,params:params,callback:callback}]) }
  }
  Timer {
    interval: 170; running: true
    onTriggered: {
      nativeState.configured=true;nativeState.server="https://synthetic.example.invalid";nativeState.userId="aaaaaa";nativeState.userName="Viewer"
      nativeState.profileOpen=true;nativeState.profileData={clientSettings:{defaultVolume:80}}
      nativeState.profileRequest("client.save",{changes:{defaultVolume:42},expected:{defaultVolume:80}})
      var write=nativeState.capturedCalls.slice(-1)[0]
      harness.verify(nativeState.profileSaving&&write.params.confirmed===true,"native settings use the existing ordered saving and confirmation gate")
      write.callback(null,"Uncertain local write")
      var count=nativeState.capturedCalls.length
      nativeState.profileRequest("client.save",{changes:{defaultVolume:42},expected:{defaultVolume:80}})
      harness.verify(nativeState.profilePreferencesNeedsRefresh&&nativeState.capturedCalls.length===count,"uncertain native saves cannot be retried blindly")
      nativeState.refreshProfile();nativeState.capturedCalls.slice(-1)[0].callback(null,"Refresh failed")
      harness.verify(nativeState.profilePreferencesNeedsRefresh,"failed native refresh does not unlock uncertain writes")
      nativeState.refreshProfile();nativeState.capturedCalls.slice(-1)[0].callback({clientSettings:{defaultVolume:42}},"")
      harness.verify(!nativeState.profilePreferencesNeedsRefresh&&nativeState.clientSettings.defaultVolume===42,"successful refresh reconciles native settings and unlocks saving")
      nativeState.profileRequest("client.save",{changes:{defaultVolume:45},expected:{defaultVolume:42}})
      var stale=nativeState.capturedCalls.slice(-1)[0]
      nativeState.applyStatus({configured:true,server:nativeState.server,userId:"bbbbbb",userName:"Viewer",clientSettings:{defaultVolume:80}})
      stale.callback({clientSettings:{defaultVolume:45}},"")
      harness.verify(!nativeState.profileOpen&&nativeState.clientSettings.defaultVolume===80,"same-name account changes close drafts and reject stale local-setting replies")
    }
  }
  Finarchy.Service {
    id:connectionState
    backendEnabled:false
    property var capturedCalls:[]
    function call(method,params,callback){capturedCalls=capturedCalls.concat([{method:method,params:params,callback:callback}])}
  }
  Timer{interval:190;running:true;onTriggered:{
    var entries=[{id:"local",active:true,url:"https://local.example.invalid"},{id:"remote",active:false,url:"https://remote.example.invalid"}]
    connectionState.applyStatus({configured:true,server:entries[0].url,userId:"aaaaaa",connections:{entries:entries}})
    connectionState.applyStatus({configured:true,server:entries[0].url,userId:"aaaaaa"})
    harness.verify(connectionState.connectionEntries.length===2,"partial statuses never erase other saved server entries")
    connectionState.login(entries[0].url,"viewer","synthetic-password")
     var login=connectionState.capturedCalls.filter(x=>x.method==="login").slice(-1)[0]
     harness.verify(login.params.connectionId==="local","sign-in is bound to the explicitly selected saved entry")
     var overrideUrl="https://temporary.example.invalid"
     connectionState.login(overrideUrl,"viewer","synthetic-password")
     login=connectionState.capturedCalls.filter(x=>x.method==="login").slice(-1)[0]
     harness.verify(login.params.server===overrideUrl&&login.params.connectionId==="local","sign-in forwards the corrected address without changing the selected entry")
     login.callback({configured:true,server:overrideUrl,userId:"aaaaaa",temporaryConnectionId:"local",connections:{entries:entries.map(e=>Object.assign({},e,{active:false}))},playbackSync:{server:overrideUrl,scope:"temporary",version:1,recovery:0}},"")
     harness.verify(connectionState.server===overrideUrl&&connectionState.connectionEntries[0].url===entries[0].url&&!connectionState.connectionEntries.some(e=>e.active),"temporary status connects without replacing or marking any saved address active")
     connectionState.handleLine(JSON.stringify({method:"playback.sync",params:{server:overrideUrl,userId:"aaaaaa",version:3,recovery:1}}))
     harness.verify(connectionState.playbackRecoveryCount===0,"a saved reporter notification cannot change the temporary playback state")
     connectionState.handleLine(JSON.stringify({method:"playback.sync",params:{server:overrideUrl,userId:"aaaaaa",scope:"temporary",version:2,recovery:1}}))
     harness.verify(connectionState.playbackRecoveryCount===1,"the temporary reporter can still report its own pending recovery")
     connectionState.applyStatus({configured:false,server:"",connections:{entries:[]}})
    harness.verify(connectionState.connectionEntries.length===0,"an explicit empty saved-server list still removes the last entry")
  }}
  Finarchy.Service {
    id:nextState
    backendEnabled:false
    property var capturedCalls:[]
    function call(method,params,callback){capturedCalls=capturedCalls.concat([{method:method,params:params,callback:callback}])}
  }
  Finarchy.NextUp {visible:false;width:600;height:400;service:nextState}
  Timer {interval:210;running:true;onTriggered:{
    nextState.configured=true;nextState.windowOpen=true;nextState.server="https://next.example.invalid";nextState.userId="aaaaaa";nextState.clientSettings={autoplayNext:false}
    function episode(){nextState._nextUpDismissedSession="";nextState.playing={itemId:"abc",type:"Episode",seriesId:"ddd",playSessionId:"next-session"}}
    function last(method){return nextState.capturedCalls.filter(x=>x.method===method).slice(-1)[0]}
    episode();nextState._playbackSample={playSessionId:"next-session",positionMs:10000,durationMs:10000,paused:false,muted:false,volume:80,canSeek:true,subtitleIndex:-1}
    nextState.stop({ended:true});last("stop").callback({},"")
    harness.verify(nextState.nextUpOpen&&nextState.playbackSyncPending&&!last("nextup"),"natural episode end opens Next Up but waits for the final save before querying")
    nextState.applyPlaybackSync({version:1,state:"saved",pending:0,recovery:0,finished:true,playSessionId:"next-session"});nextState.loadNextUp()
    last("nextup").callback({next:{id:"def",title:"Next episode"}},"")
    var timer=nextState.data.find(x=>x.objectName==="finarchyNextUpTimer")
    timer.triggered()
    harness.verify(nextState.nextUpItem.id==="def"&&nextState.nextUpCountdown===-1&&!last("play"),"a saved autoplay-off preference keeps Next Up manual")
    nextState.cancelNextUp();episode();nextState.stop({ended:true});last("stop").callback({},"")
    var stale=last("nextup");nextState.cancelNextUp();stale.callback({next:{id:"def",title:"Late episode"}},"")
    harness.verify(!nextState.nextUpOpen&&!nextState.nextUpItem,"cancelling Next Up ignores late episode replies")
    nextState.clientSettings={autoplayNext:true};episode();nextState.stop({ended:true});last("stop").callback({},"");last("nextup").callback({next:{id:"def",title:"Next episode"}},"")
    harness.verify(nextState.nextUpCountdown===15,"explicit local autoplay preference starts a cancellable fifteen-second countdown")
    nextState.playbackSyncError="Synthetic uncertain final save";nextState._nextUpDeadline=Date.now()-1;timer.triggered()
    harness.verify(!last("play"),"autoplay never crosses an unresolved progress-save error")
    nextState.playbackSyncError="";timer.triggered()
    var play=last("play")
    harness.verify(play&&play.params.itemId==="def"&&play.params.fromStart===false&&nextState.transitioningNext,"autoplay starts the next episode through fresh resume and preserves fullscreen transition intent")
    play.callback({itemId:"def",playSessionId:"new-next-session"},"")
    harness.verify(nextState.playing.itemId==="def"&&!nextState.transitioningNext,"next episode becomes active before fullscreen transition intent is cleared")
    nextState.stop()
    nextState.playing={itemId:"abc",title:"Quality fixture",playSessionId:"quality-old",reportProgress:false,playMethod:"DirectPlay"}
    nextState.changePlaybackOptions("1080p",4,{playSessionId:"quality-old",positionMs:7000,durationMs:10000,paused:true,muted:false,volume:35,subtitleIndex:2,audioIndex:4})
    var pendingQuality=last("play")
    harness.verify(pendingQuality.params.quality==="1080p"&&pendingQuality.params.confirmed===true&&pendingQuality.params.startPaused===true&&pendingQuality.params.startVolume===35,"quality changes are explicit and retain paused playback state and volume")
    harness.verify(!nextState.playbackSyncPending,"diagnostic direct-play opt-out does not wait forever for a nonexistent progress acknowledgement")
    nextState.cancelNextUp();pendingQuality.callback({itemId:"abc",playSessionId:"quality-late"},"")
    harness.verify(!nextState.playing&&!nextState.transitioningNext,"cancelling an in-flight quality/next-play request ignores its late reply and queues backend stop")
    nextState.playing={itemId:"quality-muted",title:"Muted quality fixture",playSessionId:"quality-muted-old",reportProgress:false,playMethod:"DirectPlay"}
    nextState.changePlaybackOptions("1080p",4,{playSessionId:"quality-muted-old",positionMs:7000,durationMs:10000,paused:true,muted:true,userMuted:true,volume:35,subtitleIndex:2,audioIndex:4})
    var mutedQuality=last("play")
    harness.verify(mutedQuality.params.startVolume===35,"muted quality change keeps the chosen slider level")
    mutedQuality.callback({itemId:"quality-muted",playSessionId:"quality-muted-new"},"")
    harness.verify(nextState.playing.startMuted===true,"muted quality replacement retains the user mute state")
    nextState.stop()
    nextState.playing={itemId:"episode-muted",type:"Episode",seriesId:"series-muted",title:"Muted Next Up fixture",playSessionId:"next-muted-old"}
    nextState.prepareNextUp(nextState.playing,{playSessionId:"next-muted-old",volume:37,userMuted:true})
    nextState.nextUpItem={id:"next-muted-item",title:"Next muted episode"}
    nextState.playNext()
    var mutedNext=last("play")
    harness.verify(mutedNext.params.startVolume===37,"Next Up transition keeps the chosen slider level")
    mutedNext.callback({itemId:"next-muted-item",playSessionId:"next-muted-new"},"")
    harness.verify(nextState.playing.startMuted===true,"Next Up transition retains the user mute state")
    nextState.stop()
    nextState.cancelNextUp()
    nextState.play({id:"bbb",type:"Season",isFolder:true},true)
    harness.verify(last("play").params.itemId==="bbb"&&last("play").params.fromStart===true,"real Service dispatches season Play to backend resolution instead of browsing the folder")
    nextState.stop();nextState.play({id:"ddd",type:"Series",isFolder:true},false)
    harness.verify(last("play").params.itemId==="ddd"&&last("play").params.fromStart===false,"real Service dispatches TV-show Continue to backend episode resolution without forcing restart")
    last("play").callback({itemId:"abc",playSessionId:"series-first",positionMs:0},"")
    harness.verify(nextState.playing&&nextState.playing.itemId==="abc"&&nextState.playing.positionMs===0,"one Series poster click plays the resolved first episode without another confirmation")
    nextState.stop();nextState.play({id:"ddd",type:"Series",isFolder:true},false)
    var staleSeries=last("play");nextState.homeView();staleSeries.callback({itemId:"abc",playSessionId:"late-series"},"")
    harness.verify(!nextState.playing,"leaving search while continuation is pending cannot resurrect playback")
    nextState.play({id:"ddd",type:"Series",isFolder:true},false);var changedAccount=last("play")
    nextState.userId="bbbbbb";changedAccount.callback({itemId:"abc",playSessionId:"wrong-account"},"")
    harness.verify(!nextState.playing,"account changes invalidate pending Series playback")
    nextState.userId="aaaaaa";nextState.stop()
    episode();nextState.prepareNextUp(nextState.playing);last("nextup").callback({next:{id:"def",title:"Preview next episode"}},"")
    var count=nextState.capturedCalls.filter(x=>x.method==="play").length
    nextState._nextUpDeadline=Date.now()-1;timer.triggered()
    harness.verify(nextState.nextUpCountdown===0&&nextState.capturedCalls.filter(x=>x.method==="play").length===count&&!!nextState.playing,"expired preview countdown cannot automatically skip a paused or unfinished episode")
    nextState.cancelNextUp();nextState.prepareNextUp(nextState.playing)
    harness.verify(!nextState.nextUpOpen,"Cancel suppresses repeated previews for the same playing session")
    nextState.stop({ended:true})
    harness.verify(!nextState.nextUpOpen,"a canceled preview does not reappear at natural episode end")
    episode();nextState.prepareNextUp(nextState.playing);last("nextup").callback({next:{id:"def",title:"Preview next episode"}},"")
    var deadline=nextState._nextUpDeadline
    nextState.stop({ended:true})
    harness.verify(nextState.nextUpOpen&&nextState.nextUpItem.id==="def"&&nextState._nextUpDeadline===deadline,"natural end preserves the prefetched episode and original fifteen-second deadline")
    nextState.cancelNextUp()
  }}
  Timer {
    interval:230;running:true
    onTriggered:{
      nativeState.searchMedia("old query")
      var old=nativeState.capturedCalls.slice(-1)[0]
      nativeState.searchMedia("new query")
      var current=nativeState.capturedCalls.slice(-1)[0]
      old.callback({items:[{id:"wrong"}],total:1},"")
      harness.verify(nativeState.searchBusy&&nativeState.searchItems.length===0&&nativeState.searchQuery==="new query","late search replies cannot replace a newer query")
      current.callback({items:[{id:"abc",title:"Synthetic"}],total:1},"")
      harness.verify(!nativeState.searchBusy&&nativeState.searchItems[0].id==="abc","current search results populate the selected query")
      nativeState.inboxRequest("refresh")
      var inbox=nativeState.capturedCalls.slice(-1)[0]
      nativeState.applyStatus({configured:true,server:"https://other.example.invalid",userId:"cccccc",userName:"Other",connections:{entries:[]}})
      inbox.callback({items:[{id:"old-account"}],unread:1},"")
      current.callback({items:[{id:"old-query"}],total:1},"")
      harness.verify(nativeState.inboxUnread===0&&nativeState.inboxItems.length===0&&nativeState.searchItems.length===0,"server and account changes reject old search and notification replies")
      nativeState.selectConnection("synthetic")
      var prepared=nativeState.capturedCalls.slice(-1)[0]
      nativeState.cancelServerSwitch()
      var count=nativeState.capturedCalls.length
      prepared.callback({prepared:true},"")
      harness.verify(!nativeState.serverBusy&&!nativeState.serverSwitching&&nativeState.capturedCalls.length===count,"cancelled independent-server preparation cannot commit a late reply")
    }
  }
  Timer {
    interval:260;running:true
    onTriggered:{
      nativeState.browse({id:"aaaaaa",name:"Parent"},false)
      var old=nativeState.capturedCalls.slice(-1)[0]
      nativeState.updateLibraryOptions({filter:"favorite",sort:"added",descending:true})
      var current=nativeState.capturedCalls.slice(-1)[0]
      old.callback({items:[{id:"wrong-page"}],total:201},"")
      harness.verify(nativeState.libraryBusy&&nativeState.libraryItems.length===0,"changing browse criteria rejects an older library reply")
      current.callback({items:[{id:"first-page"}],total:201},"")
      nativeState.loadLibrary(60,false)
      current=nativeState.capturedCalls.slice(-1)[0]
      harness.verify(current.params.start===60&&current.params.filter==="favorite"&&current.params.sort==="added","library pages carry the selected sort and filters")
      current.callback({items:[{id:"second-page"}],total:201},"")
      nativeState.browse({id:"bbbbbb",name:"Child"},false)
      nativeState.capturedCalls.slice(-1)[0].callback({items:[],total:0},"")
      nativeState.browse(null,true)
      current=nativeState.capturedCalls.slice(-1)[0]
      harness.verify(current.params.parentId==="aaaaaa"&&current.params.start===60&&current.params.filter==="favorite","Back restores the parent library page and criteria")
      nativeState.applyStatus({configured:true,server:"https://new-account.example.invalid",userId:"dddddd",userName:"Another"})
      current.callback({items:[{id:"private-old-account"}],total:201},"")
      harness.verify(nativeState.libraryItems.length===0&&nativeState.libraryPath.length===0&&!nativeState.libraryBusy,"account changes clear browsing and reject pending pages")
      nativeState.searchMedia("pages")
      nativeState.capturedCalls.slice(-1)[0].callback({items:[{id:"one"}],total:130,nextStart:60},"")
      nativeState.searchMedia("pages",true)
      current=nativeState.capturedCalls.slice(-1)[0]
      harness.verify(current.params.start===60,"search pagination follows the server page offset, not retained-card count")
      current.callback({items:[{id:"one"},{id:"two"}],total:130,nextStart:120},"")
      harness.verify(nativeState.searchItems.length===2,"overlapping search pages are deduplicated")
      nativeState.searchMedia("pages",true)
      harness.verify(nativeState.capturedCalls.slice(-1)[0].params.start===120,"deduplication never causes a previous search page to be fetched again")
      nativeState.homeView()
    }
  }
  Flickable {
    id: scrollFixture
    width: 100
    height: 100
    contentHeight: 1000
    Finarchy.FastScroll { id: fastScroll; flickable: scrollFixture }
  }
  Timer {
    interval: 100; running: true
    onTriggered: {
      fastScroll.scroll(0, -120)
      harness.verify(scrollFixture.contentY === fastScroll.wheelStep, "mouse wheel uses faster local scroll step")
      fastScroll.scroll(-20, 0)
      harness.verify(scrollFixture.contentY === fastScroll.wheelStep + 30, "touchpad pixel deltas receive a modest speed boost")
      fastScroll.scroll(0, -120000)
      harness.verify(scrollFixture.contentY === 900, "faster scrolling stops at the bottom")
      fastScroll.scroll(0, 120000)
      harness.verify(scrollFixture.contentY === 0, "faster scrolling stops at the top")
      harness.verify(!fastScroll.scroll(0, 0, 120, 0), "horizontal-only wheel events remain unhandled")
      harness.verify(!fastScroll.scroll(2, 0, 20, 0), "sideways touchpad gestures are preserved despite slight vertical drift")
    }
  }
  function verify(ok, label) { if (!ok) { failures++; console.error("CHECK_FAILED: " + label) } else console.log("CHECK_OK: " + label) }
  function find(item, predicate) {
    if (!item) return null
    if (predicate(item)) return item
    var children = item.children || []
    for (var i = 0; i < children.length; i++) {
      var result = find(children[i], predicate)
      if (result) return result
    }
    return null
  }
  // Popups are QObjects, not Items, so they are reachable through `data`
  // rather than `children`.
  function findObject(item, predicate) {
    if (!item) return null
    if (predicate(item)) return item
    var lists = [item.data || [], item.contentData || []]
    for (var l = 0; l < lists.length; l++) {
      for (var i = 0; i < lists[l].length; i++) {
        var result = findObject(lists[l][i], predicate)
        if (result) return result
      }
    }
    var children = item.children || []
    for (var j = 0; j < children.length; j++) {
      if (lists[0].indexOf(children[j]) >= 0) continue
      var found = findObject(children[j], predicate)
      if (found) return found
    }
    return null
  }
  function currentPage() { var loader=find(app.data[0].contentItem,x=>x.objectName==="finarchyBody"); return loader ? loader.item : null }
  function captureItem(item,name) {
    capturesPending++
    if(!item.grabToImage(function(result){harness.verify(result.saveToFile(harness.fixtureDir+"/"+name+".png"),"saved "+name+" capture");harness.capturesPending--})) {
      capturesPending--;throw new Error("Could not schedule "+name+" capture")
    }
  }
  function capture(name) { captureItem(app.data[0].contentItem.children[0],name) }
  QtObject {
    id: fake
    property bool ready: true
    property bool configured: true
    property bool backendStopped: false
    property bool backendActionPending: false
    property var backendActions: []
    property bool showBarIcon: true
    property var clientSettings: ({posterSize:"Normal",showYears:true,showLibraries:true,showContinue:true,showRecent:true,continueFirst:false,defaultVolume:80,videoFit:"Fit",autoSubtitles:false,subtitleLanguages:"ell, eng",externalFirst:true,subtitleSize:24,subtitleColor:"White",subtitleBackground:"Dim",subtitleBold:true,subtitlePosition:"Bottom",seekBack:15,seekForward:15,wheelVolume:true,clickPause:true})
    readonly property var nativeFields: {
      var sections={posterSize:4,showYears:4,showLibraries:5,showContinue:5,showRecent:5,continueFirst:5,defaultVolume:6,videoFit:6,autoSubtitles:7,subtitleLanguages:7,externalFirst:7,subtitleSize:7,subtitleColor:7,subtitleBackground:7,subtitleBold:7,subtitlePosition:7,seekBack:8,seekForward:8,wheelVolume:8,clickPause:8}
      var choices={posterSize:["Small","Normal","Large"],videoFit:["Fit","Fill"],subtitleColor:["White","Yellow","Cyan","Green"],subtitleBackground:["Dim","Opaque","None"],subtitlePosition:["Bottom","Top"]}
      return Object.keys(clientSettings).map(key=>({key:key,section:sections[key],kind:choices[key]?"enum":key==="subtitleLanguages"?"string":typeof clientSettings[key]==="boolean"?"boolean":"integer",choices:choices[key]||[],minimum:key==="subtitleSize"?12:key==="defaultVolume"?0:1,maximum:key==="subtitleSize"?48:key==="defaultVolume"?100:120}))
    }
    property string server: "http://192.0.2.10:8096"
    property string userName: "Synthetic viewer"
    property string userId: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    property var serverSettings: ({active:server,local:"http://192.0.2.10:8096",remote:"http://100.64.0.2:8096"})
    property var connectionEntries: [{id:"first",name:"First server",url:"http://192.0.2.10:8096",active:true},{id:"second",name:"Second server",url:"http://192.0.2.11:8096",active:false}]
    property bool searchOpen:false
    property string searchQuery:""
    property var searchItems:[]
    property int searchTotal:0
    property bool searchBusy:false
    property string searchError:""
    property var inboxItems:[]
    property int inboxUnread:0
    property bool inboxBusy:false
    property bool inboxTruncated:false
    property string inboxError:""
    property var inboxRequests:[]
    function inboxRequest(action,id){inboxRequests=inboxRequests.concat([{action:action,id:id}])}
    property int searchNextStart: 0
    property var searchOptions: ({sort:"name",descending:false,filter:"all",type:"all"})
    function updateSearchOptions(patch){searchOptions=Object.assign({},searchOptions,patch)}
    function searchMedia(query,more){searchQuery=query;searchOpen=true;searchItems=continueItems;searchTotal=searchItems.length;searchNextStart=searchItems.length}
    function selectConnection(id){connectionEntries=connectionEntries.map(function(e){if(e.id===id)server=e.url;return Object.assign({},e,{active:e.id===id})})}
    property var connectionRequests: []
    function connectionRequest(action,params,callback){connectionRequests=connectionRequests.concat([{action:action,params:params}]);if(callback)callback(true)}
    property var loginRequests: []
    function login(server,user,password,callback){loginRequests=loginRequests.concat([{server:server,user:user}]);if(callback)callback(true,"")}
    property bool serverBusy: false
    property bool serverSwitching: false
    function cancelServerSwitch(){serverBusy=false;serverSwitching=false}
    property string serverError: ""
    function switchServer(kind){server=kind==="remote"?serverSettings.remote:serverSettings.local;serverSettings=Object.assign({},serverSettings,{active:server})}
    function saveServerAddresses(local,remote,callback){serverSettings={active:server,local:local,remote:remote};callback(true)}
    property var account: ({})
    property bool tasksOpen: false
    property var tasksList: []
    property var tasksData: null
    property bool tasksBusy: false
    property bool tasksSaving: false
    property bool tasksNeedsRefresh: false
    property string tasksError: ""
    property string tasksNotice: ""
    property var taskMutations: []
    property string syntheticTaskState: "Idle"
    property var syntheticTriggers: [{Type:"DailyTrigger",TimeOfDayTicks:72000000000,IntervalTicks:null,DayOfWeek:null,MaxRuntimeTicks:null}]
    function openTasks(){tasksOpen=true;loadTasks("")}
    function closeTasks(){tasksOpen=false;tasksData=null;tasksList=[];tasksBusy=false;tasksSaving=false;tasksNeedsRefresh=false;tasksError="";tasksNotice=""}
    function loadTasks(id){
      tasksData=null;tasksList=[];tasksError="";tasksNeedsRefresh=false
      var task={id:"66666666666666666666666666666666",name:"<b>Synthetic task</b>",description:"<img src='https://invalid.example/task'>",category:"Synthetic maintenance",state:syntheticTaskState,progress:syntheticTaskState==="Running"?25:null,triggerCount:syntheticTriggers.length,canRun:syntheticTaskState==="Idle",canCancel:syntheticTaskState==="Running",lastResult:{status:"Failed",startUtc:"2026-11-05T01:00:00Z",endUtc:"2026-11-05T01:01:00Z",hasError:true}}
      if(!id){tasksList=[task,{id:"other",name:"No previous run",category:"",state:"Idle"},{id:"library",name:"Extract chapters",category:"Library",state:"Running",progress:40}];return}
      tasksData={task:task,triggers:JSON.parse(JSON.stringify(syntheticTriggers)),canEditTriggers:syntheticTaskState==="Idle",scheduleReadOnlyReason:syntheticTaskState==="Idle"?"":"Task is not idle.",executionRevision:"d".repeat(64),scheduleRevision:"e".repeat(64)}
    }
    function tasksRequest(action,args){taskMutations=taskMutations.concat([{action:action,args:args}]);if(action==="run")syntheticTaskState="Running";if(action==="cancel")syntheticTaskState="Cancelling";if(action==="schedule.save")syntheticTriggers=args.triggers;tasksNotice="Task request accepted; completion is not confirmed.";loadTasks(args.taskId)}
    property bool pluginsOpen: false
    property string pluginsTab: "list"
    property var pluginsData: null
    property bool pluginsBusy: false
    property bool pluginsSaving: false
    property bool pluginsNeedsRefresh: false
    property string pluginsError: ""
    property string pluginsNotice: ""
    property var pluginMutations: []
    function openPlugins(){pluginsOpen=true;loadPlugins("list")}
    function closePlugins(){pluginsOpen=false;pluginsData=null;pluginsBusy=false;pluginsSaving=false;pluginsNeedsRefresh=false;pluginsError="";pluginsNotice=""}
    function loadPlugins(tab){
      pluginsTab=tab;pluginsData=null;pluginsError="";pluginsNeedsRefresh=false
      if(tab==="catalog")pluginsData={serverVersion:"12.4.0",catalog:[{id:"ffffffffffffffffffffffffffffffff",name:"<b>Synthetic plugin</b>",owner:"Synthetic author",description:"<img src='https://invalid.example/plugin'>",versions:[{version:"2.0.0.0",targetAbi:"12.0.0.0",repository:"Synthetic repository",repositoryHost:"example.invalid",minimumAbiMet:true,canInstall:false,canUpdate:true,revision:"a".repeat(64),changelog:"<b>Untrusted changelog</b>"},{version:"99.0.0.0",targetAbi:"99.0.0.0",minimumAbiMet:false,canInstall:false,canUpdate:false,revision:"b".repeat(64)}]}]}
      else pluginsData={serverVersion:"12.4.0",restartPending:pluginMutations.length>0,installed:[{id:"ffffffffffffffffffffffffffffffff",name:"<b>Synthetic plugin</b>",version:"1.0.0.0",status:"Active",description:"<img src='https://invalid.example/plugin'>",canUninstall:true,revision:"c".repeat(64)}]}
    }
    function pluginsRequest(action,args){pluginMutations=pluginMutations.concat([{action:action,args:args}]);pluginsNotice="Request accepted; no automatic Jellyfin restart.";loadPlugins("list")}
    property bool librariesOpen: false
    property var librariesList: []
    property var libraryAdminData: null
    property bool librariesBusy: false
    property bool librariesSaving: false
    property bool librariesNeedsRefresh: false
    property string librariesError: ""
    property string librariesNotice: ""
    property var libraryMutations: []
    function openLibraries(){librariesOpen=true;loadLibraries("")}
    function closeLibraries(){librariesOpen=false;libraryAdminData=null;librariesList=[];librariesError="";librariesNeedsRefresh=false}
    function loadLibraries(id){
      libraryAdminData=null;librariesError="";librariesNeedsRefresh=false
      if(!id){librariesList=[{id:"dddddddddddddddddddddddddddddddd",name:"<b>Synthetic library</b>",type:"movies",paths:["/mock/media"],status:"Idle",identityPending:false},{id:"",name:"<b>Pending library</b>",type:"movies",paths:["/mock/pending"],identityPending:true}];return}
      libraryAdminData={library:{id:id,name:"<b>Synthetic library</b>",type:"movies",paths:["/mock/media"],status:"Idle"},expected:{name:"<b>Synthetic library</b>",type:"movies",paths:["/mock/media"]},options:{EnableRealtimeMonitor:false,SaveLocalMetadata:false,AutomaticRefreshIntervalDays:0,SubtitleDownloadLanguages:["ell"]},optionFields:[{key:"EnableRealtimeMonitor",kind:"boolean",locked:false},{key:"SaveLocalMetadata",kind:"boolean",locked:false},{key:"AutomaticRefreshIntervalDays",kind:"integer",minimum:0,locked:false},{key:"SubtitleDownloadLanguages",kind:"list",nullable:true,locked:false}]}
    }
    function librariesRequest(action,args){libraryMutations=libraryMutations.concat([{action:action,args:args}]);librariesNotice=action==="scan"?"Library refresh requested; completion is not confirmed.":"Library change accepted.";loadLibraries(action==="create"||action==="remove"?"":args.libraryId)}
    property bool usersOpen: false
    property var usersList: []
    property var usersData: null
    property bool usersBusy: false
    property bool usersSaving: false
    property bool usersNeedsRefresh: false
    property string usersError: ""
    property string usersNotice: ""
    property var usersMutations: []
    property var userAvatarCache: ({})
    function requestUserAvatar(id,tag){var key="avatar-"+id+"-"+tag;if(userAvatarCache[key]!==undefined)return;var cache=Object.assign({},userAvatarCache);cache[key]="data:image/png;base64,"+Quickshell.env("FINARCHY_TEST_AVATAR");userAvatarCache=cache}
    function openUsers(){usersOpen=true;loadUsers("")}
    function closeUsers(){usersOpen=false;usersData=null;usersList=[];usersError="";usersNeedsRefresh=false}
    function loadUsers(id){
      usersData=null;usersError="";usersNeedsRefresh=false
      if(!id){usersList=[{id:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",name:"<b>Synthetic viewer</b>",administrator:false,disabled:false}];return}
      usersData={user:{id:id,name:"<b>Synthetic viewer</b>",administrator:false,disabled:false},own:false,policy:{IsAdministrator:false,IsDisabled:false,EnableAllFolders:true,EnabledFolders:[],MaxActiveSessions:1},policyFields:[{key:"IsAdministrator",kind:"boolean",locked:false},{key:"IsDisabled",kind:"boolean",locked:false},{key:"EnableAllFolders",kind:"boolean",locked:false},{key:"EnabledFolders",kind:"list",nullable:true,locked:false},{key:"MaxActiveSessions",kind:"integer",minimum:0,locked:false}],libraries:[{id:"dddddddddddddddddddddddddddddddd",name:"<b>Synthetic library</b>"}]}
    }
    function usersRequest(action,args){usersMutations=usersMutations.concat([{action:action,args:args}]);usersNotice="User change completed.";loadUsers(action==="create"||action==="delete"?"":args.userId)}
    property bool dashboardOpen: false
    property var dashboardData: null
     property bool dashboardBusy: false
     property string dashboardError: ""
     property int dashboardReads: 0
     property int _dashboardRouteGeneration: 0
      property bool dashboardScanBusy: false
      property string dashboardScanError: ""
      property string dashboardScanNotice: ""
      property var dashboardScanStatus: ({available:true,state:"Idle",progress:null,lastResult:null})
      property bool dashboardScanStatusBusy: false
      property string dashboardScanStatusError: ""
      property bool dashboardScanRequestPending: false
      property var dashboardScans: []
      function openDashboard(){if(playing||profileSaving||usersSaving||librariesSaving||pluginsSaving||tasksSaving||account.administrator!==true)return;closeProfile();closeDashboard();closeItemAction();_dashboardRouteGeneration++;dashboardOpen=true;refreshDashboard()}
      function closeDashboard(){closeTasks();closePlugins();closeLibraries();closeUsers();_dashboardRouteGeneration++;dashboardOpen=false;dashboardData=null;dashboardBusy=false;dashboardError="";dashboardScanBusy=false;dashboardScanError="";dashboardScanNotice="";dashboardScanStatus=null;dashboardScanRequestPending=false}
      function refreshDashboard(){dashboardReads++;dashboardData={server:{name:"<img src='https://invalid.example/dashboard'>",version:"12.4.0",operatingSystem:"Linux",architecture:"X64"},sessions:[{user:"<b>Viewer</b>",client:"Synthetic client",device:"Synthetic device",playing:true,paused:true,title:"Synthetic film"}],sessionTotal:1,activity:[{name:"<b>Activity</b>",date:"2026-11-05",severity:"Info"}]}}
      function refreshDashboardScanStatus(){dashboardScanStatusBusy=false;dashboardScanStatus={available:true,state:"Idle",progress:null,lastResult:null};return true}
      function requestDashboardScan(server,user,generation){if(!dashboardOpen||dashboardScanBusy||dashboardScanRequestPending||account.administrator!==true||server!==this.server||user!==this.userId||generation!==_dashboardRouteGeneration||(dashboardScanStatus&&dashboardScanStatus.available&&["Running","Cancelling"].includes(dashboardScanStatus.state)))return false;dashboardScanBusy=true;dashboardScans=dashboardScans.concat([{action:"scanAll",confirmed:true}]);dashboardScanNotice="Scan request accepted. Waiting for Jellyfin to report scan status.";dashboardScanBusy=false;dashboardScanRequestPending=true;return true}
    property bool profileOpen: false
    property var profileData: null
    property bool profileBusy: false
    property bool profileSaving: false
    property bool profilePreferencesNeedsRefresh: false
    property string profileError: ""
    property string profileNotice: ""
    property var profileRequests: []
    function refreshProfile() {
      profileData={user:{Id:"abcdef",Name:"<img src='https://invalid.example/native-profile'>",ServerId:"fedcba",LastLoginDate:"2026-01-01T12:00:00Z",HasConfiguredPassword:true},configuration:{SubtitleMode:"Smart",RememberSubtitleSelections:true,EnableLocalPassword:false},configurationFields:[{key:"SubtitleMode",kind:"enum",choices:["Default","Always","OnlyForced","None","Smart"]},{key:"RememberSubtitleSelections",kind:"boolean"}],policy:{IsAdministrator:true,IsDisabled:false,EnableUserPreferenceAccess:true,EnableContentDownloading:true,MaxActiveSessions:0,MaxParentalRating:null,SyncPlayAccess:"None",EnabledDevices:[]},canEditPolicy:true,policyFields:[{key:"IsAdministrator",kind:"boolean",locked:true},{key:"IsDisabled",kind:"boolean",locked:true},{key:"EnableContentDownloading",kind:"boolean",locked:false},{key:"MaxActiveSessions",kind:"integer",locked:false,minimum:0},{key:"MaxParentalRating",kind:"integer",nullable:true,locked:false,minimum:0},{key:"SyncPlayAccess",kind:"enum",locked:false,choices:["CreateAndJoinGroups","JoinGroups","None"]},{key:"EnabledDevices",kind:"list",nullable:true,locked:false}],imageUrl:"file://"+harness.fixtureDir+"/poster.png",canEdit:true,requiresCurrentPassword:true,canResetPassword:false}
      profileData=Object.assign({},profileData,{clientSettings:clientSettings,clientSettingsFields:nativeFields})
    }
    function openProfile(){closeDashboard();profileOpen=true;refreshProfile()}
    function closeProfile(){profileOpen=false;profileData=null;profileBusy=false;profileError=""}
    function profileRequest(action,args){
      profileRequests=profileRequests.concat([{action:action,args:args}]);profileNotice="Changed"
      if(action==="client.save") {
        clientSettings=Object.assign({},clientSettings,args.changes)
        var nativeNext=Object.assign({},profileData,{clientSettings:clientSettings,clientSettingsFields:nativeFields})
        profileData=null
        Qt.callLater(function(){fake.profileData=nativeNext})
      }
      if(action==="policy.save"){
        var next=Object.assign({},profileData,{policy:Object.assign({},profileData.policy,args.changes)})
        profileData=null
        Qt.callLater(function(){fake.profileData=next})
      }
    }
    property bool accountLoading: false
    property string accountError: ""
    function refreshAccount() {
      account = {userName:"<img src='https://invalid.example/profile'>",administrator:true,urls:{profile:"https://example.invalid/web/#/userprofile",settings:"https://example.invalid/web/#/mypreferencesmenu",dashboard:"https://example.invalid/web/#/dashboard"}}
    }
     property var continueItems: [{id: "aaa", title: "Example movie", type: "Movie", year: 2026, progress: 25, images: ["file:///missing-image.jpg", "file://" + harness.fixtureDir + "/poster.png"], landscapeImages: ["file://" + harness.fixtureDir + "/poster.png"]}]
     property var episodes: [{id:"ddd",name:"VisionQuest",title:"VisionQuest",type:"Episode",images:continueItems[0].images}, {id:"eee",name:"MobLand",title:"MobLand",type:"Episode",images:continueItems[0].images}]
     property var nextUpHomeItems: episodes
     property string nextUpHomeError: ""
     property var refreshNextUpItems: null
    property var serverBranding: ({})
    property var sections: [{id: "bbb", name: "Movies", items: continueItems.concat([{id:"recent-series",title:"Recent TV show",type:"Series",isFolder:true,images:continueItems[0].images},{id:"recent-episode",title:"Recent episode",type:"Episode",images:continueItems[0].images}])}, {id: "ccc", name: "ΣΕΙΡΕΣ", items: episodes}, {id:"live",name:"Live television",recentlyAdded:false,items:episodes}]
    property var libraryPath: []
    property var libraryItems: []
    property int libraryTotal: 0
    property int libraryStart: 0
    property int libraryRequestedStart: 0
    property bool libraryBusy: false
    property string libraryError: ""
    property var libraryOptions: ({sort:"name",descending:false,filter:"all",type:"all"})
    property var libraryRequests: []
    function loadLibrary(start,reset){libraryRequests=libraryRequests.concat([{start:start,options:libraryOptions}]);libraryStart=start;libraryRequestedStart=start}
    function updateLibraryOptions(patch){libraryOptions=Object.assign({},libraryOptions,patch);loadLibrary(0,true)}
    property bool loading: false
    property bool detailLoading: false
    property bool userDataLoading: false
    property string lastError: ""
    property bool windowOpen: false
    property var detail: null
    property int selectedSubtitle: 2
    function chooseSubtitle(index) { selectedSubtitle = index }
    function chooseVolume(sessionId, level) { }
    property var audioChoices: []
    function choosePlayerSetting(sessionId,key,value) {
      if (key==="audio" && sessionId===playing.playSessionId) audioChoices.push(value)
    }
    property var playing: null
    property var desktopStatus:null
    signal desktopControl(string action)
    property bool nextUpOpen:false
    property bool transitioningNext:false
    property string playbackQuality:"direct"
    property string playbackSyncError: ""
    property bool playbackSyncPending: false
    property int playbackRecoveryCount: 0
    property var playbackReports: []
    property var lastPlaybackSample: null
    property var stopReports: []
    signal playbackStopping()
    function updatePlayback(sample){lastPlaybackSample=sample}
    function reportPlayback(action,sample){lastPlaybackSample=sample;playbackReports=playbackReports.concat([{action:action,sample:sample}])}
    property var recoveryRequests: []
    function recoverPlayback(action){recoveryRequests=recoveryRequests.concat([action])}
    property bool capturePlayOnly: false
    property var playRequests: []
    property var actionItem: null
    property string actionMode: ""
    property var actionData: ({})
    property bool actionLoading: false
    property string actionError: ""
    property string notice: ""
    property var mutations: []
    function loadItemMenu(item,callback) { callback({commands:["collection","playlist","download","link","delete","metadata","images","subtitles","identify","info","refresh"].map(id=>({id:id,label:id}))},"") }
    function closeItemAction(){actionMode="";actionItem=null;actionData=({})}
    function beginItemAction(item,mode){
      closeItemAction()
      actionItem=item
      actionError=""
      actionData=({})
      actionMode=mode
      if(mode==="metadata") actionData={fields:{Name:"Example movie",Overview:"Plain synopsis",Genres:["Drama"],Tags:[],LockData:false}}
      else if(mode==="collection"||mode==="playlist") actionData={items:[{id:"abc",name:"<img src='https://invalid.example/never-load'>"}]}
      else if(mode==="subtitles") actionData={tracks:[{index:0,label:"Greek - External",external:true}]}
      else if(mode==="images") actionData={images:[{type:"Primary",index:0,width:300,height:450,url:"file://"+harness.fixtureDir+"/poster.png"}]}
      else if(mode==="info") actionData={title:"Example movie",container:"mkv",streams:[{Type:"Video",DisplayTitle:"1080p H264 SDR",Codec:"h264"}]}
    }
    property var imageSearches: []
    property bool deferImageSearch: false
    property var imageSearchCallbacks: []
    function actionRequest(action,args,callback){
      if(action==="images.search") {
        imageSearches=imageSearches.concat([args])
        if(deferImageSearch) imageSearchCallbacks=imageSearchCallbacks.concat([callback])
        else if(callback)callback({images:[{Url:"file://"+harness.fixtureDir+"/poster.png",ProviderName:"Synthetic provider",Width:300,Height:450}]})
        return
      }
      mutations=mutations.concat([{action:action,args:args}]);if(callback)callback({})
    }
    function actionSaved(message,keep){notice=message;if(!keep)closeItemAction()}
    property int refreshes: 0
    property int brandingRefreshes: 0
     function refresh() { refreshes++;if(Array.isArray(refreshNextUpItems)){nextUpHomeItems=refreshNextUpItems;nextUpHomeError=""} }
    function refreshBranding() { brandingRefreshes++ }
    function requestBackendAction(action, callback) {
      backendActions=backendActions.concat([action])
      backendStopped=action==="exit"
      callback("")
    }
    function stop(options) {playbackStopping();stopReports=stopReports.concat([{sample:lastPlaybackSample,options:options||{}}]);playing=null}
    function browse(item, back) { libraryPath = [{id: "bbb", name: "Movies"}]; libraryItems = continueItems }
    function homeView() { detail = null; libraryPath = []; libraryItems = [];searchOpen=false;searchItems=[];searchQuery="" }
    function backDetails() { detail = null }
    property var inspectRequests: []
    property bool captureInspectOnly: false
    function inspect(item) {
      inspectRequests=inspectRequests.concat([item])
      if(captureInspectOnly)return
      detail = {id: "aaa", title: "Example movie", name: "Example movie", originalTitle: "Original title", type: "Movie", year: 2026, runtimeTicks: 72000000000,
        images: continueItems[0].images, landscapeImages: continueItems[0].landscapeImages,
        overview: "A fictional synopsis. <img src='https://invalid.example/tracker'> must remain literal text.",
        communityRating: 7.3, criticRating: 90, officialRating: "PG-13", taglines: ["A story worth watching."], genres: ["Drama", "Adventure"], tags: ["friendship", "journey"],
        studios: [{Name: "Example Studio"}], people: [{name: "Alex Example", type: "Director"}, {name: "Jordan Example", type: "Actor", role: "The explorer", images: continueItems[0].images}],
        subtitles: [{index: 2, label: "Greek - SRT - External", text: true, external: true}], streams: [{Type: "Video", DisplayTitle: "1080p H264 SDR", Codec: "h264", Width: 1920, Height: 1080, BitRate: 4000000}, {Type: "Audio", DisplayTitle: "English - AAC Stereo", Codec: "aac", Channels: 2}],
        userData: {IsFavorite: false, Played: false}, externalUrls: [{Name:"<b>IMDb</b>",Url:"https://example.invalid"}], trailers: [], children: []}
    }
    function play(item, start) { playRequests=playRequests.concat([{item:item,fromStart:start}]); if(capturePlayOnly)return; playing = {reportProgress:true,playSessionId:"ui-session",itemId: "aaa", url: "file://" + harness.fixtureDir + "/transport.mp4", title: "Example movie", positionMs: 1000, audioTracks:[{index:4,nativeIndex:0,label:"English · AAC · Mono"},{index:9,nativeIndex:1,label:"<b>Greek</b> · AAC · Stereo"}], selectedSubtitle: 2, subtitles: [{index: 2, label: "Greek - SRT - External", text: true, external: true}]} }
    function loadSubtitle(index, callback) { callback({cues: [{start: 0, end: 6000, text: "Γεια σου — external subtitles"}, {start: 1000, end: 2000, text: "Overlapping cue"}]}, "") }
  }
  Finarchy.Service {
    id: stateMachine
    backendEnabled: false
    property var capturedCalls: []
    function call(method, params, callback) { capturedCalls=capturedCalls.concat([{method:method,params:params,callback:callback}]) }
  }
  Timer {
    interval: 120; running: true
    onTriggered: {
      stateMachine.configured=true;stateMachine.ready=true;stateMachine.server="https://example.invalid";stateMachine.userId="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";stateMachine.account={administrator:true}
      stateMachine.windowOpen=true
      stateMachine._syncServer=stateMachine.server
      stateMachine.playing={itemId:"aaa",playSessionId:"stop-resume-session",reportProgress:true}
      stateMachine.updatePlayback({playSessionId:"stop-resume-session",positionMs:54321,durationMs:100000,paused:false,muted:false,volume:80,canSeek:true,subtitleIndex:-1})
      stateMachine.stop()
      var finalStop=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(finalStop.method==="stop"&&finalStop.params.positionMs===54321,"stop sends the exact last playback position")
      stateMachine.play({id:"aaa",title:"Synthetic episode"},false)
      harness.verify(stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]===finalStop&&stateMachine._playAfterSync!==null,"immediate Resume waits for the final server save")
      finalStop.callback({playing:false},"")
      harness.verify(stateMachine.playbackSyncPending,"stop acceptance alone does not imply progress was saved")
      stateMachine.handleLine(JSON.stringify({method:"playback.sync",params:{server:stateMachine.server,userId:stateMachine.userId,version:10,pending:0,recovery:0,state:"saved",finished:true,playSessionId:"stop-resume-session",itemId:"aaa"}}))
      var resumed=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(!stateMachine.playbackSyncPending&&resumed.method==="play"&&resumed.params.itemId==="aaa"&&!resumed.params.fromStart,"Resume fetches fresh server progress only after final save confirmation")
      resumed.callback({itemId:"aaa",playSessionId:"resumed-session",reportProgress:true},"")
      harness.verify(stateMachine.playing.playSessionId==="resumed-session","new playback session survives late stop-save notifications")
      stateMachine.playing=null;stateMachine._playbackSample=null;stateMachine.windowOpen=false
      stateMachine.profileOpen=true;stateMachine.profileData={configuration:{SubtitleMode:"Smart"},canEdit:true}
      stateMachine.profileRequest("configuration.save",{changes:{SubtitleMode:"Always"},expected:{SubtitleMode:"Smart"}})
      var preferenceWrite=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(stateMachine.profileSaving,"stored preference writes lock profile navigation")
      preferenceWrite.callback(null,"Uncertain preference save")
      var preferenceCallCount=stateMachine.capturedCalls.length
      stateMachine.profileRequest("configuration.save",{})
      harness.verify(stateMachine.profilePreferencesNeedsRefresh&&stateMachine.capturedCalls.length===preferenceCallCount,"uncertain preference saves require refresh before retry")
      stateMachine.refreshProfile()
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback(null,"Refresh failed")
      harness.verify(stateMachine.profilePreferencesNeedsRefresh,"failed preference refresh does not unlock retries")
      stateMachine.refreshProfile()
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({configuration:{SubtitleMode:"Always"},canEdit:true},"")
      harness.verify(!stateMachine.profilePreferencesNeedsRefresh,"successful profile refresh unlocks preference writes")
      stateMachine.closeProfile()
      stateMachine.openUsers()
      var first=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.closeUsers()
      first.callback({users:[{id:"stale",name:"Stale account"}]},"")
      harness.verify(!stateMachine.usersOpen&&stateMachine.usersList.length===0,"closed Users ignores late list replies")
      stateMachine.openUsers()
      var late=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.loadUsers("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
      var current=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      late.callback({users:[{id:"stale"}]},"")
      harness.verify(stateMachine.usersBusy&&stateMachine.usersList.length===0,"new user selection invalidates older list reads")
      current.callback({user:{id:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",name:"Synthetic account"},policy:{}},"")
      stateMachine.usersRequest("name.save",{userId:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",expectedName:"Synthetic account",name:"New synthetic name"})
      var mutation=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      mutation.callback(null,"Uncertain network result")
      var count=stateMachine.capturedCalls.length
      stateMachine.usersRequest("name.save",{})
      harness.verify(stateMachine.usersNeedsRefresh&&!stateMachine.usersSaving&&stateMachine.capturedCalls.length===count,"uncertain Users writes require explicit reload before retry")
      stateMachine.loadUsers("")
      var changed=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.server="https://other.invalid"
      changed.callback({users:[{id:"wrong-route"}]},"")
      harness.verify(stateMachine.usersList.length===0,"Users refuses a reply from the previous server route")
      stateMachine.closeUsers()
      stateMachine.openUsers()
      var avatarStart=stateMachine.capturedCalls.length
      for(var avatarIndex=0;avatarIndex<10;avatarIndex++)stateMachine.requestUserAvatar(String(avatarIndex+1).padStart(32,"0"),"synthetic-avatar")
      harness.verify(stateMachine._userAvatarActive===4&&stateMachine._userAvatarQueue.length===6&&stateMachine.capturedCalls.length===avatarStart+4,"avatar reads are queued with at most four concurrent requests")
      stateMachine.requestUserAvatar("1".padStart(32,"0"),"synthetic-avatar")
      harness.verify(stateMachine._userAvatarQueue.length===6,"duplicate avatar requests share a single pending read")
      var firstAvatar=stateMachine.capturedCalls[avatarStart],lateAvatar=stateMachine.capturedCalls[avatarStart+2]
      firstAvatar.callback({image:"data:image/png;base64,"+Quickshell.env("FINARCHY_TEST_AVATAR")},"")
      harness.verify(stateMachine.userAvatarCache["avatar-"+"1".padStart(32,"0")+"-synthetic-avatar"].startsWith("data:image/png;base64,")&&stateMachine._userAvatarActive===4&&stateMachine._userAvatarQueue.length===5,"successful avatar reads populate the private cache and advance the queue")
      stateMachine.capturedCalls[avatarStart+1].callback({image:"https://invalid.example/private-avatar"},"")
      harness.verify(stateMachine.userAvatarCache["avatar-"+"2".padStart(32,"0")+"-synthetic-avatar"]==="","avatar cache rejects remote URLs rather than forwarding credentials")
      stateMachine.closeUsers()
      lateAvatar.callback({image:"data:image/png;base64,eA=="},"")
      harness.verify(Object.keys(stateMachine.userAvatarCache).length===0&&stateMachine._userAvatarActive===0,"closing Users clears avatars and ignores late image replies")
      stateMachine.openUsers()
      var largeAvatar="data:image/png;base64,"+"A".repeat(512*1024)
      for(var cacheIndex=0;cacheIndex<17;cacheIndex++) {
        stateMachine.requestUserAvatar((cacheIndex+16).toString(16).padStart(32,"0"),"cache-budget")
        stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({image:largeAvatar},"")
      }
      var cacheBytes=Object.keys(stateMachine.userAvatarCache).reduce(function(total,key){return total+stateMachine.userAvatarCache[key].length},0)
      harness.verify(cacheBytes<=8*1024*1024&&Object.keys(stateMachine.userAvatarCache).length<17,"avatar cache has an eight-MiB total budget as well as an entry limit")
      stateMachine.closeUsers()
      stateMachine.openLibraries()
      var librariesFirst=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.closeLibraries()
      librariesFirst.callback({libraries:[{id:"stale"}]},"")
      harness.verify(!stateMachine.librariesOpen&&stateMachine.librariesList.length===0,"closed Libraries ignores late list replies")
      stateMachine.openLibraries()
      var librariesOld=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.loadLibraries("dddddddddddddddddddddddddddddddd")
      var librariesNew=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      librariesOld.callback({libraries:[{id:"stale"}]},"")
      harness.verify(stateMachine.librariesBusy&&stateMachine.librariesList.length===0,"library selection invalidates older reads")
      librariesNew.callback({library:{id:"dddddddddddddddddddddddddddddddd"}},"")
      stateMachine.librariesRequest("scan",{libraryId:"dddddddddddddddddddddddddddddddd"})
      var uncertain=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      uncertain.callback(null,"Uncertain scan request")
      var libraryCount=stateMachine.capturedCalls.length
      stateMachine.librariesRequest("scan",{})
      harness.verify(stateMachine.librariesNeedsRefresh&&!stateMachine.librariesSaving&&stateMachine.capturedCalls.length===libraryCount,"uncertain library mutations cannot be blindly retried")
      stateMachine.loadLibraries("dddddddddddddddddddddddddddddddd")
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({library:{id:"dddddddddddddddddddddddddddddddd"}},"")
      stateMachine.librariesRequest("name.save",{libraryId:"dddddddddddddddddddddddddddddddd",name:"Renamed"})
      var renameRequest=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      renameRequest.callback({message:"Rename accepted"},"")
      var renameReads=stateMachine.capturedCalls.filter(x=>x.method==="libraries")
      harness.verify(renameReads[renameReads.length-1].params.action==="list"&&stateMachine.libraryAdminData===null,"acknowledged rename reconciles list instead of reopening the old library ID")
      stateMachine.loadLibraries("")
      var oldAccount=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.userId="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
      oldAccount.callback({libraries:[{id:"wrong-account"}]},"")
      harness.verify(stateMachine.librariesList.length===0,"library reads ignore replies for the previous account")
      stateMachine.closeDashboard()
      stateMachine.librariesOpen=true;stateMachine.libraryAdminData={library:{id:"dddddddddddddddddddddddddddddddd"}}
      var libraryGeneration=stateMachine._librariesGeneration
      stateMachine.refreshAccount()
      var permissions=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(stateMachine.librariesOpen&&stateMachine.libraryAdminData!==null&&stateMachine._librariesGeneration===libraryGeneration,"opening the account menu preserves library editors and drafts")
      permissions.callback({administrator:true},"")
      harness.verify(stateMachine.librariesOpen,"fresh administrator menu permissions preserve the current editor")
      stateMachine.refreshAccount()
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({administrator:false},"")
      harness.verify(!stateMachine.librariesOpen&&!stateMachine.dashboardOpen,"revoked administrator access closes cached administration pages")
      stateMachine.account={administrator:true};stateMachine.profileOpen=true;stateMachine.profileData={user:{}}
      stateMachine.refreshAccount()
      var profilePermissions=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(stateMachine.profileOpen&&stateMachine.profileData!==null,"account menu permission refresh does not close My profile")
      profilePermissions.callback({administrator:true},"")
      stateMachine.openDashboard()
      harness.verify(stateMachine.dashboardOpen&&!stateMachine.profileOpen,"dashboard service can navigate out of My profile after the draft guard")
      stateMachine.closeDashboard();stateMachine.account={administrator:false}
      var forbiddenCount=stateMachine.capturedCalls.length
      stateMachine.openDashboard()
      harness.verify(!stateMachine.dashboardOpen&&stateMachine.capturedCalls.length===forbiddenCount,"normal accounts cannot open the native dashboard through the service")
      stateMachine.openPlugins()
      harness.verify(!stateMachine.pluginsOpen&&stateMachine.capturedCalls.length===forbiddenCount,"normal accounts cannot open Plugins through the service")
      stateMachine.account={administrator:true};stateMachine.openPlugins()
      var pluginsFirst=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.closePlugins();pluginsFirst.callback({installed:[{id:"stale"}]},"")
      harness.verify(!stateMachine.pluginsOpen&&stateMachine.pluginsData===null,"closed Plugins ignores late reads")
      stateMachine.openPlugins()
      var pluginsOld=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.loadPlugins("catalog")
      var pluginsNew=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      pluginsOld.callback({installed:[{id:"stale"}]},"")
      harness.verify(stateMachine.pluginsBusy&&stateMachine.pluginsData===null,"switching plugin tabs invalidates earlier reads")
      pluginsNew.callback({catalog:[]},"")
      stateMachine.pluginsRequest("install",{pluginId:"ffffffffffffffffffffffffffffffff",version:"1.0",revision:"a".repeat(64)})
      var pluginsMutation=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(pluginsMutation.params.confirmed===true&&stateMachine.pluginsSaving,"confirmed Plugins writes lock the service while pending")
      stateMachine.openDashboard()
      harness.verify(stateMachine.pluginsOpen&&!stateMachine.dashboardOpen,"pending plugin writes cannot be interrupted by dashboard navigation")
      pluginsMutation.callback(null,"Uncertain installation request")
      var pluginsCount=stateMachine.capturedCalls.length
      stateMachine.pluginsRequest("install",{})
      harness.verify(stateMachine.pluginsNeedsRefresh&&!stateMachine.pluginsSaving&&stateMachine.capturedCalls.length===pluginsCount,"uncertain plugin writes prevent blind retry")
      stateMachine.loadPlugins("list")
      var wrongPlugins=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.server="https://changed-route.invalid"
      wrongPlugins.callback({installed:[{id:"wrong-route"}]},"")
      harness.verify(stateMachine.pluginsData===null,"plugin data from a previous server route is ignored")
      stateMachine.refreshAccount()
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({administrator:false},"")
      harness.verify(!stateMachine.pluginsOpen,"revoked administrator access clears cached Plugins")
      var tasksForbidden=stateMachine.capturedCalls.length
      stateMachine.openTasks()
      harness.verify(!stateMachine.tasksOpen&&stateMachine.capturedCalls.length===tasksForbidden,"normal accounts cannot open Scheduled tasks")
      stateMachine.account={administrator:true};stateMachine.openTasks()
      var tasksFirst=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.closeTasks();tasksFirst.callback({tasks:[{id:"stale"}]},"")
      harness.verify(!stateMachine.tasksOpen&&stateMachine.tasksList.length===0,"closed Tasks ignores late lists")
      stateMachine.openTasks()
      var tasksOld=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      stateMachine.loadTasks("66666666666666666666666666666666")
      var tasksNew=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      tasksOld.callback({tasks:[{id:"stale"}]},"")
      harness.verify(stateMachine.tasksBusy&&stateMachine.tasksList.length===0,"task selection invalidates older list reads")
      tasksNew.callback({task:{id:"66666666666666666666666666666666"},triggers:[]},"")
      stateMachine.tasksRequest("run",{taskId:"66666666666666666666666666666666"})
      var taskMutation=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
      harness.verify(stateMachine.tasksSaving&&taskMutation.params.confirmed===true,"task mutations are explicit and lock pending navigation")
      stateMachine.openDashboard()
      harness.verify(stateMachine.tasksOpen&&!stateMachine.dashboardOpen,"pending task writes block dashboard service navigation")
      taskMutation.callback(null,"Uncertain task request")
      var taskCount=stateMachine.capturedCalls.length
      stateMachine.tasksRequest("run",{})
      harness.verify(stateMachine.tasksNeedsRefresh&&stateMachine.capturedCalls.length===taskCount,"uncertain task requests cannot be blindly retried")
      stateMachine.loadTasks("")
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback(null,"Refresh failed")
      harness.verify(stateMachine.tasksNeedsRefresh,"failed task refresh does not unlock an uncertain write")
      stateMachine.loadTasks("66666666666666666666666666666666")
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({task:{id:"66666666666666666666666666666666"}},"")
      harness.verify(!stateMachine.tasksNeedsRefresh,"successful task reload unlocks further confirmed actions")
      var taskGeneration=stateMachine._tasksGeneration
      stateMachine.refreshAccount()
      stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({administrator:true},"")
      harness.verify(stateMachine.tasksData!==null&&stateMachine._tasksGeneration===taskGeneration,"account menu refresh preserves the task schedule editor")
      stateMachine.loadTasks("")
      var oldTaskAccount=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
       stateMachine.userId="cccccccccccccccccccccccccccccccc"
       oldTaskAccount.callback({tasks:[{id:"wrong-account"}]},"")
       harness.verify(stateMachine.tasksList.length===0,"Tasks ignores previous-account replies")
       stateMachine.refreshAccount()
       stateMachine.capturedCalls[stateMachine.capturedCalls.length-1].callback({administrator:false},"")
       harness.verify(!stateMachine.tasksOpen,"revoked administrator permissions clear cached Tasks")
       stateMachine.configured=true;stateMachine.server="https://home-one.example.invalid";stateMachine.userId="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
       stateMachine.nextUpHomeItems=[{id:"old-home-episode"}]
       stateMachine.refresh()
       var oldHome=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
       stateMachine.userId="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
       oldHome.callback({continue:[],nextUp:[{id:"stale-account-episode"}],libraries:[]},"")
       harness.verify(stateMachine.nextUpHomeItems.length===0,"Home Next Up clears on account change and rejects the previous account response")
       stateMachine.loading=false;stateMachine.userId="aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";stateMachine.server="https://home-one.example.invalid"
       stateMachine.refresh()
       var oldServerHome=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
       stateMachine.server="https://home-two.example.invalid"
       oldServerHome.callback({continue:[],nextUp:[{id:"stale-server-episode"}],libraries:[]},"")
       harness.verify(stateMachine.nextUpHomeItems.length===0,"Home Next Up clears on server change and rejects the previous server response")
       stateMachine.loading=false;stateMachine.configured=true
       stateMachine.refresh()
       var supersededHome=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
       stateMachine.refresh()
       harness.verify(stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]===supersededHome,"duplicate Home refreshes share the pending request")
       stateMachine.handleLine(JSON.stringify({method:"home.priority",params:{generation:supersededHome.params.generation,continue:[],nextUp:[{id:"early"}]}}))
       harness.verify(stateMachine.loading && stateMachine.nextUpHomeItems[0]?.id==="early","priority items appear while libraries are loading")
       stateMachine.refresh(true)
       var currentHome=stateMachine.capturedCalls[stateMachine.capturedCalls.length-1]
       currentHome.callback({continue:[],nextUp:[{id:"current-home-episode"}],libraries:[]},"")
       supersededHome.callback({continue:[],nextUp:[{id:"late-home-episode"}],libraries:[]},"")
       harness.verify(stateMachine.nextUpHomeItems.length===1&&stateMachine.nextUpHomeItems[0].id==="current-home-episode","a superseded Home refresh cannot replace newer Next Up data")
       stateMachine.nextUpHomeItems=[{id:"before-logout"}]
       stateMachine.logout()
       harness.verify(stateMachine.nextUpHomeItems.length===0,"sign-out immediately clears Home Next Up")
     }
  }
  Finarchy.Service {
    id: brandingState
    backendEnabled: false
    property var capturedCalls: []
    function call(method,params,callback){capturedCalls=capturedCalls.concat([{method:method,callback:callback}])}
  }
  Timer {
    interval: 180; running: true
    onTriggered: {
      brandingState.applyStatus({configured:true,server:"https://first.example.invalid",userId:"synthetic",userName:"Viewer"})
      var first=brandingState.capturedCalls.slice(-1)[0]
      harness.verify(first.method==="branding"&&brandingState.brandingBusy,"branding loads independently when a signed-in server becomes active")
      brandingState.applyStatus({configured:true,server:"https://second.example.invalid",userId:"synthetic",userName:"Viewer"})
      var second=brandingState.capturedCalls.slice(-1)[0]
      first.callback({name:"Old server",logo:""},"")
      harness.verify(!brandingState.serverBranding.name,"a late old-route branding reply cannot relabel the active server")
      second.callback({name:"<b>New server</b>",logo:"https://tracking.example.invalid/logo.png"},"")
      harness.verify(brandingState.serverBranding.name==="<b>New server</b>"&&brandingState.serverBranding.logo==="","branding accepts plain server names but rejects raw remote image URLs at the UI boundary")
      var count=brandingState.capturedCalls.length
      brandingState.applyStatus({configured:true,server:"https://second.example.invalid",userId:"synthetic",userName:"Viewer"})
      harness.verify(brandingState.capturedCalls.length===count,"unchanged status does not poll or reload branding")
      brandingState.applyStatus({configured:false,server:"",userId:""})
      second.callback({name:"Stale signed-out server",logo:""},"")
      harness.verify(!brandingState.serverBranding.name,"sign-out clears branding and invalidates late replies")
    }
  }
  Finarchy.App { id: app; service: fake }
  Timer { interval: 200; running: true; onTriggered: app.open("") }
  Timer {
    id: headerChecks
    interval: 400; running: false
    onTriggered: {
      var button=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyProfileButton")
      harness.verify(button!==null,"profile access is available in the header")
      harness.verify(harness.find(harness.currentPage(),x=>x.heading==="Recently added · Live television")===null,"Live TV has no Recently Added row for any profile")
      harness.verify(harness.find(harness.currentPage(),x=>x.objectName==="finarchyMediaCard"&&x.entry.id==="live")!==null,"Live TV remains available in My libraries")
      var home=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton")
      harness.verify(home!==null&&home.text==="Finarchy"&&home.focusable,"Finarchy title is a keyboard-accessible Home button")
      button.clicked()
      var header=app.data[0].contentItem.children[0].children[0]
      var menu=header.data.find(x=>x.objectName==="finarchyAccountMenu")
      harness.verify(menu.pageUrl("profile").endsWith("/userprofile")&&menu.pageUrl("settings").endsWith("/mypreferencesmenu"),"profile menu exposes the complete official settings pages")
      harness.verify(menu.pageUrl("dashboard").endsWith("/dashboard")&&menu.itemAt(4).visible,"administrator can access server dashboard")
      harness.verify(menu.itemAt(0).contentItem.textFormat===Text.PlainText,"profile name is always rendered as plain text")
      fake.account=Object.assign({},fake.account,{administrator:false})
      harness.verify(menu.pageUrl("dashboard")===""&&!menu.itemAt(4).visible,"regular accounts cannot use stale dashboard links")
      fake.accountLoading=true
      harness.verify(menu.pageUrl("settings")==="","profile actions wait for permission checks")
      fake.accountLoading=false
      fake.accountError="Account unavailable"
      harness.verify(menu.pageUrl("settings")==="","account failures disable settings access")
      fake.accountError=""
      fake.account=Object.assign({},fake.account,{urls:{profile:"javascript:alert(1)"}})
      harness.verify(menu.pageUrl("profile")==="","non-HTTP profile links are rejected")
        menu.close()
        fake.refreshAccount()
        harness.verify(menu.itemAt(4).text==="Dashboard","administrator account-menu entry is named Dashboard")
        menu.itemAt(4).triggered()
        harness.verify(fake.dashboardOpen&&fake.dashboardReads===1,"Dashboard menu opens the native administrator overview")
      harness.afterUiFrame(function(){
        var page=harness.currentPage()
        harness.verify(page.objectName==="finarchyDashboard","dashboard renders inside the existing window")
        harness.verify(harness.find(page,x=>x.objectName==="dashboardHeading").category==="DASHBOARD","Dashboard heading uses the renamed Dashboard category")
        var title=harness.find(page,x=>x.objectName==="dashboardServerName")
        harness.verify(title&&title.textFormat===Text.PlainText&&title.text.indexOf("<img")===0,"dashboard server names remain plain text")
        harness.find(page,x=>x.objectName==="dashboardRefresh").clicked()
        harness.verify(fake.dashboardReads===2,"dashboard refresh is explicit")
        fake.dashboardBusy=true
        harness.verify(!harness.find(page,x=>x.objectName==="dashboardRefresh").enabled,"dashboard blocks duplicate refreshes")
        fake.dashboardBusy=false;fake.dashboardData=null;fake.dashboardError="Permission revoked"
        harness.verify(harness.find(page,x=>x.objectName==="dashboardError").visible,"dashboard permission failures remain visible without stale data")
        fake.dashboardError=""
        var scansBefore=fake.dashboardScans.length
        var scanButton=harness.find(page,x=>x.objectName==="dashboardScanAll")
        var scanDialog=harness.find(page,x=>x.objectName==="dashboardScanConfirmation")
        harness.verify(!scanDialog,"Dashboard no longer presents a scan confirmation dialog")
        scanButton.clicked()
        harness.verify(fake.dashboardScans.length===scansBefore+1&&fake.dashboardScans.slice(-1)[0].confirmed===true,"one click submits exactly one explicitly requested scan")
        harness.verify(fake.dashboardScanNotice.indexOf("accepted")>=0&&fake.dashboardScanNotice.indexOf("Waiting")>=0,"scan notice reports acceptance and waits for server status")
        harness.verify(!scanButton.enabled,"scan button disables while the request is busy")
        harness.verify(!fake.requestDashboardScan(fake.server,fake.userId,fake._dashboardRouteGeneration)
          &&fake.dashboardScans.length===scansBefore+1,"a duplicate scan attempt while busy sends no second request")
        fake.dashboardScanStatus={available:true,state:"Running",progress:37.5,lastResult:null}
        var scanProgress=harness.find(page,x=>x.objectName==="dashboardScanProgressBar")
        var scanProgressText=harness.find(page,x=>x.objectName==="dashboardScanProgressText")
        harness.verify(scanProgress.visible&&!scanProgress.indeterminate&&scanProgress.value===37.5
          &&scanProgressText.text.indexOf("37.5%")>=0,"Dashboard displays the reported scan percentage")
        harness.verify(!fake.requestDashboardScan(fake.server,fake.userId,fake._dashboardRouteGeneration)
          &&fake.dashboardScans.length===scansBefore+1,"known running scans cannot be started twice")
        fake.dashboardScanStatus={available:true,state:"Running",progress:null,lastResult:null}
        harness.verify(scanProgress.indeterminate&&scanProgressText.text.indexOf("progress not reported")>=0,
          "missing scan percentage stays indeterminate instead of showing a made-up value")
        fake.dashboardScanStatus={available:true,state:"Idle",progress:null,lastResult:{status:"Completed"}}
        fake.dashboardScanRequestPending=false;fake.dashboardScanNotice="Jellyfin reports the RefreshLibrary result: Completed."
        var route=fake._dashboardRouteGeneration,server=fake.server,user=fake.userId
        harness.verify(!fake.requestDashboardScan("https://stale.example.invalid",user,route)
          &&!fake.requestDashboardScan(server,"stale-user",route),"stale server/account Dashboard actions are rejected")
        fake.account={administrator:false}
        harness.verify(!fake.requestDashboardScan(server,user,route)&&fake.dashboardScans.length===scansBefore+1,"a non-administrator cannot submit a Dashboard scan")
        fake.account={administrator:true}
        harness.find(page,x=>x.objectName==="dashboardBack").clicked()
        harness.verify(!fake.dashboardOpen,"dashboard Back returns to browsing")
        harness.verify(fake.mutations.length===0&&fake.profileRequests.length===0,"opening the dashboard never mutates server state")
        harness.dashboardChecked=true
      })
    }
  }
  Timer {id:serverChecks;interval:1300;running:false;onTriggered:{
    var header=app.data[0].contentItem.children[0].children[0]
    var menu=header.data.find(x=>x.objectName==="finarchyServerMenu")
    harness.verify(harness.find(header,x=>x.objectName==="finarchyServerButton")!==null,"server switch button is available in the header")
    harness.verify(!menu.itemAt(0).checkable&&!menu.itemAt(1).checkable&&menu.itemAt(0).indicator===null,"server menu never presents multi-select checkboxes")
    harness.verify(menu.itemAt(0).contentItem.text.indexOf("current")>=0&&menu.itemAt(1).contentItem.text.indexOf("current")<0,"server menu labels only its single active entry as current")
    harness.verify(Qt.colorEqual(menu.itemAt(0).contentItem.color,Commons.Color.accent)&&menu.itemAt(0).contentItem.font.bold&&!menu.itemAt(1).contentItem.font.bold,"active server uses the live theme accent and bold label")
    menu.itemAt(1).triggered()
    harness.verify(fake.server==="http://192.0.2.11:8096"&&fake.connectionEntries.filter(x=>x.active).length===1&&menu.itemAt(1).contentItem.text.indexOf("current")>=0,"server menu selects exactly one independent saved connection")
    harness.verify(Qt.colorEqual(menu.itemAt(1).contentItem.color,Commons.Color.accent)&&Qt.colorEqual(menu.itemAt(0).contentItem.color,Commons.Color.foreground),"server accent moves to the new active entry without leaving stale highlights")
    menu.itemAt(0).triggered()
    fake.inspect(null)
    var search=harness.find(header,x=>x.objectName==="finarchyMediaSearch")
    harness.verify(search!==null&&search.visible&&search.width>=300,"header offers a wide media search field")
    harness.verify(Qt.colorEqual(search.color,Commons.Color.foreground)&&Qt.colorEqual(search.accent,Commons.Color.accent),"search text and accent follow the live Omarchy theme")
    harness.verify(Qt.colorEqual(search.background.color,Commons.Style.controlFill(search.activeFocus,search.hovered||search.hasCursor,Commons.Color.foreground,Commons.Color.accent)),"search background uses the shared theme-aware input fill, not the Qt platform palette")
    harness.verify(harness.find(header,x=>x.objectName==="finarchyNotificationsButton").visible,"header offers the in-app notifications bell")
    var groupButton=harness.find(header,x=>x.objectName==="finarchyJoinGroup")
    var profileButton=harness.find(header,x=>x.objectName==="finarchyProfileButton")
    var closeButton=harness.find(header,x=>x.objectName==="finarchyCloseButton")
    harness.verify(groupButton.visible && groupButton.bordered && profileButton.x+profileButton.width<groupButton.x && groupButton.x+groupButton.width<closeButton.x && groupButton.y===profileButton.y,"Watch Together sits between Profile and Close in the header")
    harness.verify(!header.children.some(x=>x.text==="Sign out"),"main header no longer has a sign-out button")
    fake.serverBusy=true;fake.serverSwitching=true
    var button=harness.find(header,x=>x.objectName==="finarchyServerButton")
    harness.verify(button.enabled&&button.text==="Cancel","connecting server button remains enabled and says Cancel")
    button.clicked()
    harness.verify(!fake.serverBusy&&!fake.serverSwitching&&menu.visible&&menu.itemAt(0).enabled,"Cancel immediately returns to an enabled server selection menu")
    menu.close()
    menu.configure()
    harness.verify(menu.addressDialog.visible&&menu.addressDialog.parent!==null&&harness.find(menu.addressDialog.contentItem,x=>x.objectName==="finarchyConnectionUrl")!==null,"native server manager supports adding named independent connections")
    var addName=harness.find(menu.addressDialog.contentItem,x=>x.objectName==="finarchyConnectionName")
    var addUrl=harness.find(menu.addressDialog.contentItem,x=>x.objectName==="finarchyConnectionUrl")
    var addButton=harness.find(menu.addressDialog.contentItem,x=>x.objectName==="finarchyAddServer")
    addName.text="Private server";addUrl.text="http://192.0.2.12:8096";addButton.clicked()
    var httpPrompt=harness.findObject(menu,x=>x.objectName==="finarchyServerHttpPrompt")
    harness.verify(httpPrompt!==null&&httpPrompt.visible,"adding a private HTTP server asks for Yes/No confirmation")
    var addCalls=fake.connectionRequests.length
    harness.find(httpPrompt.footer,x=>x.objectName==="finarchyHttpDecline").clicked()
    harness.verify(!httpPrompt.visible&&fake.connectionRequests.length===addCalls,"declining the add confirmation saves nothing")
    addButton.clicked();harness.find(httpPrompt.footer,x=>x.objectName==="finarchyHttpAccept").clicked()
    var addRequest=fake.connectionRequests.slice(-1)[0]
    harness.verify(addRequest.action==="add"&&addRequest.params.url==="http://192.0.2.12:8096"&&addRequest.params.allowHttp===true,"accepting the add confirmation saves the private address with permission")
    harness.verify(harness.find(menu.addressDialog.contentItem,x=>x.objectName==="finarchyEditServer_first")!==null,"saved server rows offer Edit beside Remove")
    menu.edit(fake.connectionEntries[0])
    var edit=menu.editDialog.contentItem
    var name=harness.find(edit,x=>x.objectName==="finarchyEditServerName")
    var url=harness.find(edit,x=>x.objectName==="finarchyEditServerUrl")
    var save=harness.find(edit,x=>x.objectName==="finarchySaveServerEdit")
    harness.verify(menu.editDialog.visible&&name.text==="First server"&&url.text===fake.connectionEntries[0].url&&!save.enabled,"server editor opens current values without a spurious change")
    name.text="Renamed server";save.clicked()
    var request=fake.connectionRequests.slice(-1)[0]
    harness.verify(!menu.editDialog.visible&&request.action==="edit"&&request.params.expectedName==="First server"&&request.params.expectedUrl===fake.connectionEntries[0].url&&request.params.name==="Renamed server","server editor submits explicit expected values and closes after success")
    menu.edit(fake.connectionEntries[0]);name=harness.find(menu.editDialog.contentItem,x=>x.objectName==="finarchyEditServerName");name.text="Unsaved rename"
    var calls=fake.connectionRequests.length
    menu.editDialog.close()
    harness.verify(fake.connectionRequests.length===calls&&fake.connectionEntries[0].name==="First server","cancelling server editing never persists the draft")
  }}
  Timer {id:serverCapture;interval:1450;running:false;onTriggered:{
    harness.capture("server-settings")
    var header=app.data[0].contentItem.children[0].children[0]
    header.data.find(x=>x.objectName==="finarchyServerMenu").dismiss()
  }}
   Timer {
     id:homeChecks
     interval:600;running:false
     onTriggered:{
       var page=harness.currentPage()
       harness.capture("home")
        var recentSeriesRow=harness.find(page,x=>x.heading==="Recently added · ΣΕΙΡΕΣ")
        var episode=harness.find(recentSeriesRow,x=>x.objectName==="finarchyMediaCard"&&x.entry.type==="Episode")
       harness.verify(episode!==null&&!episode.landscape&&episode.height>episode.width,"recent episode cards use portrait layout")
       var movie=harness.find(page,x=>x.objectName==="finarchyMediaCard"&&!x.library&&x.entry.type==="Movie")
       harness.verify(movie!==null,"movie poster exists")
       var menu=movie.data.find(x=>x.objectName==="finarchyPosterMenu")
       movie.children.find(x=>x.objectName==="finarchyPosterMore").clicked()
       harness.verify(menu.commands.length===11,"poster menu contains all eleven Jellyfin actions")
       harness.verify(menu.itemAt(0).objectName==="posterAction_play" && menu.itemAt(menu.count-1).objectName==="posterAction_delete","poster playback first and destructive action last")
       harness.verify(menu.x>0,"three-dot button anchors menu to its poster")
       menu.close()
       var continueRow=harness.find(page,x=>x.objectName==="finarchyContinueAfterLibraries")
       var nextAfter=harness.find(page,x=>x.objectName==="finarchyNextUpAfterContinue")
       var nextFirst=harness.find(page,x=>x.objectName==="finarchyNextUpFirst")
       harness.verify(continueRow.visible&&nextAfter.visible&&nextAfter.heading==="Next Up"&&nextAfter.entries[0].type==="Episode","Home shows server-sourced Next Up as an episode row independent of Continue visibility")
        var defaultChildren=continueRow.parent.children
        harness.verify(defaultChildren.indexOf(nextAfter)===defaultChildren.indexOf(continueRow)+1,"Next Up immediately follows Continue watching in the default layout")
       var originalSettings=Object.assign({},fake.clientSettings)
        fake.clientSettings=Object.assign({},originalSettings,{continueFirst:true})
        harness.verify(nextFirst.visible&&!nextAfter.visible,"continueFirst places Next Up in the first-row layout")
        var continueFirstRow=harness.find(page,x=>x.objectName==="finarchyContinueFirst")
        var firstChildren=continueFirstRow.parent.children
        harness.verify(firstChildren.indexOf(nextFirst)===firstChildren.indexOf(continueFirstRow)+1,"first-layout Next Up immediately follows Continue watching")
       fake.clientSettings=Object.assign({},fake.clientSettings,{showContinue:false})
       harness.verify(nextFirst.visible&&!harness.find(page,x=>x.objectName==="finarchyContinueFirst").visible,"Next Up remains independent when Continue watching is hidden")
       fake.nextUpHomeItems=[]
       harness.verify(!nextFirst.visible&&!nextAfter.visible,"empty Next Up results hide the row without placeholder recommendations")
       fake.clientSettings=Object.assign({},fake.clientSettings,{showLibraries:false,showRecent:false,showContinue:false})
       harness.verify(harness.find(page,x=>x.text&&x.text.indexOf("All Home sections are hidden")===0).visible,"all-hidden Home notice accounts for empty Next Up")
       fake.nextUpHomeError="Synthetic optional endpoint failure"
       harness.verify(harness.find(page,x=>x.objectName==="homeNextUpErrorFirst").visible,"optional Next Up failures have a separate Home notice")
       harness.verify(!harness.find(page,x=>x.text&&x.text.indexOf("All Home sections are hidden")===0).visible,"the Next Up failure notice replaces an inaccurate all-hidden notice")
       fake.nextUpHomeError=""
       fake.refreshNextUpItems=[Object.assign({},fake.episodes[1],{id:"feed"})]
       harness.find(page,x=>x.objectName==="homeRefresh").clicked()
       harness.verify(nextFirst.visible&&nextFirst.entries.length===1&&nextFirst.entries[0].id==="feed","Home refresh updates the independent Next Up row")
       fake.refreshNextUpItems=null
       fake.nextUpHomeItems=fake.episodes
       fake.clientSettings=originalSettings
       var help=harness.find(page,x=>x.objectName==="finarchyShortcutHelpButton")
       harness.verify(help.text==="?" && help.tooltipText==="Shortcuts" && help.width===help.height && help.radius===help.width/2,"Home has a circular shortcut button with a Shortcuts tooltip")
       var social=harness.find(page,x=>x.objectName==="finarchyRequestsButton").parent
       harness.verify(harness.find(page,x=>x.objectName==="finarchyDownloads").parent===social && Math.abs(social.x+social.width-social.parent.width)<1 && social.x>help.parent.width,"Home groups Requests and Downloads against the right edge")
       help.clicked()
       var shortcutHelp=app.data[0].contentItem.children[0].data.find(x=>x.objectName==="finarchyShortcutHelp")
       harness.verify(shortcutHelp&&shortcutHelp.visible,"Home opens the in-window keyboard shortcut sheet")
       if(shortcutHelp)shortcutHelp.close()
     }
   }
  Timer {
    id:posterChecks
    interval: 700; running: false
    onTriggered: {
      var movie=harness.find(harness.currentPage(),x=>x.objectName==="finarchyMediaCard"&&!x.library&&x.entry.type==="Movie")
      var play=movie.children.find(x=>x.objectName==="finarchyPosterPlay")
      var art=movie.children.find(x=>x.objectName==="finarchyArtwork")
      harness.verify(play.visible&&Math.abs(play.x+play.width/2-art.width/2)<=0.5&&Math.abs(play.y+play.height/2-art.height/2)<=0.5,"quick-play button is centered on the poster")
      var library=harness.find(harness.currentPage(),x=>x.objectName==="finarchyMediaCard"&&x.library)
      harness.verify(!library.children.find(x=>x.objectName==="finarchyPosterPlay").visible,"library folders do not show a play button")
      var view=harness.currentPage().children[0]
      view.contentY=Math.max(view.originY,Math.min(view.originY+Math.max(0,view.contentHeight-view.height),view.contentY+movie.mapToItem(view,0,0).y-20))
      pointer.mouseMove(movie,5,5,0,Qt.NoButton,Qt.NoModifier)
      var normal=String(play.background.color)
      harness.verify(!play.hovered,"hovering elsewhere on the poster does not highlight Play")
      pointer.mouseMove(movie,play.x+play.width/2,play.y+play.height/2,0,Qt.NoButton,Qt.NoModifier)
      harness.verify(play.hovered&&String(play.background.color)!==normal,"hovering the Play button highlights it")
      fake.capturePlayOnly=true
      pointer.mouseClick(movie,play.x+play.width/2,play.y+play.height/2,Qt.LeftButton,Qt.NoModifier,0)
      harness.verify(fake.playRequests.length===1&&fake.playRequests[0].item.id===movie.entry.id&&fake.playRequests[0].fromStart===false&&fake.detail===null,"center button plays directly without opening details")
      var originalEntry=movie.entry,originalDetails=fake.detail
      movie.entry={id:"bbb",type:"Episode",episodeCode:"S03E01",title:"Episode one",images:originalEntry.images}
      var code=harness.find(movie,x=>x.objectName==="finarchyCardTitle")
      harness.verify(code.visible&&code.text==="S03E01 · Episode one"&&code.textFormat===Text.PlainText&&harness.find(movie,x=>x.objectName==="finarchyEpisodeCode")===null,"episode code precedes the episode name below the artwork, with no poster badge")
      movie.entry=Object.assign({},movie.entry,{episodeCode:"S03E02"})
      harness.verify(code.text==="S03E02 · Episode one","episode name prefixes update when a poster delegate is reused")
      movie.entry=Object.assign({},movie.entry,{episodeCode:null})
      harness.verify(code.text==="Episode one","missing episode metadata preserves the name without invented numbers")
      movie.entry={id:"bbb",type:"Season",isFolder:true,title:"Season 1",images:originalEntry.images}
      harness.verify(play.visible&&play.Accessible.name==="Play season from first episode","season posters expose the same centered play button with explicit first-episode semantics")
      play.clicked()
      harness.verify(fake.playRequests.length===2&&fake.playRequests[1].item.id==="bbb"&&fake.playRequests[1].fromStart===true&&fake.detail===originalDetails,"season Play starts from the beginning without invoking poster-body navigation")
      movie.entry={id:"ddd",type:"Series",isFolder:true,title:"Series"}
      harness.verify(play.visible&&play.Accessible.name==="Play / continue TV show","actual TV-show posters expose the same centred Play button")
      play.clicked()
      harness.verify(fake.playRequests.length===3&&fake.playRequests[2].item.id==="ddd"&&fake.playRequests[2].fromStart===false&&fake.detail===originalDetails,"TV-show poster Play requests continuation, not season-style restart or detail navigation")
      movie.entry=originalEntry
      var recentRow=harness.find(harness.currentPage(),x=>x.heading==="Recently added · Movies")
      var recentMovie=harness.find(recentRow,x=>x.objectName==="finarchyMediaCard"&&x.entry.type==="Movie")
      harness.verify(recentMovie!==null,"recently-added movie card exists independently of Continue watching")
      var previousScroll=view.contentY,playCount=fake.playRequests.length
      fake.captureInspectOnly=true
      view.contentY=Math.max(view.originY,Math.min(view.originY+Math.max(0,view.contentHeight-view.height),view.contentY+recentMovie.mapToItem(view,0,0).y-20))
      ;["Movie","Series","Episode"].forEach(function(type){
        var card=harness.find(recentRow,x=>x.objectName==="finarchyMediaCard"&&x.entry.type===type)
        var clicked=card.entry,before=fake.inspectRequests.length
        harness.verify(pointer.mouseClick(card,5,5,Qt.LeftButton,Qt.NoModifier,0),"recently-added "+type+" poster body receives pointer input")
        var selected=fake.inspectRequests.slice(-1)[0]
        harness.verify(fake.inspectRequests.length===before+1&&selected.id===clicked.id&&selected.type===clicked.type&&selected.title===clicked.title&&selected.id!==fake.sections[0].id,"recently-added "+type+" opens the clicked item, not its library section")
      })
      harness.verify(fake.playRequests.length===playCount&&fake.libraryPath.length===0,"recently-added detail navigation neither starts playback nor browses the library")
      fake.captureInspectOnly=false
      view.contentY=previousScroll
      pointer.mouseClick(movie,5,5,Qt.LeftButton,Qt.NoModifier,0)
      harness.verify(fake.detail!==null&&fake.playRequests.length===3,"clicking the rest of the poster opens details without playing")
      fake.capturePlayOnly=false
      fake.homeView()
      fake.inspect(null)
      harness.checkProgressWarning()
    }
  }
  Timer { id:detailsChecks; interval: 1250; running: false; onTriggered: { harness.verify(harness.currentPage() !== null, "details loaded"); harness.verify(harness.find(harness.currentPage(), x => x.objectName === "finarchyArtwork" && x.candidateIndex === 1) !== null, "broken primary image falls back"); harness.capture("details") } }
  Timer { id:playbackStart; interval: 1500; running: false; onTriggered: fake.play(null) }
  Timer {
    id:playerChecks
    interval: 3100; running: false
    onTriggered: {
      var player = harness.currentPage()
      harness.verify(player.objectName === "finarchyPlayer", "player uses same window")
      harness.verify(harness.find(barFixture,x=>x.objectName==="finarchyPlaybackIndicator").visible,"Finarchy logo retains the active-playback dot")
      var beforeMute=player.userMuted
      barFixture.trayMenuItems.children[4].clicked()
      harness.verify(player.userMuted!==beforeMute && barFixture.solo,"bar mute routes to the current solo player")
      barFixture.trayMenuItems.children[4].clicked()
      harness.verify(player.userMuted===beforeMute,"bar unmute restores previous sound state")
      var trayButton=harness.find(barFixture,x=>x.objectName==="finarchyBarButton")
      var oldSettings=fake.clientSettings
      app.desktopPlayback.publish()
      harness.verify(barFixture.status && barFixture.progress.includes("/") && trayButton.tooltipText.includes("Example movie"),"bar shows elapsed time and title")
      fake.clientSettings=Object.assign({},oldSettings,{privateBar:true})
      harness.verify(!trayButton.tooltipText.includes("Example movie"),"private bar hides titles")
      fake.clientSettings=oldSettings
      trayButton.pressed(Qt.MiddleButton)
      harness.verify(player.paused,"middle click pauses current solo session")
      trayButton.pressed(Qt.MiddleButton)
      harness.verify(!player.paused,"middle click resumes current solo session")
      harness.verify(player.selectedSubtitle === 2, "detail subtitle choice applied")
      var audioMedia=player.data.find(x=>x.objectName==="finarchyMediaPlayer"),audioSource=String(audioMedia.source),audioSession=fake.playing
      audioMedia.pause()
      var position=audioMedia.position
      var rewind=harness.find(player,x=>x.objectName==="finarchyRewindButton"),forward=harness.find(player,x=>x.objectName==="finarchyForwardButton")
      harness.verify(rewind.enabled&&forward.enabled&&player.seekBackMs===15000&&player.seekForwardMs===15000,"native transport exposes enabled fifteen-second rewind and fast-forward controls")
      player.seek(20000);rewind.clicked()
      harness.verify(Math.abs(audioMedia.position-5000)<100,"Rewind performs a real fifteen-second seek")
      forward.clicked()
      harness.verify(Math.abs(audioMedia.position-20000)<100,"Fast forward performs a real fifteen-second seek")
      player.forceActiveFocus();pointer.keyClick(Qt.Key_Left,Qt.NoModifier,0)
      harness.verify(Math.abs(audioMedia.position-5000)<100,"Left arrow seeks backward fifteen seconds in actual media")
      pointer.keyClick(Qt.Key_Right,Qt.NoModifier,0)
      harness.verify(Math.abs(audioMedia.position-20000)<100,"Right arrow seeks forward fifteen seconds in actual media")
      player.seek(position)
      player.selectAudio(9)
      harness.verify(audioMedia.audioTracks.length===2&&audioMedia.activeAudioTrack===1&&player.sample().audioIndex===9,"audio selector maps sparse server indexes onto embedded Qt audio ordinals ("+audioMedia.audioTracks.length+","+audioMedia.activeAudioTrack+","+player.sample().audioIndex+")")
      harness.verify(audioMedia.playbackState===MediaPlayer.PausedState&&String(audioMedia.source)===audioSource&&fake.playing===audioSession,"switching audio preserves the paused player, source and session")
      player.selectAudio(65535);harness.verify(player.audioError!==""&&audioMedia.activeAudioTrack===1,"unavailable audio tracks fail visibly without replacing the active track")
       player.selectAudio(4);audioMedia.play()
       harness.verify(fake.audioChoices.join(",")==="9,4","only valid manual audio selections are remembered")
       harness.verify(audioMedia.activeAudioTrack===0&&player.audioError==="","audio can switch back and clears prior errors")
       var muteButton=harness.find(player,x=>x.objectName==="finarchyMuteButton")
       var volumeSlider=harness.find(player,x=>x.objectName==="finarchyVolumeSlider")
       var beforeMuteVolume=player.sample().volume
       harness.verify(muteButton&&muteButton.Accessible.name==="Mute","existing volume control slot exposes an accessible mute icon")
       muteButton.clicked()
       harness.verify(player.userMuted&&player.sample().muted&&player.sample().volume===0
         &&player.sample().restoreVolume===beforeMuteVolume&&volumeSlider.value===0&&muteButton.Accessible.name==="Unmute",
         "mute sets output and slider to zero while preserving the selected restore level")
       muteButton.clicked()
       harness.verify(!player.userMuted&&!player.sample().muted&&player.sample().volume===beforeMuteVolume
         &&Math.abs(volumeSlider.value-beforeMuteVolume/100)<0.01,"unmute restores audio and the exact retained slider level")
      var wheelArea = harness.find(player, x => x.objectName === "finarchyVideoPointer")
      harness.verify(wheelArea !== null, "video has a wheel input area")
      var initialVolume = player.sample().volume
      function volumeWheel(px, py, ax, ay, inverted) {
        var event = {pixelDelta:{x:px,y:py},angleDelta:{x:ax,y:ay},inverted:inverted,accepted:false}
        player.handleVolumeWheel(event)
        return event.accepted
      }
      harness.verify(volumeWheel(0,25,0,120,false) && player.sample().volume === initialVolume+5, "touchpad up increases volume using pixels, not duplicate angle delta")
      harness.verify(volumeWheel(0,-25,0,-120,false) && player.sample().volume === initialVolume, "touchpad down decreases volume")
      harness.verify(volumeWheel(0,-25,0,-120,true) && player.sample().volume === initialVolume+5, "natural scrolling preserves physical up direction")
      harness.verify(volumeWheel(0,0,0,-120,false) && player.sample().volume === initialVolume, "mouse wheel fallback changes volume by five percent")
      harness.verify(!volumeWheel(40,2,120,0,false) && player.sample().volume === initialVolume, "horizontal gestures do not change volume")
      harness.verify(!volumeWheel(0,0,0,0,false), "empty wheel events ignored")
      volumeWheel(0,10000,0,0,false)
      harness.verify(player.sample().volume === 100, "volume cannot exceed one hundred percent")
      volumeWheel(0,-10000,0,0,false)
      harness.verify(player.sample().volume === 0 && player.sample().muted, "volume clamps to silent at zero")
      volumeWheel(0,400,0,0,false)
      harness.verify(player.sample().volume === initialVolume, "volume slider and audio remain synchronized")
      harness.verify(fake.playbackReports.some(x=>x.action==="start"&&x.sample.playSessionId==="ui-session"&&x.sample.positionMs>=750),"playback starts reporting only after the resume seek is applied")
      harness.verify(player.captionAt(1500).indexOf("Overlapping cue") !== -1, "overlapping subtitle cues")
      harness.verify(player.captionAt(3000) === "Γεια σου — external subtitles", "subtitle timing after seek")
      var panel=app.data[0].contentItem.children[0]
      var menu=panel.children[0].data.find(x=>x.objectName==="finarchyAccountMenu")
      harness.verify(menu.itemAt(4).enabled,"administrator dashboard stays accessible during playback")
      app.navigateAccount("dashboard")
      var navigationDialog=panel.data.find(x=>x.objectName==="finarchyPlaybackNavigation")
      harness.verify(navigationDialog.visible&&fake.playing!==null,"dashboard navigation asks before stopping local playback")
      navigationDialog.reject()
      harness.verify(fake.playing!==null&&!fake.dashboardOpen,"canceling dashboard navigation keeps playback running")
      harness.find(panel,x=>x.objectName==="finarchyHomeButton").clicked()
      harness.verify(navigationDialog.visible&&fake.playing!==null,"Home asks before stopping local playback")
      navigationDialog.reject()
      harness.verify(fake.playing!==null,"canceling Home navigation keeps playback running")
      harness.capture("player")
      // Exercise HUD state independently of native compositor transitions;
      // the existing following test covers the actual fullscreen window.
      player.fullscreen=true
      harness.afterUiFrame(function(){
        var video=harness.find(player,x=>x.objectName==="finarchyVideoOutput")
        pointer.mouseMove(video,video.width/2,video.height/2,0,Qt.NoButton,Qt.NoModifier)
        var timer=player.data.find(x=>x.objectName==="finarchyControlsIdle")
        harness.verify(timer.interval===3000,"fullscreen HUD has a three-second inactivity timeout")
        timer.triggered()
        harness.verify(!player.controlsShown&&player.hudOpacity===0,"fullscreen inactivity hides the transport, title and navigation together")
        harness.verify(!harness.find(player,x=>x.objectName==="finarchyPlayerBackButton").enabled&&!harness.find(player,x=>x.objectName==="finarchyFullscreenButton").enabled,"hidden overlay buttons cannot receive accidental clicks")
        harness.verify(harness.find(player,x=>x.objectName==="finarchySubtitleBackground").visible,"fullscreen HUD fade never hides active subtitles")
        harness.verify(player.data.find(x=>x.objectName==="finarchyPlayerActivity").cursorShape===Qt.BlankCursor,"fullscreen inactivity hides the cursor")
        harness.verify(Math.abs(video.height-player.height)<2,"fullscreen video fills the former bottom transport area")
        pointer.mouseMove(video,video.width/2+20,video.height/2,0,Qt.NoButton,Qt.NoModifier)
        harness.verify(player.controlsShown,"actual pointer movement reveals the fullscreen HUD")
        player.hideControls();player.togglePause()
        harness.verify(player.controlsShown,"pausing reveals playback controls")
        player.hideControls();harness.verify(!player.controlsShown,"paused fullscreen playback can fade without being pinned")
        player.togglePause();player.revealControls()
        player.fullscreen=Qt.binding(function(){return app.playbackFullscreen})
        harness.verify(player.controlsShown,"windowed controls remain visible")
        harness.hudChecked=true
      })
    }
  }
  Timer { id:subtitleOpen; interval: 3250; running: false; onTriggered: harness.find(harness.currentPage(), x => x.objectName === "finarchySubtitleSelector").popup.open() }
  Timer { id:subtitleCapture; interval: 3400; running: false; onTriggered: harness.capture("subtitles-menu") }
  Timer {
    id:fullscreenChecks
    interval: 4500; running: false
    onTriggered: {
      var player = harness.currentPage()
      var selector = harness.find(player, x => x.objectName === "finarchySubtitleSelector")
      harness.verify(selector !== null && selector.model.length === 2, "subtitle menu lists Off and available tracks")
      selector.popup.close()
      selector.activated(0)
      harness.verify(player.captionAt(1500) === "" && fake.selectedSubtitle === -1, "Off clears subtitles")
      selector.activated(1)
      harness.verify(player.captionAt(1500) !== "", "subtitle can be re-enabled")
      player.togglePause()
      harness.verify(player.data.some(x => x.objectName === "finarchyMediaPlayer" && x.playbackState === MediaPlayer.PausedState), "pause control")
      harness.verify(fake.playbackReports.some(x=>x.action==="progress"&&x.sample.paused),"pausing immediately reports the current progress")
      var fullscreenButton = harness.find(player, x => x.objectName === "finarchyFullscreenButton")
      var media = player.data.find(x => x.objectName === "finarchyMediaPlayer")
      var source = String(media.source), session = fake.playing
      var back=harness.find(player,x=>x.objectName==="finarchyPlayerBackButton"),video=harness.find(player,x=>x.objectName==="finarchyVideoOutput")
      harness.verify(back!==null&&back.text===""&&back.x<video.width/2&&back.y<video.height/2,"Back is an accessible arrow overlay in the top-left video corner")
      harness.verify(fullscreenButton.text===""&&fullscreenButton.x>video.width/2&&fullscreenButton.y>video.height/2,"fullscreen is an icon overlay in the bottom-right video corner")
      harness.verify(fullscreenButton !== null && fullscreenButton.Accessible.name === "Fullscreen" && !app.playbackFullscreen, "playback offers a fullscreen button and starts windowed")
      pointer.mouseClick(fullscreenButton,fullscreenButton.width/2,fullscreenButton.height/2,Qt.LeftButton,Qt.NoModifier,0)
      harness.verify(app.playbackFullscreen && app.data[0].fullscreen && player.fullscreen, "fullscreen button requests native fullscreen on the existing window")
      harness.verify(fullscreenButton.Accessible.name === "Exit fullscreen" && !harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHeader").visible, "fullscreen hides the browsing header and offers an exit button")
      harness.verify(harness.currentPage() === player && String(media.source) === source && fake.playing === session && media.playbackState === MediaPlayer.PausedState, "fullscreen preserves the player, stream, session and pause state")
      var previousNotice=fake.notice,previousError=fake.playbackSyncError
      fake.notice="Synthetic playback notice";fake.playbackSyncError="Synthetic progress-save error"
      player.hideControls()
      harness.verify(!app.fullscreenHudShown&&!harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyNotice").enabled&&!harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyPlaybackSync").enabled,"fullscreen inactivity also hides notice and sync-status UI instead of leaving permanent banners")
      player.revealControls()
      harness.verify(app.fullscreenHudShown&&fake.playbackSyncError==="Synthetic progress-save error"&&fake.notice==="Synthetic playback notice","input reveals fullscreen status without clearing errors or notices")
      fake.notice=previousNotice;fake.playbackSyncError=previousError
      player.escapePlayback()
      harness.verify(!app.playbackFullscreen && fake.playing === session && harness.currentPage() === player, "Escape leaves fullscreen without stopping playback")
      fullscreenButton.clicked()
      fullscreenButton.clicked()
      harness.verify(!app.playbackFullscreen && fullscreenButton.Accessible.name === "Fullscreen", "fullscreen button also restores windowed playback")
      fullscreenButton.clicked()
      player.seek(2000)
    }
  }
  Timer { id:closePlayback;interval:5000;running:false;onTriggered:{
    harness.verify(fake.playbackReports.some(x=>x.action==="checkpoint"),"player checkpoints progress during playback")
    harness.verify(fake.playbackReports.some(x=>x.action==="progress"&&x.sample.paused&&Math.abs(x.sample.positionMs-2000)<100),"seeking reports the actual settled position")
    app.close()
    harness.verify(!app.playbackFullscreen, "closing fullscreen playback resets the window state")
    harness.verify(fake.stopReports[fake.stopReports.length-1].sample.positionMs>=1900,"closing the window captures final progress before destroying the player")
    app.open("")
  } }
  Timer { id:actionStart;interval:5200; running:false; onTriggered:{harness.verify(fake.detail!==null,"Back preserves item details");fake.homeView();harness.actionTestsReady=true} }
  Timer {
    property int step:0
    interval:350; running:true; repeat:true
    onTriggered:{
      if(!harness.actionTestsReady||!harness.currentPage()||harness.currentPage().objectName==="finarchyPlayer"||fake.detail)return
      var modes=["collection","playlist","metadata","images","subtitles","identify","info","refresh","delete"]
      if(step>0&&modes[step-1]==="metadata"){
        var controller=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyItemActionController")
        var editor=controller?controller.activeEditor:null
        harness.verify(editor!==null,"metadata editor is rendered in the modal")
        if(editor){
          var genres=harness.find(editor,x=>x.objectName==="metadataList_Genres")
          genres.text="Drama, Adventure"
          genres.textEdited()
          harness.verify(editor.collectFields().Genres[1]==="Adventure","metadata save reads current input before focus changes")
          harness.verify(editor.dirty,"metadata changes are tracked for discard confirmation")
          var rating=harness.find(editor,x=>x.objectName==="metadataField_CommunityRating")
          rating.text="7."
          rating.textEdited()
          harness.verify(rating.text==="7.","typing decimal ratings preserves the intermediate decimal point")
          rating.text="7.5"
          rating.textEdited()
          harness.verify(editor.collectFields().CommunityRating===7.5&&editor.collectFields().Genres[1]==="Adventure","editing another field does not lose pending metadata input")
          var year=harness.find(editor,x=>x.objectName==="metadataField_ProductionYear")
          year.text="invalid"
          harness.verify(editor.collectFields()===null,"invalid numeric metadata is rejected rather than silently ignored")
          year.text=""
          controller.cancel()
          harness.verify(fake.actionMode==="metadata"&&typeof controller.pendingConfirmation==="function","closing dirty metadata requires confirmation")
        }
      }
      if(step<modes.length){fake.beginItemAction(fake.continueItems[0],modes[step]);harness.verify(fake.actionMode===modes[step],"action panel loads "+modes[step]);step++}
      else {fake.closeItemAction();harness.verify(fake.mutations.length===0,"opening menus never mutates server content");harness.profileTestsReady=true;stop()}
    }
  }
  Timer {
    id:profileChecks
    property int step: 0
    interval: 150; running: true; repeat: true
    onTriggered: {
      if (!harness.profileTestsReady || harness.capturesPending) return
      if(harness.profileBusy){harness.suppressedReentries++;return}
      harness.profileBusy=true
      try {
      var page=harness.currentPage()
      if(step===74&&!harness.stepReady(step,harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerLogo").status===Image.Ready,"server image decoded"))return
      if(step===75&&!harness.stepReady(step,harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerLogo").status===Image.Error,"invalid image rejected"))return
      if(step===93||step===97){
        var avatar=harness.find(page,x=>x.objectName===(step===93?"usersAvatar_11111111111111111111111111111111":"usersSelectedAvatar"))
        if(!harness.stepReady(step,avatar&&avatar.imageReady,"avatar decoded"))return
      }
      if(step===100){
        var poster=harness.find(app.notificationPopup.contentItem,x=>x.objectName==="finarchyNotificationPoster"&&x.candidates.length===2)
        if(!harness.stepReady(step,poster&&poster.candidateIndex===1&&poster.children[0].status===Image.Ready,"inbox fallback decoded"))return
      }
      if(step===109){
        var items=barFixture.trayMenuItems
        if(!harness.stepReady(step,barFixture.trayMenu.open&&items.Window.window&&items.Window.window.active&&items.children[0].activeFocus,"tray surface active and Reload focused"))return
      }
      if(step===1091&&!harness.stepReady(step,barFixture.trayMenuItems.children[1].activeFocus,"Down moved focus to Exit"))return
      function dialog(){return page.data.find(x=>x.objectName==="profileConfirmation")}
      if(step===0){
        var header=app.data[0].contentItem.children[0].children[0]
        header.data.find(x=>x.objectName==="finarchyAccountMenu").itemAt(2).triggered()
      }else if(step===1){
        harness.verify(page.objectName==="finarchyProfile","My profile opens a native page inside the same window")
        harness.verify(harness.find(page,x=>x.objectName==="profileValue_Name").textFormat===TextEdit.PlainText,"native account details never render remote markup")
        harness.verify(fake.profileRequests.length===0,"opening native profile never changes server content")
        page.requestTab(1)
      }else if(step===2){
        var editor=page.passwordEditor
        var current=harness.find(editor,x=>x.objectName==="profileCurrentPassword")
        var password=harness.find(editor,x=>x.objectName==="profileNewPassword")
        var repeat=harness.find(editor,x=>x.objectName==="profileConfirmPassword")
        current.text="old-test-password"; password.text="new-test-password"; repeat.text="mismatch"
        harness.verify(current.echoMode===TextInput.Password&&password.echoMode===TextInput.Password,"native password inputs are masked")
        harness.verify(!editor.validate()&&fake.profileRequests.length===0,"password mismatches are rejected locally")
        repeat.text=password.text
        harness.find(editor,x=>x.objectName==="profileSavePassword").clicked()
        harness.verify(page.pendingAction==="password"&&fake.profileRequests.length===0,"password change requires separate confirmation")
        dialog().accept()
        harness.verify(fake.profileRequests.length===1&&fake.profileRequests[0].action==="password.change","confirmed password change uses native profile RPC")
        harness.verify(current.text===""&&password.text===""&&repeat.text==="","password fields clear before submission")
        password.text="discard-test"
        app.navigateAccount("dashboard")
        harness.verify(page.pendingAction==="leave"&&fake.profileOpen&&!fake.dashboardOpen,"dashboard navigation from a dirty profile prompts before discarding")
        dialog().reject()
        harness.verify(password.text==="discard-test"&&editor.dirty,"canceling dashboard navigation preserves profile password edits")
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(page.pendingAction==="leave"&&fake.profileOpen,"Home protects unsaved profile changes")
        dialog().reject()
        harness.verify(password.text==="discard-test"&&editor.dirty,"canceling Home preserves profile edits")
        page.requestBack()
        dialog().reject()
        harness.verify(fake.profileOpen&&editor.dirty,"canceling discard keeps the native profile open")
        page.requestBack();dialog().accept()
      }else if(step===3){
        harness.verify(!fake.profileOpen,"confirmed Back returns to browsing")
        fake.openProfile()
      }else if(step===4){page.requestTab(2)
      }else if(step===5){
        var editor=page.policyEditor
        var admin=harness.find(page,x=>x.objectName==="policyField_IsAdministrator")
        var disabled=harness.find(page,x=>x.objectName==="policyField_IsDisabled")
        var download=harness.find(page,x=>x.objectName==="policyField_EnableContentDownloading")
        var sessions=harness.find(page,x=>x.objectName==="policyField_MaxActiveSessions")
        var devices=harness.find(page,x=>x.objectName==="policyField_EnabledDevices")
        harness.verify(editor.canEdit&&!editor.dirty&&download.enabled,"administrators get native permission editors without spurious changes")
        harness.verify(!admin.enabled&&!disabled.enabled,"self administrator and disabled flags are protected")
        sessions.text="1.5"
        harness.verify(editor.changes()===null&&fake.profileRequests.length===1,"permission limits reject non-integers locally")
        sessions.text="0"
        devices.text="not JSON"
        harness.verify(editor.changes()===null&&fake.profileRequests.length===1,"invalid permission-list JSON never submits")
        devices.text="[]"
        download.checked=false
        harness.verify(editor.dirty,"permission changes participate in unsaved-change tracking")
        page.requestTab(3);dialog().reject()
        harness.verify(page.selectedTab===2&&editor.dirty,"unsaved permissions prompt before switching sections")
        harness.find(page,x=>x.objectName==="profileDiscardPolicy").clicked();dialog().accept()
        harness.verify(!editor.dirty&&download.checked&&fake.profileRequests.length===1,"discard resets permission controls without a server write")
        download.checked=false;sessions.text="3"
        var sync=harness.find(page,x=>x.objectName==="policyField_SyncPlayAccess")
        sync.currentIndex=1
        devices.text='["device-one"]'
        harness.find(page,x=>x.objectName==="profileSavePolicy").clicked()
        harness.verify(page.pendingAction==="policy"&&fake.profileRequests.length===1,"saving administrator permissions requires confirmation")
        dialog().accept()
        var saved=fake.profileRequests[1]
        harness.verify(saved.action==="policy.save"&&saved.args.changes.EnableContentDownloading===false&&saved.args.changes.MaxActiveSessions===3&&saved.args.changes.SyncPlayAccess==="JoinGroups"&&saved.args.changes.EnabledDevices[0]==="device-one","native permission controls submit a typed policy patch")
      }else if(step===6){
        harness.verify(!page.policyEditor.dirty,"successful permission save refreshes the native policy")
        page.requestTab(3)
      }else if(step===7){
        var subtitle=harness.find(page,x=>x.objectName==="policyField_SubtitleMode")
        var protectedValue=harness.find(page,x=>x.objectName==="profileValue_EnableLocalPassword")
        harness.verify(subtitle!==null&&subtitle.currentText==="Smart"&&protectedValue.readOnly,"stored preferences have native controls while password-related settings stay read-only")
        subtitle.currentIndex=1
        harness.verify(page.dirty,"preference edits participate in profile draft guards")
        page.requestTab(0);dialog().reject()
        harness.verify(page.selectedTab===3&&page.dirty,"canceling section navigation preserves preference edits")
        page.preferencesEditor.requestSave()
        harness.verify(page.pendingAction==="preferences"&&fake.profileRequests.length===2,"saving preferences requires confirmation")
        dialog().accept()
        var preferenceSave=fake.profileRequests[2]
        harness.verify(preferenceSave.action==="configuration.save"&&preferenceSave.args.changes.SubtitleMode==="Always"&&preferenceSave.args.expected.SubtitleMode==="Smart","stored preference save sends a typed patch and loaded expected values")
        page.preferencesEditor.discard()
        harness.verify(!page.dirty,"discard restores stored preference controls")
        page.requestTab(0)
      }else if(step===8){
        var remove=harness.find(page,x=>x.objectName==="profileDeleteImage")
        remove.clicked();dialog().reject()
        harness.verify(fake.profileRequests.length===3,"canceling avatar deletion sends no mutation")
        remove.clicked();dialog().accept()
        harness.verify(fake.profileRequests.length===4&&fake.profileRequests[3].action==="image.delete","avatar deletion requires explicit confirmation")
        fake.profileBusy=true;fake.profileData=null;page.requestBack()
        harness.verify(!fake.profileOpen,"Back can cancel a pending read-only profile load")
        fake.openProfile()
        fake.profileData=Object.assign({},fake.profileData,{canEdit:false,canEditPolicy:false,canResetPassword:false,policy:{IsAdministrator:false,EnableUserPreferenceAccess:false}})
      }else if(step===9){page.requestTab(1)
      }else if(step===10){
        harness.verify(!harness.find(page,x=>x.objectName==="profileSavePassword").visible,"restricted accounts have no editable password controls")
        page.requestTab(2)
      }else if(step===11){
        var value=harness.find(page,x=>x.objectName==="profileValue_IsAdministrator")
        harness.verify(value!==null&&value.readOnly&&!harness.find(page,x=>x.objectName==="profileSavePolicy").visible,"non-administrators retain read-only permissions with no save action")
        fake.closeProfile()
        fake.dashboardOpen=true
        fake.openUsers()
      }else if(step===12){
        harness.verify(page.objectName==="finarchyUsers","Users opens natively inside the dashboard window")
        harness.verify(fake.usersMutations.length===0,"opening Users never changes accounts")
        page.select("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
      }else if(step===13){
        var title=harness.find(page,x=>x.objectName==="usersSelectedName")
        harness.verify(title.textFormat===Text.PlainText&&title.text.indexOf("<b>")===0,"admin account names remain plain text")
        harness.verify(!harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerButton").enabled,"Users guards drafts against header server navigation")
        harness.find(page,x=>x.objectName==="policyField_IsDisabled").checked=true
        harness.find(page,x=>x.objectName==="usersSavePolicy").clicked()
        harness.verify(page.pendingAction==="policy.save"&&fake.usersMutations.length===0,"disabling an account requires explicit confirmation")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        page.requestBack()
        harness.verify(page.pendingAction==="leave"&&fake.usersOpen,"dirty user policy prompts before Back")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        harness.verify(page.dirty,"canceling discard preserves user edits")
        app.close()
        harness.verify(app.opened&&page.pendingAction==="leave","closing the window guards unsaved user changes")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        fake.usersSaving=true;app.close()
        harness.verify(app.opened,"window close cannot interrupt a pending user save")
        fake.usersSaving=false
        harness.find(page,x=>x.objectName==="usersSavePolicy").clicked()
        page.data.find(x=>x.objectName==="usersConfirmation").accept()
        harness.verify(fake.usersMutations.length===1&&fake.usersMutations[0].args.changes.IsDisabled===true,"confirmed user policy submits the selected account patch")
      }else if(step===14){
        var pw=harness.find(page,x=>x.objectName==="usersPassword"),again=harness.find(page,x=>x.objectName==="usersPasswordAgain")
        harness.verify(pw.echoMode===TextInput.Password&&again.echoMode===TextInput.Password,"admin password controls are masked")
        pw.text="synthetic-password";again.text="mismatch";page.requestPassword()
        harness.verify(fake.usersMutations.length===1&&fake.usersError!=="","admin password mismatch never submits")
        again.text=pw.text;page.requestPassword()
        page.data.find(x=>x.objectName==="usersConfirmation").accept()
        harness.verify(fake.usersMutations[1].action==="password.set"&&pw.text===""&&again.text==="","confirmed password change clears sensitive fields")
      }else if(step===15){
        harness.find(page,x=>x.objectName==="usersDelete").clicked()
        var userDialog=page.data.find(x=>x.objectName==="usersConfirmation")
        harness.verify(!userDialog.standardButton(Controls.Dialog.Yes).enabled,"user deletion requires typing the account name")
        userDialog.reject()
        harness.verify(fake.usersMutations.length===2,"canceling user deletion is read-only")
        page.create()
      }else if(step===16){
        harness.find(page,x=>x.objectName==="usersName").text="Synthetic new account"
        harness.find(page,x=>x.objectName==="usersPassword").text="synthetic-initial-password"
        harness.find(page,x=>x.objectName==="usersPasswordAgain").text="synthetic-initial-password"
        page.requestPassword()
        harness.verify(page.pendingAction==="create","account creation requires confirmation")
        page.data.find(x=>x.objectName==="usersConfirmation").accept()
        harness.verify(fake.usersMutations[2].action==="create","confirmed creation uses the admin Users protocol")
        page.select("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
      }else if(step===17){
        fake.usersNeedsRefresh=true;fake.usersError="Refresh before retrying"
        harness.verify(!harness.find(page,x=>x.objectName==="usersSavePolicy").enabled,"uncertain mutation errors prevent blind resubmission")
        fake.usersNeedsRefresh=false;fake.usersError=""
        fake.usersData=Object.assign({},fake.usersData,{own:true})
      }else if(step===18){
        harness.verify(!harness.find(page,x=>x.objectName==="usersDelete").visible&&!harness.find(page,x=>x.objectName==="usersSavePassword").visible,"signed-in account hides destructive/password admin controls")
        app.close()
        harness.verify(!app.opened&&!app.data[0].visible,"window visibility still follows open state after a canceled dirty-close prompt")
        fake.closeUsers();fake.dashboardOpen=true
        app.open("");fake.openLibraries()
      }else if(step===19){
        harness.verify(page.objectName==="finarchyLibraries","Libraries opens inside the native dashboard window")
        harness.verify(fake.libraryMutations.length===0,"opening Libraries never changes server state")
        var pending=harness.find(page,x=>x.objectName==="librariesEntry_")
        var valid=harness.find(page,x=>x.objectName==="librariesEntry_dddddddddddddddddddddddddddddddd")
        var pendingNotice=harness.find(page,x=>x.objectName==="librariesPendingIdentityNotice")
        harness.verify(pending&&!pending.enabled&&pending.text.indexOf("<b>Pending library</b>")===0,"unresolved library remains visible and read-only without a fabricated ID")
         harness.verify(pendingNotice.visible&&pendingNotice.textFormat===Text.PlainText,"unresolved library explanation is visible plain text")
         harness.verify(valid&&valid.enabled,"valid library remains accessible beside unresolved entries")
         var tileName=harness.find(valid,x=>x.objectName==="librariesTileName"),tileType=harness.find(valid,x=>x.objectName==="librariesTileType")
         harness.verify(tileName.textFormat===Text.PlainText&&tileName.horizontalAlignment===Text.AlignHCenter
           &&tileType.text==="Movies"&&tileType.horizontalAlignment===Text.AlignHCenter,"tile name and library type are centered, plain-text labels")
        pointer.mouseClick(pending,pending.width/2,pending.height/2,Qt.LeftButton,Qt.NoModifier,0)
        harness.verify(!fake.libraryAdminData&&fake.libraryMutations.length===0,"clicking unresolved library never opens an editor or starts a write or scan")
         pointer.mouseClick(valid,valid.width/2,valid.height/2,Qt.LeftButton,Qt.NoModifier,0)
         harness.verify(fake.libraryAdminData&&fake.libraryMutations.length===0,"clicking library artwork opens details without writing")
      }else if(step===20){
        var title=harness.find(page,x=>x.objectName==="librariesSelectedName")
        harness.verify(title.textFormat===Text.PlainText&&title.text.indexOf("<b>")===0,"library names are rendered as plain text")
        harness.verify(!harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerButton").enabled,"library drafts block header server navigation")
        harness.find(page,x=>x.objectName==="policyField_EnableRealtimeMonitor").checked=true
        page.requestBack()
        var libraryDialog=page.data.find(x=>x.objectName==="librariesConfirmation")
        harness.verify(page.pendingAction==="leave"&&fake.librariesOpen,"library option drafts prompt before Back")
        libraryDialog.reject()
        harness.verify(page.dirty,"canceling library discard preserves edits")
        page.requestOptions()
        harness.verify(page.pendingAction==="options.save"&&fake.libraryMutations.length===0,"library option writes require explicit confirmation")
        libraryDialog.accept()
        harness.verify(fake.libraryMutations[0].action==="options.save"&&fake.libraryMutations[0].args.changes.EnableRealtimeMonitor===true,"library controls submit a typed option patch")
      }else if(step===21){
        page.requestScan()
        var libraryDialog=page.data.find(x=>x.objectName==="librariesConfirmation")
        harness.verify(page.pendingAction==="scan"&&fake.libraryMutations.length===1,"library refresh is never started by opening or selecting a library")
        libraryDialog.accept()
        harness.verify(fake.libraryMutations[1].action==="scan"&&fake.librariesNotice.indexOf("not confirmed")>=0,"scan request is not presented as scan completion")
        harness.find(page,x=>x.objectName==="librariesAddPath").text="/mock/second"
        page.requestPath("path.add","/mock/second")
        libraryDialog.accept()
        harness.verify(fake.libraryMutations[2].action==="path.add"&&fake.libraryMutations[2].args.path==="/mock/second","adding a server folder requires confirmation")
      }else if(step===22){
        harness.find(page,x=>x.objectName==="librariesRemove").clicked()
        var libraryDialog=page.data.find(x=>x.objectName==="librariesConfirmation")
        harness.verify(!libraryDialog.standardButton(Controls.Dialog.Yes).enabled,"library removal requires typing its exact name")
        libraryDialog.reject()
        harness.verify(fake.libraryMutations.length===3,"canceling library removal does not mutate Jellyfin")
        page.create()
      }else if(step===23){
        harness.find(page,x=>x.objectName==="librariesName").text="Synthetic new library"
        harness.find(page,x=>x.objectName==="librariesCreatePaths").text="/mock/one\n/mock/two"
        page.requestCreate()
        harness.verify(page.pendingAction==="create"&&page.pendingArgs.paths.length===2,"new library uses explicitly entered server folders")
        page.data.find(x=>x.objectName==="librariesConfirmation").accept()
        harness.verify(fake.libraryMutations[3].action==="create","native library creation submits only after confirmation")
        page.select("dddddddddddddddddddddddddddddddd")
      }else if(step===24){
        fake.librariesNeedsRefresh=true;fake.librariesError="Refresh before retrying"
        harness.verify(!harness.find(page,x=>x.objectName==="librariesSaveOptions").enabled,"uncertain library writes block resubmission")
        fake.librariesNeedsRefresh=false;fake.librariesError=""
        harness.find(page,x=>x.objectName==="policyField_SaveLocalMetadata").checked=true
        app.close()
        harness.verify(app.opened&&page.pendingAction==="leave","closing the window protects library drafts")
        page.data.find(x=>x.objectName==="librariesConfirmation").reject()
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(page.pendingAction==="leave"&&fake.librariesOpen,"Home protects unsaved library configuration")
        page.data.find(x=>x.objectName==="librariesConfirmation").reject()
        fake.librariesSaving=true;app.close()
        harness.verify(app.opened,"window close cannot interrupt a submitted library change")
        fake.librariesSaving=false
        page.refresh();page.data.find(x=>x.objectName==="librariesConfirmation").accept()
      }else if(step===25){
        app.close()
        harness.verify(!app.opened&&!app.data[0].visible,"library close guard preserves window visibility binding")
        app.open("");fake.refreshAccount();fake.openProfile()
      }else if(step===26){
        var header=app.data[0].contentItem.children[0].children[0]
        var menu=header.data.find(x=>x.objectName==="finarchyAccountMenu")
        harness.find(header,x=>x.objectName==="finarchyProfileButton").clicked()
        harness.verify(menu.itemAt(4).visible&&menu.itemAt(4).enabled,"administrators can access Server dashboard while inside My profile")
        menu.itemAt(4).triggered();menu.close()
        harness.verify(fake.dashboardOpen&&!fake.profileOpen,"dashboard navigation leaves a clean native profile")
      }else if(step===27){
        harness.verify(page.objectName==="finarchyDashboard","dashboard renders after navigating from My profile")
        fake.openUsers()
      }else if(step===28){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyProfileButton").enabled,"account menu remains accessible from Users")
        page.select("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
      }else if(step===29){
        harness.find(page,x=>x.objectName==="policyField_IsDisabled").checked=true
        app.navigateAccount("dashboard")
        harness.verify(page.pendingAction==="leave"&&fake.usersOpen,"dashboard navigation protects unsaved user policies")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        harness.verify(page.dirty&&fake.usersOpen,"canceling dashboard navigation preserves Users edits")
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(page.pendingAction==="leave"&&fake.usersOpen,"Home protects unsaved administrator user edits")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        app.navigateAccount("dashboard");page.data.find(x=>x.objectName==="usersConfirmation").accept()
        harness.verify(!fake.usersOpen&&fake.dashboardOpen,"confirmed dashboard navigation exits Users")
      }else if(step===30){fake.openLibraries()
      }else if(step===31){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyProfileButton").enabled,"account menu remains accessible from Libraries")
        app.navigateAccount("dashboard")
        harness.verify(!fake.librariesOpen&&fake.dashboardOpen,"dashboard is accessible from the Libraries menu")
        fake.account={administrator:false,urls:{dashboard:"https://example.invalid/web/#/dashboard"}}
        var header=app.data[0].contentItem.children[0].children[0]
        var menu=header.data.find(x=>x.objectName==="finarchyAccountMenu")
        harness.verify(!menu.itemAt(4).visible&&menu.itemAt(4).height===0,"normal accounts have no visible or greyed-out dashboard item")
        fake.closeDashboard();app.navigateAccount("dashboard")
        harness.verify(!fake.dashboardOpen,"normal accounts cannot navigate to a dashboard through App")
        fake.inspect(null);fake.libraryPath=[{id:"bbb",name:"Synthetic folder"}]
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(fake.detail===null&&fake.libraryPath.length===0&&!fake.dashboardOpen,"Home returns normal users from details and library browsing to the main screen")
        fake.refreshAccount();fake.openProfile()
      }else if(step===32){
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(!fake.profileOpen&&!fake.dashboardOpen,"Home leaves My profile for the main screen")
        fake.dashboardOpen=true;fake.openUsers()
      }else if(step===33){
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(!fake.usersOpen&&!fake.dashboardOpen,"Home leaves Users and the administrator dashboard")
        fake.dashboardOpen=true;fake.openLibraries()
      }else if(step===34){
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(!fake.librariesOpen&&!fake.dashboardOpen,"Home leaves Libraries and the administrator dashboard")
        var header=app.data[0].contentItem.children[0].children[0]
        header.anchors.right=undefined
        header.width=420
      }else if(step===35){
        var home=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton")
        var server=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerButton")
        var profile=harness.find(server.parent,x=>x.objectName==="finarchyProfileButton")
        var bell=harness.find(server.parent,x=>x.objectName==="finarchyNotificationsButton")
        var field=harness.find(server.parent,x=>x.objectName==="finarchyMediaSearch")
        harness.verify(home.visible && home.text==="⌂" && home.x+home.width<=profile.x,"compact Home and Profile controls do not overlap")
        harness.verify(field.width>0 && field.x+field.width<=bell.x && bell.x+bell.width<=server.x && server.y>=profile.y+profile.height,"compact search, notifications and Server fit on a separate row")
        fake.openDashboard()
      }else if(step===36){
        harness.find(app.data[0].contentItem,x=>x.objectName==="settingsAdmin_plugins").clicked()
      }else if(step===37){
        harness.verify(page.objectName==="finarchyPlugins"&&fake.pluginMutations.length===0,"Plugins opens natively without mutations")
        page.choose(fake.pluginsData.installed[0])
      }else if(step===38){
        var title=harness.find(page,x=>x.objectName==="pluginsSelectedName")
        harness.verify(title.textFormat===Text.PlainText&&title.text.indexOf("<b>")===0,"plugin names and descriptions remain plain text")
        page.confirm("uninstall")
        var pluginDialog=page.data.find(x=>x.objectName==="pluginsConfirmation")
        harness.verify(!pluginDialog.standardButton(Controls.Dialog.Yes).enabled&&fake.pluginMutations.length===0,"plugin uninstall requires exact-name confirmation")
        pluginDialog.reject()
        harness.verify(fake.pluginMutations.length===0,"canceling plugin uninstall is read-only")
        page.confirm("uninstall")
        harness.find(pluginDialog.contentItem,x=>x.objectName==="pluginsRemoveName").text=page.selected.name
        pluginDialog.accept()
        harness.verify(fake.pluginMutations.length===1&&fake.pluginMutations[0].action==="uninstall"&&fake.pluginMutations[0].args.confirmName==="<b>Synthetic plugin</b>","confirmed plugin uninstall targets one exact installed version")
        page.choose(fake.pluginsData.installed[0])
        harness.find(page,x=>x.objectName==="pluginsFindReleases").clicked()
      }else if(step===39){
        harness.verify(fake.pluginsTab==="catalog"&&page.rows.length===1,"installed plugin can find releases in the native catalog")
        page.choose(page.rows[0])
      }else if(step===40){
        var versions=harness.find(page,x=>x.objectName==="pluginsVersions")
        harness.verify(harness.find(page,x=>x.objectName==="pluginsUpdate").enabled&&!harness.find(page,x=>x.objectName==="pluginsInstall").enabled,"catalog distinguishes updates from new installs")
        harness.capture("plugins-catalog")
        versions.currentIndex=1
      }else if(step===41){
        harness.verify(!harness.find(page,x=>x.objectName==="pluginsUpdate").enabled&&!harness.find(page,x=>x.objectName==="pluginsInstall").enabled,"unmet ABI releases cannot be installed or updated")
        harness.find(page,x=>x.objectName==="pluginsVersions").currentIndex=0
        page.confirm("update")
        var pluginDialog=page.data.find(x=>x.objectName==="pluginsConfirmation")
        harness.verify(page.pendingAction==="update"&&page.confirmationText.indexOf("NEVER restart")>=0&&fake.pluginMutations.length===1,"plugin update shows server-code trust and no-restart confirmation")
        pluginDialog.reject()
        harness.verify(fake.pluginMutations.length===1,"canceling plugin update is read-only")
        page.confirm("update");pluginDialog.accept()
        harness.verify(fake.pluginMutations.length===2&&fake.pluginMutations[1].args.version==="2.0.0.0"&&fake.pluginMutations[1].args.revision.length===64,"confirmed update pins the selected catalog release")
      }else if(step===42){
        harness.verify(harness.find(page,x=>x.objectName==="pluginsRestartPending").visible,"pending Jellyfin restart is indicated without a restart action")
        page.choose(fake.pluginsData.installed[0]);fake.pluginsNeedsRefresh=true
        harness.verify(!harness.find(page,x=>x.objectName==="pluginsUninstall").enabled,"uncertain plugin results block further writes")
        fake.pluginsNeedsRefresh=false;fake.pluginsSaving=true;fake.pluginsBusy=true
        app.navigateAccount("home");app.close()
        harness.verify(app.opened&&fake.pluginsOpen,"pending plugin writes block Home and window close")
        fake.pluginsSaving=false;fake.pluginsBusy=false;app.navigateAccount("dashboard")
      }else if(step===43){
        harness.verify(page.objectName==="finarchyDashboard"&&!fake.pluginsOpen,"Plugins can navigate back to the administrator dashboard")
        fake.openPlugins()
      }else if(step===44){
        harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").clicked()
        harness.verify(!fake.pluginsOpen&&!fake.dashboardOpen,"Home leaves Plugins for the main screen")
        fake.openDashboard()
      }else if(step===45){
        harness.find(app.data[0].contentItem,x=>x.objectName==="settingsAdmin_tasks").clicked()
       }else if(step===46){
         harness.verify(page.objectName==="finarchyTasks"&&fake.taskMutations.length===0,"Scheduled tasks opens natively with no side effects")
         harness.verify(page.groups.map(group=>group.name).join("|")==="Library|Other tasks|Synthetic maintenance","scheduled tasks are grouped by category with an uncategorized fallback")
         var row=harness.find(page,x=>x.objectName==="tasksEntry_66666666666666666666666666666666")
         var rowTitle=harness.find(row,x=>x.objectName==="tasksRowTitle")
         harness.verify(rowTitle.textFormat===Text.PlainText&&rowTitle.text==="<b>Synthetic task</b>"&&row.lastRun.includes("Took 1 minute")&&row.lastRun.includes("Failed"),"task row shows plain-text name, last-run duration and result")
         harness.verify(harness.find(page,x=>x.objectName==="tasksEntry_library").taskState==="Running · 40%","running task rows show server-reported progress")
         var filter=harness.find(page,x=>x.objectName==="tasksSearch")
         filter.text="maintenance"
         harness.verify(page.groups.length===1&&page.groups[0].name==="Synthetic maintenance","filtering by category removes other groups")
         filter.text="extract"
         harness.verify(page.groups.length===1&&page.groups[0].tasks[0].id==="library","filtering by task name keeps the matching row in its category")
         filter.text=""
         harness.find(page,x=>x.objectName==="tasksEntry_66666666666666666666666666666666").clicked()
         harness.verify(fake.taskMutations.length===0,"selecting a row only opens task details")
      }else if(step===47){
        var title=harness.find(page,x=>x.objectName==="tasksSelectedName")
        harness.verify(title.textFormat===Text.PlainText&&title.text.indexOf("<b>")===0,"task names/descriptions are plain text")
        harness.verify(harness.find(page,x=>x.objectName==="tasksRun").enabled&&!harness.find(page,x=>x.objectName==="tasksCancel").enabled,"idle task exposes Run but not Cancel")
        var time=harness.find(page,x=>x.objectName==="taskTriggerTime_0")
        harness.verify(time.text==="02:00:00"&&!page.dirty,"native schedule loads server-local clock times without dirtying")
        time.text="03:04:05";time.textEdited()
        harness.verify(page.dirty&&time.text==="03:04:05","editing a trigger keeps input/focus and tracks a draft")
        page.requestBack()
        var taskDialog=page.data.find(x=>x.objectName==="tasksConfirmation")
        harness.verify(page.pendingAction==="leave"&&fake.tasksOpen,"Back protects unsaved task schedules")
        taskDialog.reject()
        app.navigateAccount("home")
        harness.verify(page.pendingAction==="leave"&&fake.tasksOpen,"Home protects unsaved task schedules")
        taskDialog.reject()
        page.requestExecution("run")
        harness.verify(fake.taskMutations.length===0&&fake.tasksError!=="","running a task cannot discard pending schedule edits")
        var type=harness.find(page,x=>x.objectName==="taskTriggerType_0")
        type.currentIndex=1;type.activated(1)
      }else if(step===48){
        var day=harness.find(page,x=>x.objectName==="taskTriggerDay_0")
        day.currentIndex=5;day.activated(5)
        page.addTrigger()
        harness.capture("scheduled-tasks")
      }else if(step===49){
        var type=harness.find(page,x=>x.objectName==="taskTriggerType_1")
        type.currentIndex=2;type.activated(2)
        var interval=harness.find(page,x=>x.objectName==="taskTriggerInterval_1")
        interval.text="59";interval.textEdited()
        harness.verify(page.collect()===null&&fake.taskMutations.length===0,"task intervals below one minute are rejected locally")
        interval.text="3600";interval.textEdited()
        var runtime=harness.find(page,x=>x.objectName==="taskTriggerRuntime_1")
        runtime.text="-1";runtime.textEdited()
        harness.verify(page.collect()===null,"negative task maximum runtime is rejected locally")
        runtime.text="1800";runtime.textEdited()
        harness.verify(harness.find(page,x=>x.objectName==="taskTriggerTime_0").text==="03:04:05","editing another trigger preserves earlier schedule edits")
        page.requestSchedule()
        var taskDialog=page.data.find(x=>x.objectName==="tasksConfirmation")
        harness.verify(page.pendingAction==="schedule.save"&&fake.taskMutations.length===0,"schedule replacement requires explicit confirmation")
        taskDialog.reject()
        harness.verify(page.dirty&&fake.taskMutations.length===0,"canceling schedule save preserves the draft without writing")
        page.requestSchedule();taskDialog.accept()
        var saved=fake.taskMutations[0]
        harness.verify(saved.action==="schedule.save"&&saved.args.triggers[0].DayOfWeek==="Friday"&&saved.args.triggers[0].TimeOfDayTicks===110450000000&&saved.args.triggers[1].IntervalTicks===36000000000&&saved.args.triggers[1].MaxRuntimeTicks===18000000000,"native weekly/interval/runtime controls submit precise tick values")
      }else if(step===50){
        harness.verify(!page.dirty,"successful schedule save refreshes the native draft")
        page.requestExecution("run")
        var taskDialog=page.data.find(x=>x.objectName==="tasksConfirmation")
        taskDialog.reject()
        harness.verify(fake.taskMutations.length===1,"canceling task run is read-only")
        page.requestExecution("run");taskDialog.accept()
        harness.verify(fake.taskMutations[1].action==="run"&&fake.taskMutations[1].args.executionRevision.length===64,"confirmed run pins the selected task execution snapshot")
      }else if(step===51){
        harness.verify(!harness.find(page,x=>x.objectName==="tasksRun").enabled&&harness.find(page,x=>x.objectName==="tasksCancel").enabled,"running task exposes Cancel but not another Run")
        harness.verify(!harness.find(page,x=>x.objectName==="tasksAddTrigger").enabled,"running task schedule is read-only")
        page.requestExecution("cancel")
        page.data.find(x=>x.objectName==="tasksConfirmation").accept()
        harness.verify(fake.taskMutations[2].action==="cancel"&&fake.tasksNotice.indexOf("not confirmed")>=0,"cancel reports request acceptance rather than completion")
      }else if(step===52){
        harness.verify(!harness.find(page,x=>x.objectName==="tasksCancel").enabled,"cancelling task cannot be canceled repeatedly")
        fake.syntheticTaskState="Idle";fake.loadTasks("66666666666666666666666666666666")
      }else if(step===53){
        page.removeTrigger(0);page.removeTrigger(0);page.requestSchedule()
        var taskDialog=page.data.find(x=>x.objectName==="tasksConfirmation")
        harness.verify(!taskDialog.standardButton(Controls.Dialog.Yes).enabled&&page.pendingArgs.clearSchedules===true,"clearing all automatic triggers requires exact-name confirmation")
        taskDialog.reject()
        harness.verify(fake.taskMutations.length===3,"canceling removal of automatic schedules is read-only")
        page.requestSchedule()
        harness.find(taskDialog.contentItem,x=>x.objectName==="tasksRemoveName").text=page.task.name
        taskDialog.accept()
        harness.verify(fake.taskMutations[3].args.triggers.length===0&&fake.taskMutations[3].args.confirmName==="<b>Synthetic task</b>","explicit all-trigger removal includes exact task name")
      }else if(step===54){
        fake.tasksNeedsRefresh=true
        harness.verify(!harness.find(page,x=>x.objectName==="tasksRun").enabled,"uncertain task requests prevent blind resubmission")
        fake.tasksNeedsRefresh=false;page.addTrigger()
        var startup=harness.find(page,x=>x.objectName==="taskTriggerType_0")
        startup.currentIndex=3;startup.activated(3)
        harness.verify(page.collect()[0].Type==="StartupTrigger"&&page.collect()[0].TimeOfDayTicks===null,"startup trigger uses native controls without irrelevant clock fields")
        app.navigateAccount("dashboard")
        var taskDialog=page.data.find(x=>x.objectName==="tasksConfirmation")
        harness.verify(page.pendingAction==="leave"&&fake.tasksOpen,"account dashboard navigation protects task drafts")
        taskDialog.reject()
        fake.tasksSaving=true;fake.tasksBusy=true
        app.navigateAccount("home");app.close()
        harness.verify(app.opened&&fake.tasksOpen,"pending task writes cannot be interrupted by Home or window close")
        fake.tasksSaving=false;fake.tasksBusy=false
        app.navigateAccount("dashboard");taskDialog.accept()
      }else if(step===55){
        harness.verify(page.objectName==="finarchyDashboard"&&!fake.tasksOpen,"confirmed navigation leaves Scheduled tasks for the dashboard")
        fake.openTasks();fake.loadTasks("66666666666666666666666666666666")
        fake.tasksData=Object.assign({},fake.tasksData,{canEditTriggers:false,scheduleReadOnlyReason:"Unknown trigger fields are read-only.",triggers:[]})
       }else if(step===56){
         harness.verify(!harness.find(page,x=>x.objectName==="tasksAddTrigger").enabled&&!harness.find(page,x=>x.objectName==="tasksSaveSchedule").enabled,"unknown trigger schedules cannot be silently overwritten")
         var back=harness.find(page,x=>x.objectName==="tasksBack")
         back.clicked()
         harness.verify(fake.tasksOpen&&!page.selectedId&&back.text.includes("Dashboard"),"task details return to the grouped list")
         back.clicked()
         harness.verify(fake.dashboardOpen&&!fake.tasksOpen,"Scheduled tasks back button returns to Dashboard")
         app.navigateAccount("home")
         harness.verify(!fake.tasksOpen&&!fake.dashboardOpen,"Home leaves administration for browsing")
        var header=app.data[0].contentItem.children[0].children[0]
        header.anchors.right=header.parent.right
        fake.refreshAccount(); fake.openProfile()
      }else if(step===57){
        var nav=harness.find(app.data[0].contentItem,x=>x.objectName==="settingsProfile_3")
        harness.verify(nav&&nav.visible&&nav.focusable,"settings workspace has keyboard-accessible persistent profile navigation")
        harness.capture("redesign-account")
      }else if(step===58){
        harness.find(app.data[0].contentItem,x=>x.objectName==="settingsProfile_3").clicked()
      }else if(step===59){
        harness.verify(page.selectedTab===3&&page.preferencesEditor!==null,"sidebar opens the real stored-preferences editor")
        harness.capture("redesign-preferences")
      }else if(step===60){
        var mode=harness.find(page,x=>x.objectName==="policyField_SubtitleMode")
        mode.currentIndex=(mode.currentIndex+1)%mode.count
        harness.verify(page.dirty&&harness.find(page,x=>x.objectName==="profileSaveBar").visible,"preference edits reveal the persistent Save/Discard card")
        harness.find(app.data[0].contentItem,x=>x.objectName==="settingsAdmin_users").clicked()
        harness.verify(page.pendingAction==="leave"&&fake.profileOpen&&!fake.usersOpen,"direct sidebar administration navigation protects profile drafts")
        dialog().reject()
        app.close()
        harness.verify(app.opened&&page.pendingAction==="leave","window close also protects stored-preference drafts")
        dialog().reject()
        fake.profileSaving=true;fake.profileBusy=true
        app.navigateAccount("users");app.close()
        harness.verify(fake.profileOpen&&app.opened,"pending profile writes block direct administration navigation and closing")
        fake.profileSaving=false;fake.profileBusy=false
        harness.find(app.data[0].contentItem,x=>x.objectName==="settingsAdmin_users").clicked();dialog().accept()
      }else if(step===61){
        harness.verify(page.objectName==="finarchyUsers"&&!fake.profileOpen,"confirmed sidebar navigation invalidates the old profile before opening Users")
        harness.capture("redesign-users")
      }else if(step===62){
        app.navigateAccount("libraries")
      }else if(step===63){
        harness.verify(page.objectName==="finarchyLibraries"&&!fake.usersOpen,"direct administration navigation closes the previous editor")
        harness.capture("redesign-libraries")
      }else if(step===64){
        app.navigateAccount("dashboard")
      }else if(step===65){
        harness.capture("redesign-dashboard")
        fake.account=Object.assign({},fake.account,{administrator:false})
      }else if(step===66){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="settingsAdmin_users")===null,"regular users have no hidden or grey administration sidebar entries")
        app.navigateAccount("users")
        harness.verify(!fake.usersOpen,"regular users cannot invoke administration routes directly")
        app.navigateAccount("profile",3)
        var header=app.data[0].contentItem.children[0].children[0]
        header.anchors.right=header.parent.right
        // Resize the content viewport: the offscreen platform may keep the
        // native window at its initial size even when requested size changes.
        var viewport=app.data[0].contentItem.children[0]
        viewport.anchors.fill=undefined;viewport.width=460;viewport.height=850
      }else if(step===67){
        harness.verify(app.compactSettings,"narrow workspace switches from sidebar to drawer (content width="+harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyBody").width+")")
        var toggle=harness.find(app.data[0].contentItem,x=>x.objectName==="settingsDrawerButton")
        harness.verify(toggle.visible,"compact settings navigation is discoverable")
        toggle.clicked()
      }else if(step===68){
        harness.verify(app.navigationDrawer.visible&&harness.find(app.navigationDrawer.contentItem,x=>x.objectName==="settingsProfile_0")!==null,"drawer exposes profile navigation without loading a second editor")
        app.navigateAccount("profile",0)
      }else if(step===69){
        harness.verify(page.selectedTab===0,"drawer routes to the real account editor")
        harness.capture("redesign-narrow")
      }else if(step===70){
        var viewport=app.data[0].contentItem.children[0]
        viewport.anchors.fill=viewport.parent
        app.navigateAccount("home")
        fake.serverBranding={name:"<b>Synthetic server</b>",logo:""}
        fake.beginItemAction(fake.continueItems[0],"images")
      }else if(step===71){
        var home=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton")
        harness.verify(home.text==="Finarchy"&&home.contentItem.textFormat===Text.PlainText,"missing server logo uses the Finarchy name even when a server name is available")
        var logo=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHeaderFallbackLogo")
        harness.verify(logo.visible&&logo.status===Image.Ready,"missing server artwork shows the supplied Finarchy logo beside the Home name")
        harness.verify(harness.find(barFixture,x=>x.objectName==="finarchyBarButton").tooltipText.indexOf("&lt;b&gt;Synthetic server&lt;/b&gt;")>=0,"Finarchy tray logo preserves the escaped server-name tooltip")
        harness.verify(!harness.find(barFixture,x=>x.objectName==="finarchyPlaybackIndicator").visible,"idle Finarchy bar icon has no playback indicator")
        var controller=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyItemActionController")
        var editor=controller.activeEditor
        harness.verify(harness.find(editor,x=>x.objectName==="imageChoose_Primary_0")!==null&&harness.find(editor,x=>x.objectName==="imageChoose_Backdrop_0")!==null,"every artwork category, including missing images, has a Choose Image button")
        harness.verify(!harness.find(editor,x=>x.objectName==="imageDelete_Backdrop_0").enabled,"missing artwork cannot be deleted")
        harness.find(editor,x=>x.objectName==="imageChoose_Backdrop_0").clicked()
      }else if(step===72){
        var controller=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyItemActionController")
        var editor=controller.activeEditor
        harness.verify(editor.chooserDialog.visible&&editor.imageType==="Backdrop"&&fake.imageSearches.slice(-1)[0].imageType==="Backdrop","category magnifying glass opens a correctly scoped read-only provider chooser")
        harness.verify(editor.results.length===1,"provider results are shown without selecting an image automatically")
        harness.captureItem(editor.chooserDialog.contentItem,"image-category-chooser")
      }else if(step===73){
        var controller=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyItemActionController")
        var editor=controller.activeEditor
        harness.find(editor.chooserDialog.contentItem,x=>x.objectName==="imageChooserUse").clicked()
        harness.verify(controller.pendingConfirmation!==null&&fake.mutations.filter(x=>x.action==="images.set").length===0,"choosing provider artwork still requires explicit mutation confirmation")
        controller.data.find(x=>x.objectName==="finarchyItemActionConfirmation").reject()
        harness.verify(fake.mutations.filter(x=>x.action==="images.set").length===0,"canceling image selection does not modify artwork")
        fake.deferImageSearch=true
        editor.choose("Primary");editor.choose("Logo")
        fake.imageSearchCallbacks[0]({images:[{Url:"old-category"}]})
        harness.verify(editor.results.length===0,"late results from a previous image category are ignored")
        fake.imageSearchCallbacks[1]({images:[{Url:"https://images.example.invalid/chosen.png"}]})
        harness.verify(editor.results.length===1&&editor.imageType==="Logo","current category accepts only its own search reply")
        editor.selectUrl("https://images.example.invalid/chosen.png")
        controller.data.find(x=>x.objectName==="finarchyItemActionConfirmation").accept()
        var write=fake.mutations.filter(x=>x.action==="images.set").slice(-1)[0]
        harness.verify(write.args.confirmed===true&&write.args.imageType==="Logo","confirmed image selection preserves category and backend confirmation gate")
        fake.closeItemAction()
        fake.serverBranding={name:"<b>Synthetic server</b>",logo:"file://"+harness.fixtureDir+"/poster.png"}
      }else if(step===74){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerLogo").visible,"server artwork still takes precedence in the Home header")
        harness.verify(!harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHeaderFallbackLogo").visible,"valid server artwork hides the Finarchy header fallback")
        var home=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton")
        harness.verify(home.text==="<b>Synthetic server</b>"&&home.contentItem.textFormat===Text.PlainText,"valid server artwork retains the plain-text server identity on the Home control")
        pointer.mouseMove(home,home.width/2,home.height/2,0,Qt.NoButton,Qt.NoModifier)
        harness.verify(home.hovered&&Qt.colorEqual(home.background.color,"transparent")&&home.background.border.width===0,"hovering server artwork paints no rectangular Home fill or border")
        home.forceActiveFocus(Qt.TabFocusReason)
        harness.verify(home.visualFocus&&home.focusable&&home.enabled&&Qt.colorEqual(home.background.color,"transparent")&&home.background.border.width===0,"server artwork Home control remains keyboard accessible without a focus rectangle")
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerLogo").opacity===0.75,"logo itself provides non-rectangular focus feedback")
        var logo=harness.find(barFixture,x=>x.objectName==="finarchyBarLogo")
        harness.verify(logo.status===Image.Ready&&String(logo.source).endsWith("/assets/finarchy-logo.png"),"server artwork never overrides the Finarchy bar/tray logo")
        fake.serverBranding={name:"Broken server",logo:"data:image/png;base64,bm90LXBuZw=="}
      }else if(step===75){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyServerLogo").status===Image.Error,"broken server artwork reaches a failed image state")
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHeaderFallbackLogo").visible,"failed server artwork restores the bundled Finarchy header logo")
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").text==="Finarchy","failed server artwork restores the Finarchy name as well as its logo")
        fake.serverBranding={}
      }else if(step===76){
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton").text==="Finarchy","missing branding retains a usable Home fallback")
        var home=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHomeButton")
        harness.verify(home.background.border.width===1&&Qt.colorEqual(home.background.border.color,Commons.Color.accent),"missing or broken logo restores the normal themed text Home focus styling")
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyHeaderFallbackLogo").visible,"no branding shows Finarchy's own name and logo")
        harness.capture("finarchy-logo-fallback")
        fake.showBarIcon=false
      }else if(step===77){
        harness.verify(!barFixture.visible&&barFixture.implicitWidth===0,"Finarchy logo respects the existing hide-bar-icon setting")
        fake.showBarIcon=true
        fake.configured=false
      }else if(step===78){
        harness.verify(barFixture.visible&&harness.find(barFixture,x=>x.objectName==="finarchyBarLogo").status===Image.Ready,"Finarchy bar logo remains available while signed out")
        harness.verify(harness.find(barFixture,x=>x.objectName==="finarchyBarButton").tooltipText==="Finarchy — sign in to your server","signed-out tray tooltip remains unchanged")
        fake.configured=true
        app.data[0].contentItem.children[0].children[0].data.find(x=>x.objectName==="finarchyAccountMenu").itemAt(3).triggered()
      }else if(step===79){
        var page=harness.currentPage()
        harness.verify(page.objectName==="finarchyProfile"&&page.selectedTab===4&&page.preferencesEditor.objectName==="finarchyNativePreferences","All settings opens native Display without a browser handoff")
        harness.verify(page.preferencesEditor.descriptors.length===2&&!page.dirty,"native Display starts clean with actual app controls")
        harness.capture("native-settings-display")
        var search=harness.find(page,x=>x.objectName==="settingsSearch"), count=fake.profileRequests.length
        search.text="cache"
        var oldUser=fake.userId
        fake.userId="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
        harness.verify(search.text==="" && !search.matches.length,"switching accounts clears search results")
        fake.userId=oldUser
        pointer.keyClick(Qt.Key_F,Qt.ControlModifier,0)
        harness.verify(search.activeFocus,"Ctrl+F focuses Settings search")
        search.text="show subtitles"
        harness.verify(search.matches.some(r=>r.key==="SubtitleMode" && r.tab===3),"shared control matches its displayed label")
        pointer.keyClick(Qt.Key_Escape,Qt.NoModifier,0)
        harness.verify(!search.text && fake.profileOpen,"Escape dismisses results without leaving Settings")
        search.text="dashboard"
        harness.verify(!search.matches.length,"settings search excludes administrative routes")
        search.text="second captions"
        harness.verify(search.matches[0].key==="subtitleTiming","caption alias finds session controls")
        search.text="Greek priority"
        harness.verify(search.matches[0].key==="subtitleLanguages" && fake.profileRequests.length===count,"search finds device language order without writes")
        harness.find(page,x=>x.objectName==="policyField_showYears").checked=false
        search.choose(0)
        harness.verify(page.pendingAction==="tab"&&page.selectedTab===4,"native settings protect drafts when switching sections")
        page.data.find(x=>x.objectName==="profileConfirmation").reject()
        harness.verify(page.dirty && page.selectedTab===4,"cancelled search navigation preserves draft")
        page.preferencesEditor.requestSave()
        harness.verify(page.pendingAction==="preferences" && page.confirmationText.includes("On → Off"),"native confirmation reviews changed values")
        page.data.find(x=>x.objectName==="profileConfirmation").accept()
      }else if(step===80){
        var page=harness.currentPage(),saved=fake.profileRequests.slice(-1)[0]
        harness.verify(saved.action==="client.save"&&saved.args.changes.showYears===false&&saved.args.expected.showYears===true,"native saves use local typed patches and expected values, not server configuration")
        harness.verify(!page.dirty&&fake.clientSettings.showYears===false,"native save refreshes the baseline and applies device settings")
        page.requestTab(5)
      }else if(step===81){
        var page=harness.currentPage()
        harness.verify(page.preferencesEditor.descriptors.length===4,"native Home exposes only supported section controls")
        var order=harness.find(page,x=>x.objectName==="finarchyHomeOrder")
        order.move(0,1)
        var draft=order.rows.slice()
        page.requestTab(7)
        page.data.find(x=>x.objectName==="profileConfirmation").reject()
        harness.verify(page.dirty && JSON.stringify(order.rows)===JSON.stringify(draft),"cancel preserves Home order")
        order.reset()
        harness.find(page,x=>x.objectName==="policyField_continueFirst").checked=true
        page.preferencesEditor.requestSave();page.data.find(x=>x.objectName==="profileConfirmation").accept()
      }else if(step===82){
        var page=harness.currentPage()
        page.requestTab(6)
      }else if(step===83){
        var page=harness.currentPage(),volume=harness.find(page,x=>x.objectName==="policyField_defaultVolume")
        var help=harness.find(page,x=>x.visible&&typeof x.text==="string"&&x.text.startsWith("Starting volume and framing"))
        harness.verify(help!==null&&help.text.includes("Direct play is the default; select an HLS quality preset explicitly to transcode."),"Playback help describes direct-play default and explicitly selected HLS transcoding")
        harness.verify(help!==null&&help.text.includes("Choose audio tracks in the player."),"Playback help describes implemented audio-track selection")
        harness.verify(help!==null&&help.text.includes("Cast is not supported."),"Playback help does not claim Cast support")
        volume.text="101"
        harness.verify(page.preferencesEditor.changes()===null,"native volume rejects out-of-range values before submission")
        volume.text="45"
        page.preferencesEditor.requestSave();page.data.find(x=>x.objectName==="profileConfirmation").accept()
      }else if(step===84){
        var search=harness.find(harness.currentPage(),x=>x.objectName==="settingsSearch")
        search.forceActiveFocus()
        search.text="Greek priority"
        pointer.keyClick(Qt.Key_Return,Qt.NoModifier,0)
      }else if(step===85){
        var page=harness.currentPage()
        harness.verify(page.preferencesEditor.descriptors.length===8,"native Subtitles exposes selection and appearance controls")
        var languages=harness.find(page,x=>x.objectName==="policyField_subtitleLanguages")
        harness.verify(languages.focus,"search focuses the requested language control")
        languages.text="eng,,ell"
        harness.verify(page.preferencesEditor.changes()===null && !!fake.profileError,"malformed subtitle language order blocks saving")
        languages.text=" ENG,Ell "
        harness.find(page,x=>x.objectName==="policyField_autoSubtitles").checked=true
        harness.find(page,x=>x.objectName==="policyField_externalFirst").checked=false
        var selection=page.preferencesEditor.changes()
        harness.verify(selection.autoSubtitles && selection.externalFirst===false && selection.subtitleLanguages==="eng, ell","subtitle draft keeps language order and source preference")
        harness.verify(harness.find(page,x=>x.visible&&typeof x.text==="string"&&x.text==="Appearance applies to Finarchy's plain-text subtitles. Image subtitles, full ASS styling and burn-in are not implemented.")!==null,"Subtitles help retains the existing plain-text renderer limits")
        harness.find(page,x=>x.objectName==="policyField_subtitleSize").text="32"
        harness.capture("native-settings-subtitles")
      }else if(step===86){
        var page=harness.currentPage(),preview=harness.find(page,x=>x.objectName==="finarchySubtitlePreviewText")
        harness.verify(preview.font.pixelSize===32&&preview.textFormat===Text.PlainText,"subtitle preview follows drafts without rich text or server writes")
        page.preferencesEditor.discard()
        harness.verify(!page.dirty,"native subtitle discard restores the saved draft baseline")
        page.requestTab(8)
      }else if(step===87){
        var page=harness.currentPage()
        harness.verify(page.preferencesEditor.descriptors.length===4,"native Controls exposes only implemented local controls")
        harness.find(page,x=>x.objectName==="policyField_seekBack").text="25"
        page.preferencesEditor.requestSave();page.data.find(x=>x.objectName==="profileConfirmation").accept()
      }else if(step===88){
        fake.clientSettings=Object.assign({},fake.clientSettings,{posterSize:"Large",showLibraries:false})
        app.navigateAccount("home")
      }else if(step===89){
        harness.verify(harness.find(harness.currentPage(),x=>x.objectName==="finarchyContinueFirst").visible,"saved Home order is reflected in the native browser")
        harness.verify(!harness.find(harness.currentPage(),x=>x.objectName==="finarchyLibrariesRow").visible,"native Home visibility settings hide the requested section")
        var poster=harness.find(harness.currentPage(),x=>x.objectName==="finarchyMediaCard"&&!x.landscape&&!x.library)
        harness.verify(poster!==null&&Math.abs(poster.width-154*1.2)<1,"native poster size changes rendered card geometry")
        harness.verify(!harness.find(poster,x=>x.objectName==="finarchyCardSecondaryLabel").visible,"native Display setting hides years and episode labels")
        fake.play(null)
      }else if(step===90){
        var player=harness.currentPage()
        harness.verify(!app.data[0].fullscreen && !player.fullscreen, "later playback sessions do not inherit fullscreen")
        harness.verify(player.sample().volume===45&&player.seekBackMs===25000,"native playback uses saved starting volume and seek distance")
        fake.clientSettings=Object.assign({},fake.clientSettings,{wheelVolume:false,clickPause:false,subtitleSize:32,subtitlePosition:"Top",subtitleColor:"Yellow",videoFit:"Fill"})
      }else if(step===91){
        var player=harness.currentPage(),volume=player.sample().volume,event={pixelDelta:{x:0,y:25},angleDelta:{x:0,y:120},inverted:false,accepted:true}
        player.handleVolumeWheel(event)
        harness.verify(!event.accepted&&player.sample().volume===volume,"disabled video volume scrolling leaves volume unchanged")
        var caption=harness.find(player,x=>x.objectName==="finarchySubtitleText"),background=harness.find(player,x=>x.objectName==="finarchySubtitleBackground")
        harness.verify(caption.font.pixelSize===32&&String(caption.color)==="#ffff00"&&background.y===24,"native subtitle renderer applies saved size, color and top position")
        harness.verify(harness.find(player,x=>x.objectName==="finarchyVideoOutput").fillMode===VideoOutput.PreserveAspectCrop,"native video framing uses the saved Fill mode")
        harness.find(player,x=>x.objectName==="finarchyFullscreenButton").clicked()
        harness.find(player,x=>x.objectName==="finarchyPlayerBackButton").clicked()
        harness.verify(fake.playing===null,"player arrow returns to browsing through the normal stop path")
        harness.verify(!app.data[0].fullscreen, "stopping playback restores the native window even without closing it")
        app.togglePlaybackFullscreen()
        harness.verify(!app.data[0].fullscreen, "fullscreen action cannot activate outside playback")
        fake.account={administrator:true}
        app.navigateAccount("users")
      }else if(step===92){
        var page=harness.currentPage()
        fake.usersList=[
          {id:"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",name:"<b>Synthetic viewer</b>",imageTag:"synthetic-avatar",administrator:false,disabled:false,lastActivity:"2026-11-06T15:23:00Z"},
          {id:"11111111111111111111111111111111",name:"Amelia Rivers",imageTag:"synthetic-avatar",administrator:true,disabled:false,lastLogin:"2026-11-06T10:04:00Z"},
          {id:"22222222222222222222222222222222",name:"Theo Morgan",administrator:false,disabled:true},
          {id:"33333333333333333333333333333333",name:"Morgan Stone",imageTag:"synthetic-avatar",administrator:false,disabled:false},
          {id:"44444444444444444444444444444444",name:"Jordan Lee",administrator:true,disabled:false},
          {id:"55555555555555555555555555555555",name:"A very long synthetic account name that must fit within its card",administrator:false,disabled:false}]
        harness.verify(page.listMode&&page.filteredUsers.length===6,"Users shows a responsive account grid rather than a flat action list")
      }else if(step===93){
        var page=harness.currentPage(),avatar=harness.find(page,x=>x.objectName==="usersAvatar_11111111111111111111111111111111"),name=harness.find(page,x=>x.objectName==="usersCardName_bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
        harness.verify(avatar&&avatar.imageReady,"account cards display loaded profile avatars")
        harness.verify(name&&name.textFormat===Text.PlainText&&name.text.startsWith("<b>"),"account-card names never render server markup")
        harness.capture("users-grid")
      }else if(step===94){
        var page=harness.currentPage()
        harness.find(page,x=>x.objectName==="usersSearch").text="mOrGaN"
        harness.verify(page.filteredUsers.length===2,"account search is case-insensitive and preserves the full user list")
        harness.find(page,x=>x.objectName==="usersFilter").currentIndex=3
        harness.verify(page.filteredUsers.length===1&&page.filteredUsers[0].disabled,"account status filters combine with search without writes")
        harness.find(page,x=>x.objectName==="usersSearch").text="no match"
        harness.verify(page.filteredUsers.length===0,"empty account search has a dedicated empty state")
        harness.find(page,x=>x.objectName==="usersSearch").text=""
        harness.find(page,x=>x.objectName==="usersFilter").currentIndex=1
        harness.verify(page.filteredUsers.length===2&&page.filteredUsers[0].name==="Amelia Rivers","administrator filtering uses stable name ordering")
        harness.find(page,x=>x.objectName==="usersFilter").currentIndex=0
        var viewport=app.data[0].contentItem.children[0]
        viewport.anchors.fill=undefined;viewport.width=460;viewport.height=850
      }else if(step===95){
        var page=harness.currentPage(),grid=harness.find(page,x=>x.objectName==="usersGrid")
        harness.verify(grid.columns===1&&grid.cellWidth<=page.width,"narrow Users layout switches to one avatar card per row")
        harness.capture("users-grid-narrow")
      }else if(step===96){
        var page=harness.currentPage()
        page.select("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb")
        fake.usersData=Object.assign({},fake.usersData,{user:Object.assign({},fake.usersData.user,{imageTag:"synthetic-avatar",lastLogin:"2026-11-06T15:23:00Z",lastActivity:"2026-11-06T17:12:00Z"})})
        var viewport=app.data[0].contentItem.children[0]
        viewport.anchors.fill=viewport.parent
      }else if(step===97){
        var page=harness.currentPage(),avatar=harness.find(page,x=>x.objectName==="usersSelectedAvatar")
        harness.verify(avatar.imageReady&&!page.dirty,"selected account shows its avatar and opens without spurious edits")
        harness.capture("users-details")
      }else if(step===98){
        var page=harness.currentPage()
        harness.find(page,x=>x.objectName==="usersName").text="Synthetic renamed viewer"
        harness.verify(page.dirty&&harness.find(page,x=>x.objectName==="usersDiscard").visible,"account edits reveal the persistent discard footer")
        harness.find(page,x=>x.objectName==="usersDiscard").clicked()
        harness.verify(page.pendingAction==="leave","persistent discard still requires unsaved-change confirmation")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        app.close()
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        app.startSearch("Synthetic")
        harness.verify(page.pendingAction==="leave"&&!fake.searchOpen,"header search protects unsaved administrator drafts")
        page.data.find(x=>x.objectName==="usersConfirmation").reject()
        harness.verify(page.dirty&&!fake.searchOpen,"cancelled search preserves the editor and draft")
        var search=harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyMediaSearch")
        search.text="Synthetic";search.accepted()
        harness.verify(search.text==="Synthetic","canceled or unconfirmed navigation does not erase typed search words")
        page.data.find(x=>x.objectName==="usersConfirmation").accept()
      }else if(step===99){
        harness.verify(harness.currentPage().objectName==="finarchySearchResults"&&fake.searchQuery==="Synthetic","confirmed header search opens the native results page")
        harness.verify(harness.find(app.data[0].contentItem,x=>x.objectName==="finarchyMediaSearch").text==="","submitting with Enter clears the search bar while preserving the query and results")
        harness.verify(harness.find(harness.currentPage(),x=>x.objectName==="finarchySearchGrid")!==null,"search results use the native poster grid")
        harness.verify(harness.currentPage().filtersOpen&&!harness.find(harness.currentPage(),x=>x.objectName==="finarchyFilterToggle").visible,"wide search keeps sorting visible without a redundant toggle")
        var searchTypes=harness.find(harness.currentPage(),x=>x.objectName==="finarchyBrowseType").options
        harness.verify(searchTypes.length===3&&!searchTypes.some(x=>x.value==="episodes"),"search offers only movie and TV-show title types, never episode names")
        fake.lastError="<b>Synthetic playback failure</b>"
        var errorText=harness.find(harness.currentPage(),x=>x.objectName==="finarchySearchPlaybackError")
        harness.verify(errorText.visible&&errorText.text===fake.lastError&&errorText.textFormat===Text.PlainText,"search visibly reports playback failures as plain text rather than silently doing nothing")
        fake.lastError=""
        harness.capture("search-results")
         fake.inboxItems=[{id:"abc",title:"<img src='https://invalid/tracker'>",type:"Episode",series:"Synthetic series",season:1,episode:2,added:"2026-11-07",read:false,images:["file:///missing-inbox-poster.png","file://"+harness.fixtureDir+"/poster.png"]},{id:"def",title:"Episode without artwork",type:"Episode",series:"Synthetic series",season:1,episode:3,added:"2026-11-07",read:false,images:[]},{id:"fed",title:"Already read",type:"Movie",read:true,images:[]}]
         fake.inboxUnread=2
        var header=app.data[0].contentItem.children[0].children[0]
        harness.find(header,x=>x.objectName==="finarchyNotificationsButton").clicked()
      }else if(step===100){
         harness.verify(app.notificationPopup.visible&&fake.inboxRequests.some(x=>x.action==="refresh"),"opening the bell explicitly refreshes the in-app inbox")
         harness.verify(app.notificationPopup.unreadItems.length===2&&!harness.find(app.notificationPopup.contentItem,x=>x.text==="Already read"||x.text==="● Already read"),"already-read notifications are not shown")
        harness.verify(harness.find(app.notificationPopup.contentItem,x=>x.text===fake.inboxItems[0].title||x.text==="● "+fake.inboxItems[0].title).textFormat===Text.PlainText,"notification titles never interpret remote markup")
        var poster=harness.find(app.notificationPopup.contentItem,x=>x.objectName==="finarchyNotificationPoster"&&x.candidates.length===2)
        harness.verify(poster!==null&&poster.height>poster.width&&poster.candidateIndex===1&&poster.children[0].status===Image.Ready,"new-episode notifications show portrait previews with broken-image fallback")
        var missing=harness.find(app.notificationPopup.contentItem,x=>x.objectName==="finarchyNotificationPoster"&&x.candidates.length===0)
        harness.verify(missing!==null&&missing.children[1].visible,"notifications without artwork retain a stable placeholder and readable episode text")
        harness.captureItem(app.notificationPopup.contentItem.parent,"notifications")
      }else if(step===101){
        var poster=harness.find(app.notificationPopup.contentItem,x=>x.objectName==="finarchyNotificationPoster"&&x.candidates.length===2)
        var count=fake.playRequests.length
        pointer.mouseClick(poster,poster.width/2,poster.height/2,Qt.LeftButton,Qt.NoModifier,0)
        harness.verify(fake.playRequests.length===count&&fake.inboxRequests.some(x=>x.action==="read"&&x.id==="abc"),"selecting a notification marks it read and opens details without playback")
        app.notificationPopup.close()
        app.navigateAccount("home")
        var header=app.data[0].contentItem.children[0].children[0]
        var account=header.data.find(x=>x.objectName==="finarchyAccountMenu")
        harness.verify(account.itemAt(account.count-1).objectName==="finarchyMenuSignOut","sign out remains the last Profile menu action")
        fake.searchOpen=false;fake.detail=null;fake.libraryPath=[{id:"aaaaaa",name:"<b>Large library</b>"}];fake.libraryItems=fake.continueItems;fake.libraryStart=180;fake.libraryTotal=261
      }else if(step===102){
        var page=harness.currentPage()
        harness.verify(page.objectName==="finarchyLibrary"&&harness.find(page,x=>x.objectName==="finarchyLibraryGrid")!==null,"folder browsing uses a virtualized native grid instead of the old 200-item Flow")
        fake.lastError="Synthetic poster playback failure"
        harness.verify(harness.find(page,x=>x.objectName==="finarchyLibraryPlaybackError").visible,"library poster playback errors are visible too")
        fake.lastError=""
        var next=harness.find(page,x=>x.objectName==="finarchyLibraryNext")
        harness.verify(next.enabled,"large libraries expose pages past the previous 200-item boundary")
        harness.verify(harness.find(page,x=>x.objectName==="finarchyBrowseType").options.some(x=>x.value==="episodes"),"library browsing retains episode filtering despite title-only global search")
        harness.verify(page.filtersOpen&&!harness.find(page,x=>x.objectName==="finarchyFilterToggle").visible,"wide library sorting stays visible without a Sort/filter button")
        next.clicked()
        harness.verify(fake.libraryRequests.slice(-1)[0].start===240,"Next page requests the next 60-item window")
        harness.find(page,x=>x.objectName==="finarchyBrowseFilter").changed("unwatched")
        harness.verify(fake.libraryOptions.filter==="unwatched"&&fake.libraryRequests.slice(-1)[0].start===0,"changing a library filter resets pagination")
        harness.capture("library-paged")
      }else if(step===103){
        var viewport=app.data[0].contentItem.children[0]
        viewport.anchors.fill=undefined;viewport.width=460;viewport.height=850
      }else if(step===104){
        var page=harness.currentPage()
        harness.verify(!page.filtersOpen&&harness.find(page,x=>x.objectName==="finarchyLibraryGrid").height>100,"narrow libraries collapse filter controls to leave space for posters")
        var toggle=harness.find(page,x=>x.objectName==="finarchyFilterToggle")
        harness.verify(toggle.visible,"narrow libraries retain an explicit filter disclosure")
        toggle.clicked();harness.verify(page.filtersOpen,"narrow filter disclosure can open the sorting menus")
        toggle.clicked()
        harness.capture("library-narrow")
        step=1049
      }else if(step===1050){
        fake.homeView();fake.inspect(null)
        fake.detail=Object.assign({},fake.detail,{id:"ccc",type:"Season",isFolder:true,title:"Synthetic show · Season 3",name:"Season 3",overview:"",people:[],children:[{id:"aab",type:"Episode",name:"First episode",title:"Synthetic show · S03E01",seriesName:"Synthetic show",subtitle:"First episode",episodeCode:"S03E01",images:fake.continueItems[0].images},{id:"aac",type:"Episode",name:"Second episode",title:"Synthetic show · S03E02",seriesName:"Synthetic show",subtitle:"Second episode",episodeCode:"S03E02",images:fake.continueItems[0].images}]})
      }else if(step===1051){
        var page=harness.currentPage()
        var first=harness.find(page,x=>x.objectName==="finarchyCardTitle"&&x.text==="S03E01 · First episode")
        var second=harness.find(page,x=>x.objectName==="finarchyCardTitle"&&x.text==="S03E02 · Second episode")
        harness.verify(first!==null&&second!==null&&first.visible&&second.visible,"opening a season shows S03E01 and S03E02 directly before episode names, not on artwork")
        page.children[0].contentY=Math.max(0,Math.min(page.children[0].contentHeight-page.children[0].height,first.parent.mapToItem(page.children[0].contentItem,0,0).y-40))
        harness.capture("season-episodes")
      }else if(step===1052){
        fake.homeView();step=104
      }else if(step===105){
        var viewport=app.data[0].contentItem.children[0];viewport.anchors.fill=viewport.parent
        fake.homeView();fake.configured=false;fake.server="https://selected-one.example.invalid";fake.userName="Viewer one"
      }else if(step===106){
        var viewport=app.data[0].contentItem.children[0]
        harness.verify(harness.find(viewport,x=>x.objectName==="finarchyLoginServer").text===fake.server,"signed-out saved-server selection prefills its address")
        var loginPassword=harness.find(viewport,x=>x.objectName==="finarchyLoginPassword")
        harness.verify(loginPassword.font.letterSpacing===0,"empty password field keeps normal placeholder spacing")
        loginPassword.text="synthetic typed password"
        harness.verify(loginPassword.echoMode===TextInput.Password && loginPassword.font.letterSpacing>0,
          "login password stays masked with separated dots while typing")
        var server=harness.find(viewport,x=>x.objectName==="finarchyLoginServer")
        var signIn=harness.find(viewport,x=>x.objectName==="finarchyLoginSignIn")
        server.text="http://192.168.99.42:8096"
        harness.verify(signIn.enabled,"sign-in stays available for a typed private HTTP address")
        signIn.clicked()
        var prompt=harness.findObject(app.data[0].contentItem,x=>x.objectName==="finarchyLoginHttpPrompt")
        harness.verify(prompt!==null&&prompt.visible,"signing in to an unapproved HTTP address opens a warning")
        harness.verify(harness.find(prompt.footer,x=>x.objectName==="finarchyHttpAccept").text==="Yes"&&harness.find(prompt.footer,x=>x.objectName==="finarchyHttpDecline").text==="No","the HTTP warning asks Yes or No")
        harness.captureItem(viewport,"login-http-prompt")
      }else if(step===107){
        var viewport=app.data[0].contentItem.children[0]
        var prompt=harness.findObject(app.data[0].contentItem,x=>x.objectName==="finarchyLoginHttpPrompt")
        var signIn=harness.find(viewport,x=>x.objectName==="finarchyLoginSignIn")
        var requestsBefore=fake.connectionRequests.length,loginsBefore=fake.loginRequests.length
        harness.find(prompt.footer,x=>x.objectName==="finarchyHttpDecline").clicked()
        harness.verify(!prompt.visible&&fake.connectionRequests.length===requestsBefore&&fake.loginRequests.length===loginsBefore,"declining the HTTP warning sends nothing")
        signIn.clicked()
        harness.verify(prompt.visible,"signing in again reopens the HTTP warning")
        harness.find(prompt.footer,x=>x.objectName==="finarchyHttpAccept").clicked()
        var add=fake.connectionRequests.slice(-1)[0]
        harness.verify(add.action==="add"&&add.params.url==="http://192.168.99.42:8096"&&add.params.allowHttp===true,"accepting saves the private address with explicit HTTP permission")
        harness.verify(fake.loginRequests.length===loginsBefore+1&&fake.loginRequests.slice(-1)[0].server==="http://192.168.99.42:8096","accepting continues to sign-in in one step")
        var original=fake.connectionEntries
        fake.connectionEntries=[{id:"lan",name:"LAN",url:"http://192.168.99.42:8096",allowHttp:true,active:false}]
        signIn.clicked()
        harness.verify(!prompt.visible&&fake.loginRequests.length===loginsBefore+2,"a saved permitted address signs in without the warning")
        fake.connectionEntries=original
        fake.server="https://selected-two.example.invalid";fake.userName="Viewer two"
        harness.verify(harness.find(viewport,x=>x.objectName==="finarchyLoginServer").text===fake.server&&harness.find(viewport,x=>x.objectName==="finarchyLoginUser").text==="Viewer two","changing an unsigned server updates both sign-in defaults")
        harness.verify(harness.find(viewport,x=>x.objectName==="finarchyLoginPassword").text==="","switching unsigned servers never carries a typed password across")
        app.close()
        fake.configured=true;app.open("{}")
        barFixture.parent=app.data[0].contentItem;barFixture.x=300;barFixture.y=40
      }else if(step===108){
        var button=harness.find(barFixture,x=>x.objectName==="finarchyBarButton")
        pointer.mouseClick(button,button.width/2,button.height/2,Qt.RightButton,Qt.NoModifier,0)
        harness.verify(barFixture.trayMenu.open&&fakeBar.shell.toggles===1,"right-click opens the tray menu without toggling the app window")
      }else if(step===109){
        var menu=barFixture.trayMenu,items=barFixture.trayMenuItems
        harness.verify(Array.from(items.children).filter(x=>x.visible).length===3&&items.children[0].text==="Reload"&&items.children[1].text==="Restart Finarchy"&&items.children[2].text==="Quit Finarchy","idle tray lists Reload, Restart and Quit without playback actions")
        if(harness.diagnosticEventDelay>0){
          var before=harness.suppressedReentries
          profileChecks.triggered()
          harness.verify(harness.suppressedReentries===before+1,"nested test-phase delivery cannot repeat tray actions")
        }
        harness.verify(pointer.keyClick(Qt.Key_Down,Qt.NoModifier,harness.diagnosticEventDelay),"Down delivered after actual tray surface activation")
        step=1090
      }else if(step===1091){
        var items=barFixture.trayMenuItems
        harness.verify(items.children[1].activeFocus,"tray menu supports keyboard navigation")
        harness.captureItem(items.parent.parent,"tray-menu")
        step=109
      }else if(step===110){
        harness.verify(pointer.keyClick(Qt.Key_Escape,Qt.NoModifier,0),"Escape delivered to the active tray surface")
        harness.verify(!barFixture.trayMenu.open,"Escape dismisses the tray dropdown")
        var count=fake.brandingRefreshes
        barFixture.trayMenuItems.children[0].clicked()
        harness.verify(app.opened&&fake.brandingRefreshes===count+1&&JSON.parse(fakeBar.shell.summons.slice(-1)[0].args).trayAction==="reload","tray Reload refreshes branding in the existing app without restarting the shared shell")
        fake.profileSaving=true
        app.open('{"trayAction":"reload"}');app.open('{"trayAction":"restart"}');app.open('{"trayAction":"exit"}')
        harness.verify(app.opened&&fake.brandingRefreshes===count+1&&fake.backendActions.length===0,"tray actions cannot interrupt a pending profile save")
        fake.profileSaving=false;app.navigateAccount("profile",1)
      }else if(step===111){
        var page=harness.currentPage()
        harness.find(page,x=>x.objectName==="profileNewPassword").text="unsaved-tray-password"
        var count=fake.brandingRefreshes
        app.open('{"trayAction":"reload"}')
        var confirm=page.data.find(x=>x.objectName==="profileConfirmation")
        harness.verify(page.dirty&&confirm.visible&&fake.brandingRefreshes===count,"tray Reload asks before discarding a profile draft")
        confirm.reject()
        app.open('{"trayAction":"exit"}');confirm.reject()
        harness.verify(app.opened&&page.dirty&&fake.backendActions.length===0,"canceling Quit preserves the window and unsaved draft")
        page.passwordEditor.clear()
        barFixture.trayMenuItems.children[1].clicked()
        harness.verify(app.opened&&fake.windowOpen&&fake.backendActions.join(",")==="restart","Restart requests a fresh Finarchy helper and keeps the window open")
        barFixture.trayMenuItems.children[2].clicked()
        harness.verify(!app.opened&&!fake.windowOpen&&fake.backendStopped&&fake.backendActions.join(",")==="restart,exit","Quit stops the helper and closes the window")
        var count=fakeBar.shell.summons.length
        barFixture.trayAction("exit")
        harness.verify(fakeBar.shell.summons.length===count&&!app.opened,"Exit on an already closed app never reopens it")
        console.log("FINARCHY_UI_CHECK_DONE failures="+harness.failures)
        Qt.exit(harness.failures?1:0)
      }
      step++
      }catch(error){harness.verify(false,"profile phase "+step+": "+String(error));Qt.exit(1)}finally{harness.profileBusy=false}
    }
  }
}
