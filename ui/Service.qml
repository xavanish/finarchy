import QtQuick
import Quickshell
import Quickshell.Io
import "lib/Wire.js" as Wire

// Owns the backend and cached home data. Playback is rendered by App.qml.
Item {
  id: root

  visible: false
  width: 0
  height: 0

  property var shell: null
  property var manifest: null

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".."))
    .replace(/^file:\/\//, "")).replace(/\/$/, "")
  readonly property string executable: Quickshell.env("FINARCHY_BIN") || (pluginDir + "/scripts/finarchy-backend")
  // Allows isolated state-machine tests without launching a real saved session.
  property bool backendEnabled: true
  property bool backendStopped: false
  readonly property bool backendActionPending: _backendAction !== ""
  property bool _backendWanted: true
  property string _backendAction: ""
  property var _backendActionCallback: null
  property bool _shutdownSent: false

  property bool ready: false
  property bool configured: false
  property string server: ""
  property var serverSettings: ({}) // Legacy route RPC compatibility only; not exposed in the menu.
  property var connectionEntries: []
  property string temporaryConnectionId: ""
  property string connectionError: ""
  property bool searchOpen: false
  property string searchQuery: ""
  property var searchItems: []
  property int searchTotal: 0
  property int searchNextStart: 0
  property var searchOptions: ({sort:"name",descending:false,filter:"all",type:"all"})
  property bool searchBusy: false
  property string searchError: ""
  property int _searchGeneration: 0
  property var inboxItems: []
  property int inboxUnread: 0
  property bool inboxBusy: false
  property bool inboxTruncated: false
  property string inboxError: ""
  property int _inboxGeneration: 0
  property bool _inboxWrite: false
  property var _pendingInboxAction: null
  property var serverBranding: ({})
  property var clientSettings: ({})
  property string clientSettingsError: ""
  property bool brandingBusy: false
  property int _brandingGeneration: 0
  property int _brandingRetries: 0
  property bool _brandingRetryPending: false
  onWindowOpenChanged: {
    if (!windowOpen) closePreview()
    if(windowOpen && configured && !serverBranding.logo)refreshBranding()
    if(!windowOpen)invalidateDashboardScanStatus(false)
    else if(dashboardOpen && configured && account.administrator===true)refreshDashboardScanStatus()
  }
  property bool serverBusy: false
  property bool serverSwitching: false
  property int _serverGeneration: 0
  property string _serverOperation: ""
  property string serverError: ""
  property string userName: ""
  property string userId: ""
  property string seerrScope: ""
  property string playbackSyncError: ""
  property bool playbackSyncPending: false
  property int playbackRecoveryCount: 0
  property double _syncVersion: -1
  property string _syncServer: ""
  property string _syncScope: ""
  property var _playbackSample: null
  property var _playAfterSync: null
  property string _awaitingStopId: ""
  signal playbackStopping()
  property var account: ({})
  property bool accountLoading: false
  property string accountError: ""
  property int _accountGeneration: 0
  property bool tasksOpen: false
  property var tasksList: []
  property var tasksData: null
  property bool tasksBusy: false
  property bool tasksSaving: false
  property bool tasksNeedsRefresh: false
  property string tasksError: ""
  property string tasksNotice: ""
  property int _tasksGeneration: 0
  property bool pluginsOpen: false
  property string pluginsTab: "list"
  property var pluginsData: null
  property bool pluginsBusy: false
  property bool pluginsSaving: false
  property bool pluginsNeedsRefresh: false
  property string pluginsError: ""
  property string pluginsNotice: ""
  property int _pluginsGeneration: 0
  property bool librariesOpen: false
  property var librariesList: []
  property var libraryAdminData: null
  property bool librariesBusy: false
  property bool librariesSaving: false
  property bool librariesNeedsRefresh: false
  property string librariesError: ""
  property string librariesNotice: ""
  property int _librariesGeneration: 0
  property bool usersOpen: false
  property var usersList: []
  property var usersData: null
  property bool usersBusy: false
  property bool usersSaving: false
  property bool usersNeedsRefresh: false
  property string usersError: ""
  property string usersNotice: ""
  property int _usersGeneration: 0
  property var userAvatarCache: ({})
  property var _userAvatarPending: ({})
  property var _userAvatarQueue: []
  property int _userAvatarActive: 0
  property int _userAvatarGeneration: 0
  onServerChanged: { resetUserAvatars(); _dashboardRouteGeneration++; _dashboardScanGeneration++; dashboardScanBusy=false; invalidateDashboardScanStatus(); if(dashboardOpen)closeDashboard(); _homeGeneration++; nextUpHomeItems=[]; nextUpHomeError="" }
  onUserIdChanged: { resetUserAvatars(); _dashboardRouteGeneration++; _dashboardScanGeneration++; dashboardScanBusy=false; invalidateDashboardScanStatus(); if(dashboardOpen)closeDashboard(); _homeGeneration++; nextUpHomeItems=[]; nextUpHomeError="" }
  onConfiguredChanged: if (!configured) { resetUserAvatars(); invalidateDashboardScanStatus(); closeDashboard(); _homeGeneration++; nextUpHomeItems=[]; nextUpHomeError="" }
  onAccountChanged: if(account.administrator!==true && dashboardOpen)closeDashboard()
  property bool dashboardOpen: false
  property var dashboardData: null
  property bool dashboardBusy: false
  property string dashboardError: ""
  property int _dashboardGeneration: 0
  property int _dashboardRouteGeneration: 0
  property bool dashboardScanBusy: false
  property string dashboardScanError: ""
  property string dashboardScanNotice: ""
  property int _dashboardScanGeneration: 0
  property var dashboardScanStatus: null
  property bool dashboardScanStatusBusy: false
  property string dashboardScanStatusError: ""
  property bool dashboardScanRequestPending: false
  property bool dashboardScanObservedRunning: false
  property string dashboardScanObservedRunningSignature: ""
  property string dashboardScanBaseline: ""
  property bool dashboardScanBaselineKnown: false
  property int _dashboardScanStatusGeneration: 0
  onDashboardOpenChanged: {
    if(dashboardOpen && windowOpen)refreshDashboardScanStatus()
    else invalidateDashboardScanStatus()
  }
  Timer {
    interval: 2000
    repeat: true
    running: root.windowOpen && root.dashboardOpen && root.configured && root.account.administrator===true
      && !root.dashboardScanBusy && !root.dashboardScanStatusBusy
    onTriggered: root.refreshDashboardScanStatus()
  }
  property bool profileOpen: false
  property var profileData: null
  property bool profileBusy: false
  property bool profileSaving: false
  property bool profilePreferencesNeedsRefresh: false
  property string profileError: ""
  property string profileNotice: ""
  property int _profileGeneration: 0
  property bool mpv: false
  property var playing: null
  property var desktopStatus:null
  signal desktopControl(string action)
  property bool advancedOpening: false
  readonly property alias together: watchGroup
  SyncPlay { id: watchGroup; service: root }
  readonly property alias downloads: offlineStore
  OfflineStore { id: offlineStore; service: root }
  property bool nextUpOpen:false
  property bool nextUpBusy:false
  property var nextUpItem:null
  property string nextUpError:""
  property int nextUpCountdown:-1
  property double _nextUpDeadline:0
  property string _nextUpDismissedSession:""
  property bool transitioningNext:false
  property string transitionMessage:qsTr("Preparing playback…")
  property string playbackQuality:"direct"
  property int _nextUpGeneration:0
  property var _nextUpContext:null
  property var continueItems: []
  property var nextUpHomeItems: []
  property int nextUpHomeCount: 0
  property string nextUpHomeError: ""
  property var sections: []
  property int _homeGeneration: 0
  property int _inFlightHome: -1
  property int _priorityGeneration: 0
  property int _earlyHome: -1
  property int homeMs: 0
  property real homeScrollY: 0
  property var _recentPages: []
  property var detailPositions: ({})
  readonly property string browsingScope: JSON.stringify([configured,server,userId,temporaryConnectionId])
  onBrowsingScopeChanged: {
    _recentPages=[]
    detailPositions=({})
    homeMs=0
    homeScrollY=0
    ++_priorityGeneration
  }
  function rememberPage(key,data) {
    var pages=_recentPages.filter(p=>p.key!==key && p.expires>Date.now())
    pages.push({key:key,data:data,expires:Date.now()+60000})
    _recentPages=pages.slice(-16)
  }
  function cachedPage(key) {
    return _recentPages.find(p=>p.key===key && p.expires>Date.now())?.data
  }
  function relatedTitles(params,callback) {
    var key="related:"+params.itemId+":"+(params.personId || "")
    var cached=cachedPage(key), scope=browsingScope, generation=_detailGeneration
    if(cached){callback(cached,"");return}
    call("relatedTitles",params,function(data,error){
      if(scope!==root.browsingScope)return
      if(!error && generation===root._detailGeneration)root.rememberPage(key,data)
      callback(data,error)
    })
  }
  function applyPriority(result) {
    root.continueItems=result.continue || []
    root.nextUpHomeCount=Number(result.nextUpCount || 0)
    root.nextUpHomeItems=Array.isArray(result.nextUp) ? result.nextUp : []
    root.nextUpHomeError=String(result.nextUpError || "")
  }
  Timer {
    interval:300000
    repeat:true
    running:root.windowOpen && root.configured && root.clientSettings?.backgroundRefresh!==false
      && !root.serverBusy && !root.profileOpen && !root.dashboardOpen && !root.detail
      && !root.libraryPath.length && !root.searchOpen && !root.previewUrl
      && (!root.playing || root.clientSettings?.prioritizePlayback===false)
    onTriggered:if(!root.loading && !root.suggestionsBusy)root.refreshPriority()
  }
  function refreshPriority(){
    if(!configured || (playing && clientSettings?.prioritizePlayback!==false))return
    var seq=++_priorityGeneration, scope=browsingScope
    call("home",{priorityOnly:true},function(result,error){
      if(seq!==root._priorityGeneration || scope!==root.browsingScope || error)return
      root.applyPriority(result)
    })
  }
  property var libraryItems: []
  property var libraryPath: []
  property int libraryTotal: 0
  property int libraryStart: 0
  property int libraryRequestedStart: 0
  property bool libraryBusy: false
  property string libraryError: ""
  property var libraryOptions: ({sort:"name",descending:false,filter:"all",type:"all"})
  property int _browseGeneration: 0
  property int _playGeneration: 0
  property int _detailGeneration: 0
  property int _previewGeneration: 0
  property bool previewLoading: false
  property string previewUrl: ""
  property string trailerCandidate: ""
  property bool automaticPreview: false
  function closePreview() {
    root.trailerCandidate=""
    ++root._previewGeneration
    root.previewLoading=false
    var url=root.previewUrl
    root.previewUrl=""
    root.automaticPreview=false
    if (url) call("closePreview",{url:url},function(){})
  }
  function openPreview(automatic) {
    var item=root.detail
    if (automatic===true && (root.trailerCandidate!==item?.id || root.clientSettings?.trailerAutoplay!==true)) return
    if (automatic!==true && root.automaticPreview) closePreview()
    if (!item?.localTrailer || root.playing || root.previewLoading || root.previewUrl || !root.windowOpen) return
    root.trailerCandidate=""
    root.automaticPreview=automatic===true
    var generation=++root._previewGeneration, server=root.server, user=root.userId
    root.previewLoading=true
    root.lastError=""
    call("preview",{itemId:item.id},function(result,error) {
      if (generation!==root._previewGeneration || root.detail?.id!==item.id || server!==root.server
          || user!==root.userId || root.playing || !root.windowOpen) {
        if (result?.url) call("closePreview",{url:result.url},function(){})
        if (generation===root._previewGeneration) root.previewLoading=false
        return
      }
      root.previewLoading=false
      if (error || !/^http:\/\/127\.0\.0\.1:\d+\/play\/[0-9a-f]{64}$/.test(result?.url || "")) {
        if (!root.automaticPreview) root.lastError=qsTr("Could not open the local trailer.")
        root.automaticPreview=false
        return
      }
      root.previewUrl=result.url
    })
  }
  function detailsParams(id) {
    var p={itemId:id}
    if (root.detail?.id===id && root.detail.editionId) p.editionId=root.detail.editionId
    return p
  }
  function chooseEdition(id) {
    var previous=root.detail
    if (!previous || root.detailLoading || previous.editionId===id || !previous.editions?.some(e=>e.id===id)) return
    var generation=++root._detailGeneration, server=root.server, user=root.userId
    root.detailLoading=true
    root.lastError=""
    call("details",{itemId:previous.id,editionId:id},function(result,error){
      if (generation!==root._detailGeneration || root.detail?.id!==previous.id || server!==root.server || user!==root.userId) return
      root.detailLoading=false
      if (error || result?.editionId!==id) {
        root.lastError=qsTr("This edition is unavailable. Reopen details to refresh.")
        root.detail=Object.assign({},previous)
        return
      }
      root.detail=result
      root.selectedSubtitle=result.selectedSubtitle ?? -1
    })
  }
  property var detail: null
  property var detailHistory: []
  property bool detailLoading: false
  property bool userDataLoading: false
  property int _userDataGeneration: 0
  property int selectedSubtitle: -1
  property var homeSuggestions: ({recommended:[],because:[],favorites:[],unwatched:[],released:[],rediscover:[],errors:{}})
  property bool suggestionsBusy: false
  property int _suggestionsGeneration: 0
  property var actionItem: null
  property var actionLibraryContext: null
  property var libraryCoverCache: ({})
  property var _libraryCoverPending: ({})
  property var _libraryCoverQueue: []
  property int _libraryCoverActive: 0
  property int _libraryCoverGeneration: 0
  property string actionMode: ""
  property var actionData: ({})
  property bool actionLoading: false
  property string actionError: ""
  property string notice: ""
  property int _actionGeneration: 0
  property string lastError: ""
  property bool loading: false
  property bool windowOpen: false
  property bool showBarIcon: true
  property bool showSpotlight: true
  property bool spotlightPaused: false

  property int _nextId: 0
  property var _pending: ({})
  property string _startupError: ""

  // ------------------------------------------------------------- plumbing

  function handleLine(line) {
    var message = Wire.parse(line)
    if (!message) return

    if (message.id !== undefined && message.id !== null) {
      var key = String(message.id)
      var callback = root._pending[key]
      if (!callback) return
      delete root._pending[key]
      if (message.error) callback(null, String(message.error.message || "request failed"))
      else callback(message.result || ({}), "")
      return
    }

    if (message.method === "home.priority" && root.configured && message.params?.generation===root._homeGeneration
        && root._inFlightHome===root._homeGeneration && root._earlyHome!==root._homeGeneration) {
      root._earlyHome=root._homeGeneration
      root.applyPriority(message.params)
    }
    if (message.method === "syncplay") watchGroup.receive(message.params || {})
    if (message.method === "offline.changed") offlineStore.changed(message.params || {})
    if (message.method === "task.finished") {
      var task = message.params || {}
      if (task.error) root.lastError = String(task.error)
      else root.notice = String(task.message || "Task finished.")
    }

    if (message.method === "playback.sync") {
      var sync = message.params || {}
      if (root.configured && sync.userId === root.userId && sync.server === root._syncServer && String(sync.scope || "") === root._syncScope) {
        applyPlaybackSync(sync)
        if (sync.finished) refreshPlaybackData(sync.itemId)
        maybePlayAfterSync()
      }
    }
    if (message.method === "playback.changed") {
      var change = message.params || {}
      if (root.playing && change.playSessionId && change.playSessionId !== root.playing.playSessionId) return
      root.playing = change.playing ? change : null
    }
  }

  function call(method, params, callback) {
    if (root._shutdownSent && method !== "shutdown") {
      if (callback) callback(null, qsTr("Finarchy is shutting down."))
      return
    }
    if (!backend.running) {
      if (callback) callback(null, root._startupError || "The backend is not running.")
      return
    }
    root._nextId += 1
    var id = String(root._nextId)
    if (callback) root._pending[id] = callback
    backend.write(Wire.request(id, method, params))
  }

  function applyStatus(status) {
    if (!status) return
    var temporaryConnectionId = String(status.temporaryConnectionId || "")
    var scopeChanged = root.temporaryConnectionId !== temporaryConnectionId
    var accountChanged = scopeChanged || !status.configured || !root.configured || root.server !== String(status.server || "") || root.userId !== String(status.userId || "")
    if (accountChanged || root.userName !== String(status.userName || "")) { clearAccount(); closeProfile() }
    if (accountChanged) closeDashboard()
    root.ready = true
    root.configured = status.configured === true
    root.server = String(status.server || "")
    root.temporaryConnectionId = temporaryConnectionId
    root.serverSettings = status.servers || ({})
    // A partial/error status must not make unrelated saved entries disappear.
    if(status.connections && Array.isArray(status.connections.entries))root.connectionEntries=status.connections.entries
    root.connectionError = String(status.connectionError || "")
    if(root.connectionError)root.notice=root.connectionError
    if (accountChanged || status.clientSettings !== undefined) {
      root.clientSettings = root.configured ? status.clientSettings || ({}) : ({})
      root.clientSettingsError = root.configured ? String(status.clientSettingsError || "") : ""
    }
    if (accountChanged) {
      root.resetSuggestions()
      root.closePreview()
      ++root._detailGeneration
      root.detail=null
      root.detailHistory=[]
      root.detailLoading=false
      root.selectedSubtitle=-1
      root.advancedOpening = false
      root.interruptedPlayback = null
      root._userDataGeneration++; root.userDataLoading=false
      root._homeGeneration++
      root.continueItems=[];root.nextUpHomeItems=[];root.nextUpHomeError="";root.sections=[]
      root.cancelNextUp();root.playbackQuality="direct"
      root.resetLibrary()
      root.clearSearch()
      root._inboxGeneration++;root.inboxItems=[];root.inboxUnread=0;root.inboxBusy=false;root._inboxWrite=false;root.inboxError="";root._pendingInboxAction=null
      root._syncVersion = -1; root.playbackSyncError = ""; root.playbackSyncPending = false; root.playbackRecoveryCount = 0; root._awaitingStopId=""; root._playAfterSync=null
    }
    root.userName = String(status.userName || "")
    root.userId = String(status.userId || "")
    root.seerrScope = String(status.seerrScope || "")
    root._syncServer = String((status.playbackSync || {}).server || "")
    root._syncScope = String((status.playbackSync || {}).scope || "")
    applyPlaybackSync(status.playbackSync || {})
    root.mpv = status.mpv === true
    root.playing = status.playing || null
    if (accountChanged) {
      root._brandingGeneration++
      root.serverBranding = ({})
      root.brandingBusy = false
      root._brandingRetries=0;root._brandingRetryPending=false
      if (root.configured) refreshBranding()
    }
  }

  function refreshBranding(retry) {
    if (!root.configured || root.brandingBusy) return
    if(!retry)root._brandingRetries=0
    root._brandingRetryPending=false
    var generation = ++root._brandingGeneration
    var serverAtRequest = root.server, userAtRequest = root.userId
    root.brandingBusy = true
    call("branding", {}, function(result, error) {
      if (generation !== root._brandingGeneration || serverAtRequest !== root.server || userAtRequest !== root.userId || !root.configured) return
      root.brandingBusy = false
      if(error && String(error).indexOf("identity changed")>=0){root.serverBranding=({});return}
      var failed=!!error || !result || result.logoUnavailable===true
      if(!error && result){
        var raw=String(result.logo || "")
        var logo=raw.length<=700000 && /^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(raw)?raw:""
        if(raw && !logo)failed=true
        root.serverBranding={name:String(result.name || root.serverBranding.name || "").slice(0,128),logo:logo || (failed?String(root.serverBranding.logo || ""):"")}
      }
      root._brandingRetryPending=failed && root._brandingRetries<3
    })
  }
  Timer {
    interval:Math.pow(3,root._brandingRetries)*1000
    running:root.windowOpen && root.configured && root._brandingRetryPending && !root.brandingBusy
    onTriggered:{root._brandingRetries++;root.refreshBranding(true)}
  }
  Timer {
    interval:20000;running:root.brandingBusy
    onTriggered:{root._brandingGeneration++;root.brandingBusy=false;root._brandingRetryPending=root._brandingRetries<3}
  }

  function applySettings(settings) {
    if (!settings) return
    root.showBarIcon = settings.showBarIcon !== false
    root.showSpotlight = settings.showSpotlight !== false
  }

  // ------------------------------------------------------------- commands

  function connectionRequest(action, params, callback) {
    if (root.serverBusy) return
    root.serverBusy=true;root.serverError=""
    var generation=++root._serverGeneration
    call("connections",Object.assign({action:action,confirmed:true},params || {}),function(result,error){
      if(generation!==root._serverGeneration)return
      root.serverBusy=false
      if(error){root.serverError=error;if(callback)callback(false);return}
      if(result.status){root.stop();root.closeProfile();root.clearAccount();root.closeItemAction();root.homeView();root.applyStatus(result.status);root.refresh()}
      root.connectionEntries=(result.connections || result).entries || []
      if(callback)callback(true)
    })
  }
  function selectConnection(id) {
    if(root.serverBusy || root.profileOpen || root.usersOpen || root.librariesOpen || root.pluginsOpen || root.tasksOpen)return
    var generation=++root._serverGeneration,operation="connection-"+generation
    root._serverOperation=operation;root.serverBusy=true;root.serverSwitching=true;root.serverError="";root.lastError="";root.notice=""
    root.stop();root.clearAccount();root.closeItemAction();root.homeView()
    root._inboxGeneration++;root.inboxBusy=false;root.inboxItems=[];root.inboxUnread=0
    call("connections",{action:"select",id:id,operation:operation},function(result,error){
      if(generation!==root._serverGeneration)return
      if(error){root.serverBusy=false;root.serverSwitching=false;root.serverError=error;root.notice=error;return}
      call("connections",{action:"commit",operation:operation},function(status,error){
        if(generation!==root._serverGeneration)return
        root.serverBusy=false;root.serverSwitching=false
        if(error){root.serverError=error;root.notice=error;return}
        root.continueItems=[];root.sections=[];root.applyStatus(status);root.refresh()
        if(!status.configured)root.notice=qsTr("Sign in to the selected server. Your other saved servers and logins are unchanged.")
      })
    })
  }
  function clearSearch(keepOptions) {
    root._searchGeneration++;root.searchOpen=false;root.searchQuery="";root.searchItems=[];root.searchTotal=0;root.searchNextStart=0;root.searchBusy=false;root.searchError=""
    if(!keepOptions)root.searchOptions={sort:"name",descending:false,filter:"all",type:"all"}
  }
  function updateSearchOptions(patch) {
    root.searchOptions=Object.assign({},root.searchOptions,patch)
    root.searchMedia(root.searchQuery)
  }
  function searchMedia(query,more) {
    root.cancelNextUp()
    if(!root.configured || root.serverBusy || (more && root.searchBusy))return
    query=String(query || "").trim()
    if(!query)return
    if(!more){root.clearSearch(true);root.searchQuery=query;root.searchOpen=true;root.detail=null;root.lastError=""}
    var generation=++root._searchGeneration,server=root.server,user=root.userId,start=more?root.searchNextStart:0
    root.searchBusy=true;root.searchError=""
    call("search",Object.assign({query:query,start:start},root.searchOptions),function(result,error){
      if(generation!==root._searchGeneration || server!==root.server || user!==root.userId || !root.configured)return
      root.searchBusy=false
      if(error){root.searchError=error;return}
      var seen={};root.searchItems=(more?root.searchItems:[]).concat(result.items || []).filter(function(item){if(seen[item.id])return false;seen[item.id]=true;return true})
      root.searchNextStart=Number(result.nextStart===undefined?start+(result.items || []).length:result.nextStart)
      root.searchTotal=Number(result.total || root.searchItems.length)
      if(root.searchNextStart<=start && root.searchNextStart<root.searchTotal){root.searchError=qsTr("The server returned no further results. Refresh to try again.");root.searchTotal=root.searchNextStart}
    })
  }
  function inboxRequest(action,id) {
    if(!root.configured || root.serverBusy)return
    if(root.inboxBusy){if(action==="read" || action==="readAll")root._pendingInboxAction={action:action,id:id};return}
    var generation=++root._inboxGeneration,server=root.server,user=root.userId
    root.inboxBusy=true;root.inboxError="";root._inboxWrite=action==="read" || action==="readAll"
    call("inbox",{action:action,id:id || ""},function(result,error){
      if(generation!==root._inboxGeneration || server!==root.server || user!==root.userId || !root.configured)return
      root.inboxBusy=false;root._inboxWrite=false
      if(error){root.inboxError=error;root.inboxItems=[];root.inboxUnread=0}
      else {root.inboxItems=result.items || [];root.inboxUnread=Number(result.unread || 0);root.inboxTruncated=result.truncated===true}
      var pending=root._pendingInboxAction;root._pendingInboxAction=null
      if(pending)root.inboxRequest(pending.action,pending.id)
    })
  }
  Timer { interval:120000;repeat:true;running:root.backendEnabled && root.windowOpen && root.configured && !root.serverBusy;onTriggered:root.inboxRequest("refresh") }

  function saveServerAddresses(local,remote,callback) {
    if(root.serverBusy) return
    root.serverBusy=true;root.serverError=""
    call("server",{action:"save",local:local,remote:remote},function(result,error){
      root.serverBusy=false
      if(error){root.serverError=error;if(callback)callback(false);return}
      root.serverSettings=result
      if(callback)callback(true)
    })
  }

  function switchServer(kind) {
    if(root.serverBusy) return
    var generation=++root._serverGeneration
    var operation="switch-"+generation
    root._serverOperation=operation
    root.serverBusy=true;root.serverSwitching=true;root.serverError="";root.lastError=""
    stop();closeProfile();clearAccount();closeItemAction();homeView()
    call("server",{action:"switch",kind:kind,operation:operation},function(result,error){
      if(generation!==root._serverGeneration) return
      if(error){root.serverBusy=false;root.serverSwitching=false;root.serverError=error;root.lastError=error;return}
      call("server",{action:"commit",operation:operation},function(status,error){
        if(generation!==root._serverGeneration) return
        root.serverBusy=false;root.serverSwitching=false
        if(error){root.serverError=error;root.lastError=error;return}
        root.continueItems=[];root.sections=[]
        root.applyStatus(status);root.refresh()
      })
    })
  }

  function cancelServerSwitch() {
    if(!root.serverSwitching) return
    var operation=root._serverOperation
    var generation=++root._serverGeneration
    root.serverBusy=false;root.serverSwitching=false;root.serverError="";root.lastError=""
    call("server",{action:"cancel",operation:operation},function(result,error){
      if(generation!==root._serverGeneration) return
      if(error){root.serverError=error;root.lastError=error;return}
      root.applyStatus(result)
    })
  }

  function clearAccount() {
    resetSuggestions()
    closeDashboard()
    root._homeGeneration++
    root.continueItems=[];root.nextUpHomeItems=[];root.nextUpHomeError="";root.sections=[]
    root._accountGeneration += 1
    root.account = ({})
    root.accountLoading = false
    root.accountError = ""
  }

  function refreshAccount() {
    // Rechecking menu permissions must not close editors or discard drafts.
    root._accountGeneration += 1
    root.account = ({})
    root.accountLoading = false
    root.accountError = ""
    if (!root.configured) return
    var generation = root._accountGeneration
    root.accountLoading = true
    call("account", {}, function(result, error) {
      if (generation !== root._accountGeneration) return
      root.accountLoading = false
      if (error) { root.accountError = error; return }
      root.account = result
      if (result.administrator !== true) closeDashboard()
    })
  }

  function openDashboard() {
    root.cancelNextUp()
    // App routes navigation through each editor's unsaved-change guard first.
    if (!root.configured || root.serverBusy || root.profileSaving || root.usersSaving || root.librariesSaving || root.pluginsSaving || root.tasksSaving || root.playing || root.account.administrator !== true) return
    closeProfile()
    closeDashboard()
    closeItemAction()
    root._dashboardRouteGeneration += 1
    root.dashboardOpen = true
    refreshDashboard()
  }

  function closeDashboard() {
    closeTasks()
    closePlugins()
    closeLibraries()
    closeUsers()
    root._dashboardGeneration += 1
    root._dashboardRouteGeneration += 1
    root.dashboardOpen = false
    root.dashboardData = null
    root.dashboardBusy = false
    root.dashboardError = ""
    root.dashboardScanError = ""
    root.dashboardScanNotice = ""
    root.dashboardScanBusy = false
    root.dashboardScanRequestPending = false
    root.dashboardScanObservedRunning = false
    root.dashboardScanObservedRunningSignature = ""
    root.dashboardScanBaseline = ""
    root.dashboardScanBaselineKnown = false
    root.invalidateDashboardScanStatus()
  }

  function openTasks() {
    root.cancelNextUp()
    if (!root.configured || root.serverBusy || root.usersOpen || root.librariesOpen || root.pluginsOpen || root.profileOpen || root.playing || root.account.administrator !== true) return
    root.tasksOpen = true
    root.tasksNotice = ""
    loadTasks("")
  }

  function closeTasks() {
    root._tasksGeneration += 1
    root.tasksOpen = false
    root.tasksList = []
    root.tasksData = null
    root.tasksBusy = false
    root.tasksSaving = false
    root.tasksNeedsRefresh = false
    root.tasksError = ""
    root.tasksNotice = ""
  }

  function loadTasks(id) {
    if (!root.tasksOpen || root.tasksSaving) return
    var generation = ++root._tasksGeneration
    var server = root.server, user = root.userId
    root.tasksBusy = true
    root.tasksData = null
    root.tasksList = []
    root.tasksError = ""
    // An unsuccessful refresh must not unlock an uncertain mutation.
    call("tasks", id ? {action:"get",taskId:id} : {action:"list"}, function(result,error) {
      if (generation !== root._tasksGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.tasksBusy = false
      if (error) { root.tasksError = error; return }
      root.tasksNeedsRefresh = false
      if (id) root.tasksData = result
      else root.tasksList = result.tasks || []
    })
  }

  function tasksRequest(action,args) {
    if (!root.tasksOpen || root.tasksBusy || root.tasksNeedsRefresh) return
    var generation = ++root._tasksGeneration
    var server = root.server, user = root.userId
    root.tasksBusy = true; root.tasksSaving = true; root.tasksError = ""; root.tasksNotice = ""
    call("tasks", Object.assign({},args,{action:action,confirmed:true}), function(result,error) {
      if (generation !== root._tasksGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.tasksBusy = false; root.tasksSaving = false
      if (error) { root.tasksError = error; root.tasksNeedsRefresh = true; return }
      root.tasksNotice = String(result.message || qsTr("Task request accepted. Refresh to verify."))
      loadTasks(args.taskId)
    })
  }

  function openPlugins() {
    root.cancelNextUp()
    if (!root.configured || root.serverBusy || root.tasksOpen || root.usersOpen || root.librariesOpen || root.profileOpen || root.playing || root.account.administrator !== true) return
    root.pluginsOpen = true
    root.pluginsNotice = ""
    loadPlugins("list")
  }

  function closePlugins() {
    root._pluginsGeneration += 1
    root.pluginsOpen = false
    root.pluginsData = null
    root.pluginsBusy = false
    root.pluginsSaving = false
    root.pluginsNeedsRefresh = false
    root.pluginsError = ""
    root.pluginsNotice = ""
  }

  function loadPlugins(tab) {
    if (!root.pluginsOpen || root.pluginsSaving) return
    var generation = ++root._pluginsGeneration
    var server = root.server, user = root.userId
    root.pluginsTab = tab === "catalog" ? "catalog" : "list"
    root.pluginsBusy = true
    root.pluginsData = null
    root.pluginsError = ""
    root.pluginsNeedsRefresh = false
    call("plugins", {action:root.pluginsTab}, function(result,error) {
      if (generation !== root._pluginsGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.pluginsBusy = false
      if (error) { root.pluginsError = error; return }
      root.pluginsData = result
    })
  }

  function pluginsRequest(action,args) {
    if (!root.pluginsOpen || root.pluginsBusy || root.pluginsNeedsRefresh) return
    var generation = ++root._pluginsGeneration
    var server = root.server, user = root.userId
    root.pluginsBusy = true; root.pluginsSaving = true; root.pluginsError = ""; root.pluginsNotice = ""
    call("plugins", Object.assign({},args,{action:action,confirmed:true}), function(result,error) {
      if (generation !== root._pluginsGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.pluginsBusy = false; root.pluginsSaving = false
      if (error) { root.pluginsError = error; root.pluginsNeedsRefresh = true; return }
      root.pluginsNotice = String(result.message || qsTr("Plugin request accepted. Refresh to verify; Jellyfin is not restarted automatically."))
      loadPlugins("list")
    })
  }

  function openLibraries() {
    root.cancelNextUp()
    if (!root.configured || root.serverBusy || root.tasksOpen || root.pluginsOpen || root.usersOpen || root.profileOpen || root.playing || root.account.administrator !== true) return
    root.librariesOpen = true
    root.librariesNotice = ""
    loadLibraries("")
  }

  function closeLibraries() {
    if (root.actionLibraryContext) closeItemAction()
    resetLibraryCovers()
    root._librariesGeneration += 1
    root.librariesOpen = false
    root.librariesList = []
    root.libraryAdminData = null
    root.librariesBusy = false
    root.librariesSaving = false
    root.librariesNeedsRefresh = false
    root.librariesError = ""
    root.librariesNotice = ""
  }

  function loadLibraries(id) {
    resetLibraryCovers()
    if (!root.librariesOpen || root.librariesSaving) return
    var generation = ++root._librariesGeneration
    var server = root.server, user = root.userId
    root.librariesBusy = true
    root.libraryAdminData = null
    root.librariesList = []
    root.librariesError = ""
    root.librariesNeedsRefresh = false
    call("libraries", id ? {action:"get",libraryId:id} : {action:"list"}, function(result,error) {
      if (generation !== root._librariesGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.librariesBusy = false
      if (error) { root.librariesError = error; return }
      if (id) root.libraryAdminData = result
      else root.librariesList = result.libraries || []
    })
  }

  function librariesRequest(action, args) {
    if (!root.librariesOpen || root.librariesBusy || root.librariesNeedsRefresh) return
    var generation = ++root._librariesGeneration
    var server = root.server, user = root.userId
    var selected = root.libraryAdminData ? root.libraryAdminData.library.id : ""
    var params = Object.assign({}, args, {action:action,confirmed:true})
    root.librariesBusy = true; root.librariesSaving = true; root.librariesError = ""; root.librariesNotice = ""
    call("libraries", params, function(result,error) {
      if (generation !== root._librariesGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.librariesBusy = false; root.librariesSaving = false
      if (error) { root.librariesError = error; root.librariesNeedsRefresh = true; return }
      root.librariesNotice = String(result.message || qsTr("Library change accepted."))
      // Renaming without a scan can temporarily remove the server UUID. Show
      // the reconciled list instead of reopening an old, now-unresolved ID.
      loadLibraries(action === "create" || action === "remove" || action === "name.save" ? "" : selected)
      if (action !== "scan") root.refresh()
    })
  }

  function openUsers() {
    root.cancelNextUp()
    if (!root.configured || root.serverBusy || root.tasksOpen || root.pluginsOpen || root.librariesOpen || root.profileOpen || root.playing || root.account.administrator !== true) return
    root.usersOpen = true
    root.usersNotice = ""
    loadUsers("")
  }

  function resetLibraryCovers() {
    root._libraryCoverGeneration++
    root.libraryCoverCache=({});root._libraryCoverPending=({})
    root._libraryCoverQueue=[];root._libraryCoverActive=0
  }
  function requestLibraryCover(id) {
    if (!root.librariesOpen || !id || root.libraryCoverCache[id]!==undefined
      || root._libraryCoverPending[id] || root._libraryCoverQueue.length>=500) return
    root._libraryCoverPending[id]=true
    root._libraryCoverQueue.push(id)
    pumpLibraryCovers()
  }
  function pumpLibraryCovers() {
    while(root.librariesOpen && root._libraryCoverActive<4 && root._libraryCoverQueue.length)
      sendLibraryCover(root._libraryCoverQueue.shift())
  }
  function sendLibraryCover(id) {
    var generation=root._libraryCoverGeneration,server=root.server,user=root.userId
    root._libraryCoverActive++
    call("libraries",{action:"cover",libraryId:id},function(result,error){
      if(generation!==root._libraryCoverGeneration || !root.librariesOpen || server!==root.server || user!==root.userId)return
      root._libraryCoverActive--;delete root._libraryCoverPending[id]
      var image=!error&&result?String(result.image||""):""
      if(image.length>1400000 || !/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(image))image=""
      var cache=Object.assign({},root.libraryCoverCache);cache[id]=image
      var keys=Object.keys(cache),bytes=keys.reduce((total,key)=>total+cache[key].length,0)
      while(keys.length>128 || bytes>8*1024*1024){var oldest=keys.shift();bytes-=cache[oldest].length;delete cache[oldest]}
      root.libraryCoverCache=cache
      pumpLibraryCovers()
    })
  }

  function resetUserAvatars() {
    root._userAvatarGeneration++
    root.userAvatarCache = ({})
    root._userAvatarPending = ({})
    root._userAvatarQueue = []
    root._userAvatarActive = 0
  }

  function requestUserAvatar(id,tag) {
    if (!root.usersOpen || !id || !tag || !/^[A-Za-z0-9_-]{1,128}$/.test(tag)) return
    var key="avatar-"+id+"-"+tag
    if (root.userAvatarCache[key] !== undefined || root._userAvatarPending[key] || root._userAvatarQueue.length >= 500) return
    root._userAvatarPending[key]=true
    root._userAvatarQueue.push({id:id,tag:tag,key:key})
    pumpUserAvatars()
  }

  function pumpUserAvatars() {
    while (root.usersOpen && root._userAvatarActive < 4 && root._userAvatarQueue.length) {
      var entry=root._userAvatarQueue.shift()
      sendUserAvatar(entry)
    }
  }

  function sendUserAvatar(entry) {
    var generation=root._userAvatarGeneration,server=root.server,user=root.userId
    root._userAvatarActive++
    call("users",{action:"avatar",userId:entry.id,imageTag:entry.tag},function(result,error){
      if (generation!==root._userAvatarGeneration || !root.usersOpen || server!==root.server || user!==root.userId) return
      root._userAvatarActive--
      delete root._userAvatarPending[entry.key]
      var image=!error&&result ? String(result.image||"") : ""
      if (image.length>1400000 || !/^data:image\/png;base64,[A-Za-z0-9+/=]+$/.test(image)) image=""
      var cache=Object.assign({},root.userAvatarCache)
      cache[entry.key]=image
      var keys=Object.keys(cache),bytes=keys.reduce(function(total,key){return total+cache[key].length},0)
      while(keys.length>128 || bytes>8*1024*1024) { var oldest=keys.shift();bytes-=cache[oldest].length;delete cache[oldest] }
      root.userAvatarCache=cache
      pumpUserAvatars()
    })
  }

  function closeUsers() {
    root._usersGeneration += 1
    resetUserAvatars()
    root.usersOpen = false
    root.usersList = []
    root.usersData = null
    root.usersBusy = false
    root.usersSaving = false
    root.usersNeedsRefresh = false
    root.usersError = ""
    root.usersNotice = ""
  }

  function loadUsers(id) {
    if (!root.usersOpen || root.usersSaving) return
    resetUserAvatars()
    var generation = ++root._usersGeneration
    var server = root.server, user = root.userId
    root.usersBusy = true
    root.usersData = null
    root.usersList = []
    root.usersError = ""
    root.usersNeedsRefresh = false
    call("users", id ? {action:"get",userId:id} : {action:"list"}, function(result,error) {
      if (generation !== root._usersGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.usersBusy = false
      if (error) { root.usersError = error; return }
      if (id) root.usersData = result
      else root.usersList = result.users || []
    })
  }

  function usersRequest(action, args) {
    if (!root.usersOpen || root.usersBusy || root.usersNeedsRefresh) return
    var generation = ++root._usersGeneration
    var server = root.server, user = root.userId
    var selected = root.usersData ? root.usersData.user.id : ""
    var params = Object.assign({}, args, {action:action,confirmed:true})
    root.usersBusy = true; root.usersSaving = true; root.usersError = ""; root.usersNotice = ""
    call("users", params, function(result,error) {
      if (generation !== root._usersGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.usersBusy = false; root.usersSaving = false
      if (error) { root.usersError = error; root.usersNeedsRefresh = true; return }
      root.usersNotice = qsTr("User change completed.")
      loadUsers(action === "create" || action === "delete" ? "" : selected)
    })
  }

  function refreshDashboard() {
    if (!root.dashboardOpen || root.dashboardBusy) return
    var generation = ++root._dashboardGeneration
    var server = root.server, user = root.userId
    root.dashboardBusy = true
    root.dashboardData = null
    root.dashboardError = ""
    call("dashboard", {}, function(result, error) {
      if (generation !== root._dashboardGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.dashboardBusy = false
      if (error) { root.dashboardError = error; return }
      root.dashboardData = Object.assign({}, result, {receivedAt:Date.now()})
    })
  }

  function invalidateDashboardScanStatus(clearRequest) {
    if(clearRequest===undefined)clearRequest=true
    root._dashboardScanStatusGeneration++
    root.dashboardScanStatusBusy = false
    root.dashboardScanStatus = null
    root.dashboardScanStatusError = ""
    if(clearRequest) {
      root.dashboardScanRequestPending = false
      root.dashboardScanObservedRunning = false
      root.dashboardScanObservedRunningSignature = ""
      root.dashboardScanBaseline = ""
      root.dashboardScanBaselineKnown = false
    }
  }

  function scanResultSignature(result) {
    if(!result)return ""
    return [String(result.status || ""),String(result.startUtc || ""),String(result.endUtc || "")].join("|")
  }

  function refreshDashboardScanStatus() {
    if(!root.windowOpen || !root.dashboardOpen || !root.configured || root.account.administrator!==true
        || root.dashboardScanStatusBusy || root.dashboardScanBusy)return false
    var generation=++root._dashboardScanStatusGeneration
    var route=root._dashboardRouteGeneration,server=root.server,user=root.userId
    root.dashboardScanStatusBusy=true
    root.dashboardScanStatusError=""
    call("dashboard",{action:"scanStatus"},function(result,error){
      if(generation!==root._dashboardScanStatusGeneration)return
      root.dashboardScanStatusBusy=false
      if(!root.windowOpen || !root.dashboardOpen || !root.configured || root.account.administrator!==true
          || route!==root._dashboardRouteGeneration || server!==root.server || user!==root.userId)return
      if(error || !result || typeof result.available!=="boolean") {
        root.dashboardScanStatus=null
        root.dashboardScanStatusError=qsTr("Could not refresh scan progress. Try refreshing the Dashboard.")
        if(error && (String(error).toLowerCase().includes("administrator") || String(error)==="Not signed in.")) {
          root.account=Object.assign({},root.account,{administrator:false})
          root.closeDashboard()
        }
        return
      }
      if(result.available!==false
          && (!["Idle","Running","Cancelling","Unknown"].includes(result.state)
            || (result.progress!==null && (typeof result.progress!=="number"
              || !isFinite(result.progress) || result.progress<0 || result.progress>100))
            || (result.lastResult!==null && (typeof result.lastResult!=="object"
              || !["Completed","Failed","Cancelled","Unknown"].includes(result.lastResult.status))))){
        root.dashboardScanStatus=null
        root.dashboardScanStatusError=qsTr("Jellyfin returned an invalid scan status.")
        return
      }
      var last=result.lastResult?{
        status:result.lastResult.status,
        startUtc:String(result.lastResult.startUtc || "").slice(0,128),
        endUtc:String(result.lastResult.endUtc || "").slice(0,128),
        hasError:result.lastResult.hasError===true
      }:null
      root.dashboardScanStatus={available:result.available,state:result.available?result.state:"Unavailable",
        progress:result.available?result.progress:null,lastResult:result.available?last:null}
      if(!result.available)return
      var currentSignature=root.scanResultSignature(last)
      if(result.state==="Running" && !root.dashboardScanObservedRunning) {
        root.dashboardScanObservedRunning=true
        root.dashboardScanObservedRunningSignature=currentSignature
      }
      if(root.dashboardScanRequestPending) {
        if(result.state==="Running") {
          root.dashboardScanNotice=qsTr("Scan request accepted. Jellyfin reports that the library scan is in progress.")
        } else if(result.state==="Cancelling") {
          root.dashboardScanNotice=qsTr("Jellyfin reports that the library scan is being cancelled.")
        } else if(result.state==="Idle" && last
            && ((root.dashboardScanObservedRunning
                && currentSignature!==root.dashboardScanObservedRunningSignature)
              || (root.dashboardScanBaselineKnown
                && currentSignature!==root.dashboardScanBaseline))) {
          root.dashboardScanRequestPending=false
          root.dashboardScanObservedRunning=false
          root.dashboardScanObservedRunningSignature=""
          root.dashboardScanNotice=qsTr("Jellyfin reports the RefreshLibrary result: %1.").arg(last.status)
        } else {
          root.dashboardScanNotice=qsTr("Scan request accepted. Waiting for Jellyfin to report scan status.")
        }
      }
    })
    return true
  }

  function requestDashboardScan(server, user, routeGeneration) {
    if (!root.windowOpen || !root.dashboardOpen || root.dashboardScanBusy || !root.configured
        || root.account.administrator !== true || server !== root.server
        || user !== root.userId || routeGeneration !== root._dashboardRouteGeneration
        || root.dashboardScanRequestPending
        || (root.dashboardScanStatus && root.dashboardScanStatus.available
          && ["Running","Cancelling"].includes(root.dashboardScanStatus.state))) return false
    var generation = ++root._dashboardScanGeneration
    root.dashboardScanBaselineKnown=!!(root.dashboardScanStatus && root.dashboardScanStatus.available)
    root.dashboardScanBaseline=root.dashboardScanBaselineKnown
      ? root.scanResultSignature(root.dashboardScanStatus.lastResult) : ""
    root.dashboardScanBusy = true
    root.dashboardScanError = ""
    root.dashboardScanNotice = ""
    call("dashboard", {action:"scanAll",confirmed:true}, function(result, error) {
      if (generation !== root._dashboardScanGeneration) return
      root.dashboardScanBusy = false
      if (!root.dashboardOpen || !root.configured || server !== root.server || user !== root.userId
          || routeGeneration !== root._dashboardRouteGeneration) return
      if (error) { root.dashboardScanError = error; return }
      root.dashboardScanRequestPending=true
      root.dashboardScanObservedRunning=false
      root.dashboardScanObservedRunningSignature=""
      root.dashboardScanNotice = qsTr("Scan request accepted. Waiting for Jellyfin to report scan status.")
      if(root.windowOpen)root.refreshDashboardScanStatus()
    })
    return true
  }

  function openProfile() {
    root.cancelNextUp()
    if (!root.configured || root.profileOpen) return
    closeDashboard()
    closeItemAction()
    if (root.playing) stop()
    root.profileOpen = true
    root.profileNotice = ""
    refreshProfile()
  }

  function closeProfile() {
    root._profileGeneration += 1
    root.profileOpen = false
    root.profileData = null
    root.profileBusy = false
    root.profileSaving = false
    root.profileError = ""
    root.profileNotice = ""
    root.profilePreferencesNeedsRefresh = false
  }

  function refreshProfile() {
    if (!root.profileOpen) return
    var generation = ++root._profileGeneration
    root.profileBusy = true
    root.profileError = ""
    root.profileData = null
    call("profile", {action:"get"}, function(result, error) {
      if (generation !== root._profileGeneration) return
      root.profileBusy = false
      if (error) { root.profileError = error; return }
      root.profileData = result
      if (result.clientSettings) root.clientSettings = result.clientSettings
      root.clientSettingsError = String(result.clientSettingsError || "")
      root.profilePreferencesNeedsRefresh = false
    })
  }

  function profileRequest(action, args) {
    if (!root.profileOpen || root.profileBusy || !root.profileData || ((action === "configuration.save" || action === "client.save") && root.profilePreferencesNeedsRefresh)) return
    var generation = root._profileGeneration
    var userAtRequest = root.userId, serverAtRequest = root.server
    root.profileBusy = true
    root.profileSaving = true
    root.profileError = ""
    root.profileNotice = ""
    call("profile", Object.assign({}, args || {}, {action:action,confirmed:true}), function(result, error) {
      if (generation !== root._profileGeneration || root.userId !== userAtRequest || root.server !== serverAtRequest) return
      root.profileBusy = false
      root.profileSaving = false
      if (error) { root.profileError = error; if(action === "configuration.save" || action === "client.save") root.profilePreferencesNeedsRefresh = true; return }
      if (action === "client.save" && result.clientSettings) {
        root.clientSettings = result.clientSettings
        if(args.changes.showRecent!==undefined || args.changes.artQuality!==undefined)root.refresh(true)
        else refreshSuggestions()
      }
      root.profileNotice = action === "client.save" ? qsTr("Finarchy-only settings saved on this device.") : action === "configuration.save" ? qsTr("Stored preferences saved.") : action === "policy.save" ? qsTr("Account permissions saved.") : action === "password.change" ? qsTr("Password changed.") : action === "password.reset" ? qsTr("Account password removed.") : qsTr("Profile picture updated.")
      refreshProfile()
    })
  }

  function refresh(force) {
    if(!force && root.configured && root._inFlightHome===root._homeGeneration)return
    if(root.configured && root.windowOpen)root.inboxRequest("refresh")
    if (!root.configured) { root._homeGeneration++;root.continueItems = [];root.nextUpHomeItems=[];root.nextUpHomeError="";root.sections = []; return }
    refreshSuggestions()
    root.loading = true
    var generation=++root._homeGeneration
    root._inFlightHome=generation
    var started=Date.now(), priority=++root._priorityGeneration
    var serverAtRequest=root.server, userAtRequest=root.userId
    call("home", { limit: 12, generation:generation }, function (result, error) {
      if(generation!==root._homeGeneration || !root.configured || root.server!==serverAtRequest || root.userId!==userAtRequest) return
      root._inFlightHome=-1
      root.loading = false
      if (error) {
        // A rejected token means the saved session is gone: go back to the
        // sign-in form instead of showing an error over an empty list.
        if (error.indexOf("session expired") !== -1) {
          closeProfile()
          clearAccount()
          root.configured = false
          root.continueItems = []
          root.nextUpHomeItems=[];root.nextUpHomeError=""
          root.sections = []
          root.lastError = ""
          return
        }
        root.lastError = error
        return
      }
      root.lastError = ""
      root.homeMs=Math.max(0,Date.now()-started)
      if(root._earlyHome!==generation && priority===root._priorityGeneration)root.applyPriority(result)
      root.sections = (result && result.libraries) ? result.libraries : []
    })
  }

  function loadHomePage(row, parentId, start, callback) {
    var generation = root._homeGeneration
    var connection = root.temporaryConnectionId, server = root.server, user = root.userId
    call("homePage", {row: row, parentId: parentId, start: start}, function(result, error) {
      if (!root.configured || generation !== root._homeGeneration || connection !== root.temporaryConnectionId
          || server !== root.server || user !== root.userId) return
      callback(result, error)
    })
  }

  function resetSuggestions() {
    root._suggestionsGeneration++
    root.suggestionsBusy=false
    root.homeSuggestions={recommended:[],because:[],favorites:[],unwatched:[],released:[],rediscover:[],errors:{}}
  }
  function refreshSuggestions() {
    resetSuggestions()
    if(!root.configured || !root.windowOpen || (root.playing && root.clientSettings?.prioritizePlayback!==false))return
    var generation=root._suggestionsGeneration,server=root.server,user=root.userId,connection=root.temporaryConnectionId
    root.suggestionsBusy=true
    call("recommendations",{},function(result,error){
      if(generation!==root._suggestionsGeneration || !root.configured || server!==root.server || user!==root.userId || connection!==root.temporaryConnectionId)return
      root.suggestionsBusy=false
      if(error){root.homeSuggestions={recommended:[],because:[],favorites:[],unwatched:[],released:[],rediscover:[],errors:{recommended:qsTr("Suggestions could not be loaded. Refresh Home to try again.")}};return}
      root.homeSuggestions=result || {recommended:[],because:[],favorites:[],unwatched:[],released:[],rediscover:[],errors:{}}
    })
  }

  function login(server, user, password, callback) {
    root.lastError = ""
    root.loading = true
    var selected=root.connectionEntries.find(function(entry){return entry.active})
    var params={server:server,user:user,password:password}
    if(selected || root.temporaryConnectionId)params.connectionId=selected ? selected.id : root.temporaryConnectionId
    call("login", params, function (result, error) {
      root.loading = false
      if (error) { root.lastError = error; if (callback) callback(false, error); return }
      root.applyStatus(result)
      root.refresh()
      if (callback) callback(true, "")
    })
  }

  function logout() {
    root._serverGeneration+=1;root.serverBusy=false;root.serverSwitching=false
    closeProfile()
    clearAccount()
    closeItemAction()
    root.notice = ""
    stop()
    root.configured = false
    root.clientSettings = ({})
    root.clientSettingsError = ""
    homeView()
    call("logout", {}, function (result) {
      root.applyStatus(result)
      root.continueItems = []
      root.nextUpHomeItems=[];root.nextUpHomeError=""
      root.sections = []
      root.playing = null
    })
  }

  function homeView() {
    root.detailPositions=({})
    root.homeScrollY=0
    closePreview()
    root.cancelNextUp()
    root.clearSearch()
    root._detailGeneration += 1
    root.detail = null
    root.detailHistory = []
    root.detailLoading = false
    root.resetLibrary()
    root.loading = false
  }

  function resetLibrary() {
    root._browseGeneration++;root.libraryPath=[];root.libraryItems=[];root.libraryTotal=0
    root.libraryStart=0;root.libraryRequestedStart=0;root.libraryBusy=false;root.libraryError=""
    root.libraryOptions={sort:"name",descending:false,filter:"all",type:"all"}
  }
  function updateLibraryOptions(patch) {
    root.libraryOptions=Object.assign({},root.libraryOptions,patch)
    root.loadLibrary(0,true)
  }
  function loadLibrary(start,reset) {
    if(!root.configured || !root.libraryPath.length || root.serverBusy)return
    var parent=root.libraryPath[root.libraryPath.length-1],server=root.server,user=root.userId
    var generation=++root._browseGeneration
    root.libraryRequestedStart=Math.max(0,Number(start || 0));root.libraryBusy=true;root.loading=true;root.libraryError="";root.lastError=""
    if(reset){root.libraryItems=[];root.libraryTotal=0;root.libraryStart=0}
    var requested=root.libraryRequestedStart
    call("library",Object.assign({parentId:parent.id,start:requested},root.libraryOptions),function(result,error){
      if(generation!==root._browseGeneration || !root.configured || root.server!==server || root.userId!==user || !root.libraryPath.length || root.libraryPath[root.libraryPath.length-1].id!==parent.id)return
      root.libraryBusy=false;root.loading=false
      if(error){root.libraryError=error;root.lastError=error;return}
      root.libraryStart=requested;root.libraryTotal=Number(result.total || 0);root.libraryItems=result.items || []
    })
  }
  function browse(item, back) {
    root.cancelNextUp()
    var path=root.libraryPath.slice()
    if(path.length)path[path.length-1]=Object.assign({},path[path.length-1],{start:root.libraryStart,options:root.libraryOptions})
    if(back)path.pop()
    else if(item)path.push({id:item.id,name:item.name || item.title,start:0,options:Object.assign({},root.libraryOptions)})
    if(!path.length){root.homeView();return}
    var parent=path[path.length-1]
    root.libraryPath=path;root.libraryOptions=parent.options || {sort:"name",descending:false,filter:"all",type:"all"}
    root.loadLibrary(parent.start || 0,true)
  }

  // Coalesce slider drags. Stop flushes before the backend retires the session.
  Timer {
    id: volumeSave
    interval: 350
    property var pending: null
    onTriggered: root.flushVolume()
  }
  function choosePlayerSetting(sessionId, key, value) {
    if (root.temporaryConnectionId || !sessionId || root.playing?.playSessionId !== sessionId) return
    var server = root.server, user = root.userId
    call("rememberPlayerChoice", {playSessionId:sessionId, key:key, value:value}, function(result,error) {
      if (error && server===root.server && user===root.userId)
        root.notice=qsTr("Could not save player preference: %1").arg(error)
    })
  }
  function chooseVolume(sessionId, level) {
    if (root.temporaryConnectionId || !root.playing || root.playing.playSessionId !== sessionId
        || !Number.isFinite(level)) return
    volumeSave.pending = {playSessionId:sessionId, volume:Math.round(Math.max(0, Math.min(100, level)))}
    volumeSave.restart()
  }
  function flushVolume() {
    volumeSave.stop()
    var pending = volumeSave.pending
    volumeSave.pending = null
    if (!pending || pending.playSessionId !== root.playing?.playSessionId) return
    var server = root.server, user = root.userId
    call("rememberVolume", pending, function(result, error) {
      if (error && server === root.server && user === root.userId)
        root.notice = qsTr("Could not save volume: %1").arg(error)
    })
  }

  // Only selector actions call this. Initial tracks, reconnects and progress
  // samples must never turn an automatic default into a permanent override.
  function chooseSubtitle(index) {
    var session = root.playing
    var item = session || root.detail
    if (!item) return
    var id = session ? session.itemId : item.id
    root.selectedSubtitle = index
    if (root.detail && root.detail.id === id)
      root.detail = Object.assign({}, root.detail, {selectedSubtitle:index})
    if (root.temporaryConnectionId) return
    var params = {itemId:id, index:index}
    if (session) params.playSessionId = session.playSessionId
    else if (index >= 0) params.track = (item.subtitles || []).find(t => t.index === index)
    var server = root.server, user = root.userId
    call("rememberSubtitle", params, function(result, error) {
      if (error && server === root.server && user === root.userId)
        root.notice = qsTr("Could not save subtitle preference: %1").arg(error)
    })
  }

  function inspect(item) {
    if (!item) return
    closePreview()
    root.cancelNextUp()
    if (item.isFolder && item.type !== "Series" && item.type !== "Season") {
      browse(item, false)
      return
    }
    if (root.detail) root.detailHistory = root.detailHistory.concat([root.detail]).slice(-24)
    var cached=root.cachedPage("details:"+item.id)
    root.detail = cached ? Object.assign({},item,cached) : item
    root.detailLoading = true
    root.selectedSubtitle = -1
    root.lastError = ""
    var generation = ++root._detailGeneration
    var previewToken=root._previewGeneration
    var server=root.server, user=root.userId
    call("details", {itemId: item.id}, function(result, error) {
      if (generation !== root._detailGeneration || root.detail?.id!==item.id || server!==root.server || user!==root.userId) return
      root.detailLoading = false
      if (error) { root.detail=item;root.lastError = error; return }
      var preview={}
      for(var key of ["logo","images","backdropImages","overview","genres","people","ratings","communityRating","criticRating","year","runtimeTicks"])
        if(result[key]!==undefined)preview[key]=result[key]
      root.rememberPage("details:"+item.id,preview)
      root.detail = result
      root.selectedSubtitle = Number.isInteger(result.selectedSubtitle) ? result.selectedSubtitle : -1
      if (previewToken===root._previewGeneration && root.clientSettings?.trailerAutoplay===true &&
          result.type==="Movie" && result.localTrailer===true && result.id===item.id && root.windowOpen && !root.playing)
        root.trailerCandidate=result.id
    })
  }

  function backDetails() {
    closePreview()
    root.cancelNextUp()
    root._detailGeneration += 1
    root.detailLoading = false
    root.lastError = ""
    root.selectedSubtitle = -1
    var history = root.detailHistory.slice()
    root.detail = history.length ? history.pop() : null
    root.selectedSubtitle = root.detail && Number.isInteger(root.detail.selectedSubtitle) ? root.detail.selectedSubtitle : -1
    root.detailHistory = history
  }

  function setUserData(kind, enabled) {
    setItemUserData(root.detail, kind, enabled)
  }

  function setItemUserData(item, kind, enabled) {
    if (!item || !root.configured || root.userDataLoading) return
    root.userDataLoading = true
    var id = item.id, server = root.server, user = root.userId
    var generation = ++root._userDataGeneration
    call("userData", {itemId: id, kind: kind, enabled: enabled}, function(result, error) {
      if (generation !== root._userDataGeneration || !root.configured || server !== root.server || user !== root.userId) return
      root.userDataLoading = false
      if (error) { root.lastError = error; return }
      root._recentPages=[]
      function update(item) {
        if (!item) return item
        var changes = {}
        if (item.id === id) {
          if (typeof result.Played === "boolean") changes.played = result.Played
          if (typeof result.IsFavorite === "boolean") changes.favorite = result.IsFavorite
          if (item === root.detail || item.userData !== undefined) changes.userData = result
        }
        if (Array.isArray(item.children)) changes.children = item.children.map(update)
        return Object.keys(changes).length ? Object.assign({}, item, changes) : item
      }
      root.continueItems = root.continueItems.map(update)
      root.nextUpHomeItems = root.nextUpHomeItems.map(update)
      root.libraryItems = root.libraryItems.map(update)
      root.searchItems = root.searchItems.map(update)
      root.sections = root.sections.map(function(section) {
        return Object.assign({}, section, {items: (section.items || []).map(update)})
      })
      var suggestions=Object.assign({},root.homeSuggestions)
      ;["recommended","because","unwatched"].forEach(function(key){
        suggestions[key]=(suggestions[key]||[]).map(update).filter(item=>item.played!==true)
      })
      suggestions.released=(suggestions.released||[]).map(update)
      suggestions.rediscover=(suggestions.rediscover||[]).map(update).filter(item=>item.played && !item.positionTicks)
      suggestions.favorites=(suggestions.favorites||[]).map(update).filter(item=>item.favorite===true)
      root.homeSuggestions=suggestions
      root.detailHistory = root.detailHistory.map(update)
      root.detail = update(root.detail)
    })
  }

  function loadItemMenu(item, callback) {
    call("itemAction", {itemId: item.id, action: "menu"}, callback)
  }

  function closeItemAction() {
    root._actionGeneration += 1
    root.actionMode = ""
    root.actionItem = null
    root.actionLibraryContext = null
    root.actionData = ({})
    root.actionLoading = false
    root.actionError = ""
  }

  function actionRequest(action, args, callback) {
    if (!root.actionItem || root.actionLoading) return
    root.actionLoading = true
    root.actionError = ""
    var generation = root._actionGeneration
    var params = Object.assign({}, args || {}, {itemId: root.actionItem.id, action: action})
    var server=root.server,user=root.userId
    var libraryContext=root.actionLibraryContext
    if (libraryContext) {
      if (!root.librariesOpen || root.librariesNeedsRefresh || root.account.administrator!==true
        || libraryContext.server!==root.server || libraryContext.user!==root.userId
        || action.indexOf("images.")!==0) {
        root.actionLoading=false;root.actionError=qsTr("Refresh Libraries before editing its images.");return
      }
      params=Object.assign({},args || {},{action:action,libraryId:libraryContext.id,expected:libraryContext.expected})
    }
    call(libraryContext ? "libraries" : "itemAction", params, function(result, error) {
      if (generation !== root._actionGeneration || server!==root.server || user!==root.userId) return
      root.actionLoading = false
      if (error) {
        root.actionError = error
        if (libraryContext && ["images.get","images.search"].indexOf(action)===-1)
          root.librariesNeedsRefresh=true
        return
      }
      if (callback) callback(result)
      else root.actionData = result
    })
  }

  function beginItemAction(item, action) {
    closeItemAction()
    root.actionItem = item
    root.actionMode = action
    root.notice = ""
    if (action === "link") {
      actionRequest("link", {}, function(result) {
        Quickshell.clipboardText = result.url
        root.notice = qsTr("Jellyfin link copied. Opening it requires access to this server.")
        closeItemAction()
      })
    } else if (["collection", "playlist"].indexOf(action) !== -1) actionRequest(action + ".list", {})
    else if (["metadata", "images", "subtitles"].indexOf(action) !== -1) actionRequest(action + ".get", {})
    else if (action === "info") actionRequest("info", {})
  }

  function editLibraryImages(library, expected) {
    if (!root.librariesOpen || root.librariesBusy || root.librariesNeedsRefresh
      || root.account.administrator!==true || !library || !library.id || library.identityPending) return
    closeItemAction()
    root.actionLibraryContext={id:library.id,expected:expected,server:root.server,user:root.userId}
    root.actionItem={id:library.id,name:library.name}
    root.actionMode="images"
    actionRequest("images.get",{})
  }

  function actionSaved(message, keepOpen) {
    root._recentPages=[]
    root.notice = message || "Changes saved."
    var id = root.actionItem ? root.actionItem.id : ""
    if (root.actionLibraryContext) {
      loadLibraries(id)
      if (!keepOpen) closeItemAction()
      root.refresh(true)
      return
    }
    if (root.detail && root.detail.id === id) {
      var generation = root._detailGeneration
      call("details", detailsParams(id), function(result, error) {
        if (!error && generation === root._detailGeneration && root.detail && root.detail.id === id) {
          root.detail = result
          if (root.actionMode === "subtitles") root.selectedSubtitle = result.selectedSubtitle ?? -1
        }
      })
    }
    if (!keepOpen) closeItemAction()
    refresh(true)
  }

  function loadSubtitle(index, callback) {
    if (!root.playing) return
    call("subtitle", {itemId: root.playing.itemId, index: index}, callback)
  }

  property var playbackMarkers: []
  property var episodeNeighbors: null
  property string episodeNavigationError: ""
  property var interruptedPlayback: null

  function play(item, fromStart, options) {
    if (!item || root.backendActionPending) return
    closePreview()
    if (watchGroup.active && !(options && options.together)) return
    if (root.interruptedPlayback && (fromStart || item.id !== root.interruptedPlayback.item.id))
      root.interruptedPlayback = null
    var keepFullscreen=!!(options && options.keepFullscreen)
    root.cancelNextUp(keepFullscreen)
    root.transitioningNext=keepFullscreen
    if (item.isFolder && item.type !== "Season" && item.type !== "Series") { browse(item, false); return }
    root.lastError = ""
    if (root.playing) stop({keepFullscreen:keepFullscreen})
    var local = !!(options && options.offline)
    if(!local && (root.playbackSyncPending || root.playbackSyncError || root.playbackRecoveryCount>0)) {root._playAfterSync={item:item,fromStart:fromStart,options:options};return}
    var generation = ++root._playGeneration
    var navigation=root._nextUpGeneration,server=root.server,user=root.userId
    var quality=options&&options.quality || root.playbackQuality
    var params={itemId:item.id,title:item.title,fromStart:fromStart===true,quality:quality,confirmed:quality!=="direct"}
    if (options && options.together) params.together = true
    if (!params.together && !local && ["Series","Season"].indexOf(item.type)===-1) {
      var edition=options?.editionId || (root.detail?.id===item.id ? root.detail.editionId : "")
      if (edition) params.editionId=edition
    }
    if (options && (options.inheritVolume || options.expectedSeriesId)) params.inheritVolume = true
    if(options && options.subtitleIndex!==undefined)params.subtitleIndex=options.subtitleIndex
    // Let the backend select from the resolved episode rather than passing
    // the series or season page's empty selector as an explicit Off.
    else if(root.detail && root.detail.id===item.id && !root.detailLoading
            && item.type!=="Series" && item.type!=="Season" && !(options && options.expectedSeriesId))
      params.subtitleIndex=root.selectedSubtitle
    if(options && options.expectedSeriesId)params.expectedSeriesId=options.expectedSeriesId
    if(options){if(options.audioIndex!==undefined)params.audioIndex=options.audioIndex;if(options.startPaused!==undefined)params.startPaused=options.startPaused;if(options.startVolume!==undefined)params.startVolume=options.startVolume}
    if (local) params = {action:"play",itemId:item.id,fromStart:fromStart===true}
    // Start the video surface while Jellyfin verifies access and resume data.
    root.advancedOpening = !!options?.advanced
    call(local ? "offline" : "play", params, function (result, error) {
      if (generation === root._playGeneration && (error || navigation!==root._nextUpGeneration))
        root.advancedOpening = false
      if (generation !== root._playGeneration || navigation!==root._nextUpGeneration || server!==root.server || user!==root.userId) return
      if (error) {
        root.lastError = error
        root.transitioningNext=false
        if (params.together) watchGroup.fail(error)
        if (local) offlineStore.message = error
        return
      }
      if (params.together) {
        result.together = true
        result.startPaused = true
        result.positionMs = options.positionMs
      }
      root.interruptedPlayback = null
      // Jellyfin can discard early progress under its resume policy. Only the
      // explicit interrupted Resume can use the local sample, and a server
      // resume position always takes precedence.
      if (options && options.interruptedPosition > 0 && !result.offline
          && result.positionMs === 0 && (!result.durationMs || options.interruptedPosition < result.durationMs))
        result.positionMs = options.interruptedPosition
      if(options && options.startMuted!==undefined)result.startMuted=options.startMuted===true
      result.advanced = !!(options && options.advanced && result.playMethod === "DirectPlay")
      root._playbackSample = null
      root.playbackMarkers = []
      root.episodeNeighbors = null
      root.episodeNavigationError = ""
      root.playing = result
      root.advancedOpening = false
      root.transitioningNext=false
      if (result.offline) return
      if (result.durationMs > 0) {
        call("playbackSegments", {playSessionId: result.playSessionId}, function(markers, markerError) {
          if (!markerError && root.playing && root.playing.playSessionId === result.playSessionId
              && root.server === server && root.userId === user)
            root.playbackMarkers = markers.markers || []
        })
      }
      if (result.type === "Episode" && result.seriesId) {
        call("episodeNeighbors", {playSessionId: result.playSessionId}, function(neighbors, neighborError) {
          if (!root.playing || root.playing.playSessionId !== result.playSessionId
              || root.server !== server || root.userId !== user) return
          if (neighborError) root.episodeNavigationError = qsTr("Could not load neighboring episodes.")
          else root.episodeNeighbors = neighbors
        })
      }
    })
  }

  function playNeighbor(direction, sample) {
    var session = root.playing
    if (!session || !sample || sample.playSessionId !== session.playSessionId || !session.seriesId
        || !root.windowOpen || !root.configured || root.transitioningNext || root.playbackSyncPending
        || root.playbackSyncError || root.playbackRecoveryCount > 0) return
    var item = root.episodeNeighbors && root.episodeNeighbors[direction]
    if (!item) return
    root.transitionMessage = direction === "previous" ? qsTr("Opening the previous episode…") : qsTr("Opening the next episode…")
    root.play(item, false, {
      expectedSeriesId: session.seriesId,
      keepFullscreen: true,
      quality: session.autoQuality ? "auto" : session.quality || "direct",
      startVolume: typeof sample.restoreVolume === "number" ? sample.restoreVolume : sample.volume,
      startMuted: sample.userMuted === true
    })
  }

  function prepareNextUp(session,sample) {
    if(!session || session.type!=="Episode" || !session.seriesId || !root.windowOpen || !root.configured || root._nextUpDismissedSession===session.playSessionId)return
    if(root._nextUpContext && root._nextUpContext.playSessionId===session.playSessionId)return
    var audioState=sample && sample.playSessionId===session.playSessionId?sample:root._playbackSample && root._playbackSample.playSessionId===session.playSessionId?root._playbackSample:null
    root._nextUpGeneration++;root.nextUpOpen=true;root.nextUpBusy=false;root.nextUpItem=null;root.nextUpError=""
    root._nextUpContext={itemId:session.itemId,playSessionId:session.playSessionId,server:root.server,user:root.userId,quality:session.autoQuality ? "auto" : session.quality || "direct",startVolume:audioState?(typeof audioState.restoreVolume==="number"?audioState.restoreVolume:audioState.volume):undefined,startMuted:!!(audioState && audioState.userMuted===true)}
    root.nextUpCountdown=root.clientSettings.autoplayNext===true?15:-1
    root._nextUpDeadline=root.nextUpCountdown>=0?Date.now()+15000:0
    root.loadNextUp()
  }
  function cancelNextUp(keepFullscreen,suppress) {
    if(suppress!==false && root._nextUpContext)root._nextUpDismissedSession=root._nextUpContext.playSessionId
    if(root.transitioningNext && !keepFullscreen){root._playGeneration++;root._playAfterSync=null;var server=root.server,user=root.userId;call("stop",{},function(result,error){if(error&&root.server===server&&root.userId===user)root.playbackSyncError=error})}
    root._nextUpGeneration++;root._nextUpContext=null;root.nextUpOpen=false;root.nextUpBusy=false;root.nextUpItem=null;root.nextUpError="";root.nextUpCountdown=-1
    if(!keepFullscreen)root.transitioningNext=false
  }
  function loadNextUp() {
    var context=root._nextUpContext
    if(!context || root.nextUpBusy || root.nextUpItem || root.nextUpError || root.playbackSyncPending || root.playbackSyncError || root.playbackRecoveryCount>0)return
    if(!root.windowOpen || !root.configured || context.server!==root.server || context.user!==root.userId){root.cancelNextUp();return}
    var generation=root._nextUpGeneration
    root.nextUpBusy=true
    call("nextup",{itemId:context.itemId},function(result,error){
      if(generation!==root._nextUpGeneration || !root.nextUpOpen || !root.windowOpen || !root.configured || context.server!==root.server || context.user!==root.userId)return
      root.nextUpBusy=false
      if(error){root.nextUpError=error;return}
      root.nextUpItem=result.next || null
      if(!root.nextUpItem){root.nextUpError=qsTr("No next episode is available.");root.nextUpCountdown=-1;return}
    })
  }
  function playNext() {
    if(!root.nextUpOpen || !root.nextUpItem || root.playbackSyncPending || root.playbackSyncError || root.playbackRecoveryCount>0 || !root.windowOpen || !root.configured)return
    var item=root.nextUpItem,context=root._nextUpContext,quality=context.quality || "direct"
    root.transitionMessage=qsTr("Opening the next episode…");root.transitioningNext=true
    root.play(item,false,{keepFullscreen:true,quality:quality,inheritVolume:true,startVolume:context.startVolume,startMuted:context.startMuted})
  }
  Timer {
    objectName:"finarchyNextUpTimer"
    interval:1000;repeat:true;running:root.nextUpOpen
    onTriggered:{
      if(!root.windowOpen || !root.configured || !root._nextUpContext || root._nextUpContext.server!==root.server || root._nextUpContext.user!==root.userId){root.cancelNextUp();return}
      root.loadNextUp()
      if(root.nextUpCountdown>=0 && root.clientSettings.autoplayNext===true && !root.playbackSyncPending && !root.playbackSyncError && root.playbackRecoveryCount===0){
        root.nextUpCountdown=Math.max(0,Math.ceil((root._nextUpDeadline-Date.now())/1000))
        // Never skip the current episode automatically, including while paused
        // or buffering. Manual Play next is an explicit early transition.
        if(root.nextUpCountdown===0 && !root.playing)root.playNext()
      }
    }
  }
  function applyPlaybackSync(sync) {
    if (sync.version === undefined || sync.version < root._syncVersion) return
    root._syncVersion = sync.version
    if(sync.finished && sync.playSessionId === root._awaitingStopId) root._awaitingStopId=""
    root.playbackSyncPending = Number(sync.pending || 0) > 0 || root._awaitingStopId !== ""
    root.playbackRecoveryCount = Number(sync.recovery || 0)
    if (sync.state === "error") root.playbackSyncError = String(sync.error || "Watch progress could not be synced.")
    else if (sync.state === "saved" || (!root.playbackSyncPending && !root.playbackRecoveryCount)) root.playbackSyncError = ""
  }

  function maybePlayAfterSync() {
    if (!root.playbackSyncPending && root._playAfterSync && root.windowOpen && root.configured) {
      if(root.playbackSyncError || root.playbackRecoveryCount>0)return
      var next=root._playAfterSync;root._playAfterSync=null;root.play(next.item,next.fromStart,next.options)
    }
  }

  function recoverPlayback(action) {
    var user=root.userId,server=root.server
    call("playback", {action:action,confirmed:true}, function(result,error) {
      if(!root.configured || root.userId!==user || root.server!==server) return
      if(error) {root.playbackSyncError=error;return}
      if(action==="discard" && !result.pending) root._awaitingStopId=""
      root.applyPlaybackSync(result)
      maybePlayAfterSync()
    })
  }

  function updatePlayback(sample) {
    if(root.playing && sample.playSessionId === root.playing.playSessionId) {
      root._playbackSample = sample
      if(root._nextUpContext && root._nextUpContext.playSessionId===sample.playSessionId) {
        root._nextUpContext.startVolume=typeof sample.restoreVolume==="number"?sample.restoreVolume:sample.volume
        root._nextUpContext.startMuted=sample.userMuted===true
      }
    }
  }

  function serverPlaybackSample(sample) {
    var result=Object.assign({},sample)
    delete result.userMuted
    delete result.restoreVolume
    return result
  }

  function reportPlayback(action, sample) {
    updatePlayback(sample)
    var id = sample.playSessionId
    var params=Object.assign(serverPlaybackSample(sample),{action:action})
    call("playback",params,function(result,error) {
      if(error && root.playing && root.playing.playSessionId === id) {
        if (root.playing.offline) root.notice = error
        else root.playbackSyncError=error
      }
    })
  }

  function refreshPlaybackData(itemId) {
    if(!root.configured) return
    root._recentPages=[]
    if(root._inFlightHome===root._homeGeneration)root.refresh(true)
    else root.refreshPriority()
    var matches=function(item){return item && item.id===itemId}
    var contains=function(item){return matches(item) || (item?.children || []).some(matches)}
    if(contains(root.detail) || root.detailHistory.some(contains) || root.sections.some(s=>(s.items || []).some(matches))
        || root.searchItems.some(matches) || ["favorites","recommended","because","unwatched","released","rediscover"].some(k=>(root.homeSuggestions[k] || []).some(matches))) {
      var generation=root._detailGeneration, scope=root.browsingScope, seq=root._priorityGeneration
      call("details",detailsParams(itemId),function(result,error) {
        if(error || !result || result.id!==itemId || scope!==root.browsingScope || seq!==root._priorityGeneration)return
        function patch(item){
          if(matches(item))return Object.assign({},item,{played:result.played,progress:result.progress,
            positionTicks:result.positionTicks,minutesLeft:result.minutesLeft})
          if((item?.children || []).some(matches))return Object.assign({},item,{children:item.children.map(patch)})
          return item
        }
        if(generation===root._detailGeneration && matches(root.detail))root.detail=result
        else if(root.detail)root.detail=patch(root.detail)
        root.detailHistory=root.detailHistory.map(patch)
        if(root.searchItems.some(matches))root.searchItems=root.searchItems.map(patch)
        if(root.sections.some(s=>(s.items || []).some(matches)))root.sections=root.sections.map(s=>
          (s.items || []).some(matches) ? Object.assign({},s,{items:s.items.map(patch)}) : s)
        var suggestions=Object.assign({},root.homeSuggestions)
        for(var key of ["favorites","recommended","because","unwatched","released","rediscover"])
          if((suggestions[key] || []).some(matches))suggestions[key]=suggestions[key].map(patch)
            .filter(i=>key==="rediscover" ? !matches(i) : key==="favorites" || key==="released" || !i.played)
        root.homeSuggestions=suggestions
      })
    }
    if(root.libraryPath.length>0) {
      root.loadLibrary(root.libraryStart,false)
    }
  }

  function changePlaybackOptions(quality,audioIndex,sample){
    if(!root.playing || !sample || sample.playSessionId!==root.playing.playSessionId)return
    var item={id:root.playing.itemId,title:root.playing.title};root.playbackQuality=quality
    root._playbackSample=sample
    var options={keepFullscreen:true,quality:quality,audioIndex:audioIndex,startPaused:sample.paused,startVolume:typeof sample.restoreVolume==="number"?sample.restoreVolume:sample.volume,startMuted:sample.userMuted===true,subtitleIndex:sample.subtitleIndex}
    options.editionId=root.playing.editionId
    root.stop({keepFullscreen:true})
    root.transitionMessage=qsTr("Applying playback quality…")
    root.play(item,false,options)
  }

  function failDirectPlayback(sample) {
    var session = root.playing
    if (!session || !sample || sample.playSessionId !== session.playSessionId) return
    root.stop(Object.assign({}, sample, {failed: true}))
    root.interruptedPlayback = {
      item: {id: session.itemId, title: session.title},
      options: {editionId:session.editionId,quality: session.autoQuality ? "auto" : session.quality || "direct", subtitleIndex: sample.subtitleIndex, audioIndex: sample.audioIndex,
        startMuted: sample.userMuted, startVolume: sample.restoreVolume, interruptedPosition: sample.positionMs}
    }
  }

  function resumeInterruptedPlayback() {
    var interrupted = root.interruptedPlayback
    if (!interrupted || !root.configured || root.playing || root.playbackSyncPending
        || root.playbackSyncError || root.playbackRecoveryCount > 0) return
    root.play(interrupted.item, false, interrupted.options)
  }

  function stop(options) {
    root.flushVolume()
    root.advancedOpening = false
    if (watchGroup.active) watchGroup.leave()
    var ended=root.playing && !root.playing.together && options && options.ended===true && options.failed!==true && root.playing.type==="Episode" && root.playing.seriesId
    var endedItem=root.playing
    // Capture before Next Up/transition flags replace and destroy the Player.
    root.playbackStopping()
    var dismissed=ended && root._nextUpDismissedSession===endedItem.playSessionId
    var preserve=ended && root.nextUpOpen && root._nextUpContext && root._nextUpContext.playSessionId===endedItem.playSessionId
    if(!preserve)root.cancelNextUp(options&&options.keepFullscreen===true,false)
    if(options&&options.keepFullscreen===true)root.transitioningNext=true
    root._playGeneration += 1
    root._playAfterSync = null
    var args=Object.assign({},root._playbackSample || {},options || {})
    if(root.playing && root.playing.playSessionId) args.playSessionId=root.playing.playSessionId
    var nextUpSample=Object.assign({},args)
    args=serverPlaybackSample(args)
    if(endedItem&&!endedItem.offline&&((endedItem.reportProgress!==false&&root._playbackSample)||endedItem.playMethod==="Transcode")){root._awaitingStopId=args.playSessionId;root.playbackSyncPending=true}
    root.playing = null
    root._playbackSample = null
    root.episodeNeighbors = null
    root.episodeNavigationError = ""
    if(ended && !dismissed)root.prepareNextUp(endedItem,nextUpSample)
    var server=root.server,user=root.userId
    call("stop", args, function(result,error) {
      if(root.server!==server||root.userId!==user)return
      if (endedItem && endedItem.offline) {
        if (error) root.notice = error
        offlineStore.refresh(true)
      } else if(error)root.playbackSyncError=error
      else root.loadNextUp()
    })
  }

  // ------------------------------------------------------------- process

  function startBackend() {
    if (!backendEnabled || backend.running || backendActionPending) return
    root.backendStopped = false
    root._startupError = ""
    root.lastError = ""
    root._backendWanted = false
    Qt.callLater(function() {
      if (!root.backendStopped && !root.backendActionPending) root._backendWanted = true
    })
  }

  function finishBackendAction(error) {
    var callback = root._backendActionCallback
    root._backendActionCallback = null
    root._backendAction = ""
    root._shutdownSent = false
    if (callback) callback(error)
  }

  function requestBackendAction(action, callback) {
    if ((action !== "restart" && action !== "exit") || root.backendActionPending) return
    if (offlineStore.queueBusy) {
      if (callback) callback(qsTr("Finish or cancel queued downloads before quitting or restarting."))
      return
    }
    if (!backend.running) {
      if (action === "restart") startBackend()
      else { root.backendStopped = true; root._backendWanted = false }
      if (callback) callback("")
      return
    }
    root._backendActionCallback = callback
    root._backendAction = action
    // Before the first status reply no player, download, or editor could
    // have started. An unresponsive startup cannot process a shutdown RPC.
    if (!root.ready && backend.processId) {
      root._shutdownSent = true
      backend.signal(15)
      return
    }
    sendBackendShutdown()
  }

  function sendBackendShutdown() {
    if (!root.backendActionPending || root._shutdownSent
        || (root.playbackSyncPending && !root.playbackSyncError)) return
    root._shutdownSent = true
    call("shutdown", {}, function(result, error) {
      if (error) root.finishBackendAction(error)
    })
  }

  onPlaybackSyncPendingChanged: Qt.callLater(root.sendBackendShutdown)
  onPlaybackSyncErrorChanged: Qt.callLater(root.sendBackendShutdown)
  Timer {
    running: root.backendActionPending && !root._shutdownSent
    interval: 20000
    onTriggered: root.finishBackendAction(qsTr("Finarchy is still saving playback progress. Try again when it finishes."))
  }

  Process {
    id: backend
    command: [root.executable]
    running: root.backendEnabled && root._backendWanted
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function (line) { root.handleLine(line) }
    }
    stderr: SplitParser {
      onRead: function (line) { console.warn("finarchy:", line) }
    }
    onStarted: {
      root.call("status", {}, function (result, error) {
        if (error) { root.lastError = error; return }
        root.applyStatus(result)
        if(root.windowOpen)root.refresh()
      })
    }
    onExited: function(exitCode, exitStatus) {
      var action = root._backendAction
      root._backendWanted = false
      root._pending = ({})
      root._serverGeneration+=1;root.serverBusy=false;root.serverSwitching=false
      root.closeProfile()
      root.clearAccount()
      root.loading = false
      root.configured = false
      root.ready = false
      if (action === "") {
        root._startupError = qsTr("The Finarchy backend stopped. See the README for installation help.")
        root.lastError = root._startupError
        return
      }
      root.backendStopped = action === "exit"
      root.finishBackendAction("")
      if (action === "restart") root.startBackend()
    }
  }

  Component.onCompleted: applySettings(shell && shell.settings ? shell.settings : null)
}
