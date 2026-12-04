import QtQuick
import Quickshell
import qs.Commons as Shell
import "ui" as Finarchy
import "ui/theme" as Theme
import "ui/theme/Contrast.js" as Contrast

ShellRoot {
    id: test
    property int stage: 0
    property var editedPermission: null
    property int index: 0
    property int failures: 0
    property int checks: 0
    property var cases: [
        {name:"Afterburn",background:"#0c0d0b",foreground:"#e8e4dc",muted:"#2b2a28",accent:"#f59145"},
        {name:"dark fallback",background:"#101315",foreground:"#cacccc",muted:"#707880",accent:"#cacccc"},
        {name:"light",background:"#ffffff",foreground:"#181818",muted:"#eeeeee",accent:"#2458a0"},
        {name:"light warm",background:"#f4eee0",foreground:"#34302a",muted:"#dad3c5",accent:"#a33b22"},
        {name:"already readable",background:"#101010",foreground:"#ffffff",muted:"#aaaaaa",accent:"#88aaff"},
        {name:"bad foreground fallback",background:"#101010",foreground:"#151515",muted:"#121212",accent:"#88aaff"},
        {name:"middle grey",background:"#777777",foreground:"#777777",muted:"#777777",accent:"#ffcc88"}
    ]
    function verify(ok,label){checks++;console.log((ok?"THEME_OK: ":"THEME_FAIL: ")+label);if(!ok)failures++}
    function apply(c){Shell.Color.loadColors('background="'+c.background+'"\nforeground="'+c.foreground+'"\nmuted="'+c.muted+'"\naccent="'+c.accent+'"');Shell.Color.loadShell("")}
    function find(item,predicate){if(!item)return null;if(predicate(item))return item;for(var c of item.children||[]){var r=find(c,predicate);if(r)return r}return null}
    function named(item,name){return find(item,x=>x.objectName===name)}
    function captureSettings(name,nextStage){
        settingsPreview.grabToImage(function(result){
            test.verify(result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/"+name+".png"),name+" captured")
            test.stage=nextStage
        })
    }
    QtObject {
        id: inbox
        property int inboxUnread: 1
        property bool inboxBusy: false
        property string inboxError: ""
        property bool inboxTruncated: false
        property var inboxItems: [{title:"Unread movie",type:"Movie",read:false},{title:"Read movie",type:"Movie",read:true}]
        function inboxRequest(action){
            if(action==="readAll"){
                inboxItems=inboxItems.map(item=>Object.assign({},item,{read:true}))
                inboxUnread=0
            }
        }
    }
    QtObject {
        id: dashboardService
        property var account: ({administrator:true})
        property string accountError: ""
        property bool dashboardBusy: false
        property string dashboardError: ""
        property bool dashboardScanBusy: false
        property bool dashboardScanRequestPending: false
        property bool dashboardScanStatusBusy: false
        property string dashboardScanStatusError: ""
        property string dashboardScanError: ""
        property string dashboardScanNotice: ""
        property var dashboardScanStatus: ({available:true,state:"Idle",progress:null})
        property var dashboardData: ({
            server:{name:"Example Media",version:"12.4.0",operatingSystem:"Linux",architecture:"x64"},
            sessionTotal:8,
            sessions:Array.from({length:8},(_,i)=>({device:["Living room TV","Omarchy desktop","Chrome browser"][i%3],
                client:["Jellyfin TV","Finarchy","Jellyfin Web"][i%3],clientVersion:"12.4",user:i%2?"Alex":"Sam",
                playing:i%3!==2,paused:i%3===1,title:i===0?"The Final Clue":"Example film",
                series:i===0?"Mystery Hour":"",season:i===0?1:null,episode:i===0?3:null,
                positionMs:i===0?893000:null,durationMs:i===0?1278000:null,
                artwork:i===0?["file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/avatar.png"]:[],
                lastActivity:"2026-11-25T09:10:00Z"})),
            activity:[{name:"Alex signed in from the desktop",date:"2026-11-25 09:10",severity:"Info"},
                {name:"Sam started playing Example film",date:"2026-11-25 09:04",severity:"Info"},
                {name:"Library scan completed",date:"2026-11-25 08:45",severity:"Info"}]
        })
    }
    QtObject {
        id: taskService
        property var tasksData: null
        property bool tasksBusy: false
        property bool tasksSaving: false
        property bool tasksNeedsRefresh: false
        property string tasksError: ""
        property string tasksNotice: ""
        property var tasksList: [
            {id:"update",name:"Update plugins",category:"Application",state:"Idle",lastResult:result(17,25)},
            {id:"audio",name:"Audio normalization",category:"Library",state:"Idle",lastResult:result(26,15)},
            {id:"subtitles",name:"Download missing subtitles",category:"Library",state:"Idle",lastResult:result(25,60)},
            {id:"chapter",name:"Extract chapter images",category:"Library",state:"Idle"},
            {id:"trickplay",name:"Generate trickplay images",category:"Library",state:"Running",progress:42,lastResult:result(6,120)},
            {id:"guide",name:"Refresh guide",category:"Live TV",state:"Idle",lastResult:result(20,22)},
            {id:"clean",name:"Clean cache directory",category:"Maintenance",state:"Idle",lastResult:result(6,1)}
        ]
        function result(hours,seconds){
            var end=Date.now()-hours*3600000-60000
            return {status:"Completed",endUtc:new Date(end).toISOString(),startUtc:new Date(end-seconds*1000).toISOString()}
        }
    }
    QtObject {
        id: librariesService
        property bool librariesBusy: false
        property bool librariesSaving: false
        property bool librariesNeedsRefresh: false
        property string librariesError: ""
        property string librariesNotice: ""
        property var libraryAdminData: null
        property var librariesList: [
            {id:"classics",name:"Cinema Classics",type:"movies",paths:["/sample/movies"],status:"Idle"},
            {id:"series",name:"Mystery Series",type:"tvshows",paths:["/sample/shows"]},
            {id:"docs",name:"Documentaries",type:"movies",paths:["/sample/docs"]},
            {id:"family",name:"Family Movies",type:"movies",paths:["/sample/family"]}
        ]
        property var libraryCoverCache: {
            var base="file://"+Quickshell.env("FINARCHY_TEST_DIR")
            return {classics:base+"/poster.png",series:base+"/avatar.png",docs:base+"/poster.png"}
        }
    }
    QtObject {
        id: permissionsService
        property bool profileBusy: false
        property string profileError: ""
        property var profileData: ({
            canEditPolicy:true,
            policy:{IsAdministrator:true,EnableMediaPlayback:true,SyncPlayAccess:"JoinGroups",BlockedTags:[],
                EnableContentDownloading:false,MaxActiveSessions:2},
            policyFields:[{key:"IsAdministrator",kind:"boolean",locked:true},{key:"EnableMediaPlayback",kind:"boolean"},
                {key:"SyncPlayAccess",kind:"enum",choices:["CreateAndJoinGroups","JoinGroups","None"]},
                {key:"BlockedTags",kind:"list"},{key:"EnableContentDownloading",kind:"boolean"},
                {key:"MaxActiveSessions",kind:"integer",minimum:0}]
        })
    }
    QtObject {
        id: recovery
        property bool configured: true
        property bool playing: false
        property string playbackSyncError: ""
        property bool playbackSyncPending: false
        property int playbackRecoveryCount: 1
        function recoverPlayback(action){test.verify(false,"theme preview must not recover real progress")}
    }
    FloatingWindow {
        id: window
        title:"Finarchy theme check — generated content only"
        visible:true
        implicitWidth:1320;implicitHeight:820
        color:Theme.Color.background
        Rectangle {
            anchors.fill:parent;color:Theme.Color.background
            Column {
                visible:test.stage<7
                anchors{left:parent.left;right:parent.right;top:parent.top;margins:24}
                spacing:20
                Finarchy.DetailText{text:"Finarchy · Afterburn contrast preview";font.pixelSize:24}
                Finarchy.DetailText{text:"Years, episode details and descriptions remain readable.";color:Theme.Color.muted}
                Finarchy.SubtitleSelector{id:selector;tracks:[{index:2,label:"English"},{index:5,label:"Greek"}];width:300}
            }
            Finarchy.Notifications{id:popup;service:inbox;x:220;y:140;width:440;height:380}
            Finarchy.PlaybackSync{id:warning;service:recovery;anchors.centerIn:parent;width:Math.min(600,parent.width-48);visible:test.stage<2}
            Rectangle {
                id:settingsPreview
                visible:test.stage>=7
                width:test.stage===12||test.stage===13?520:test.stage===23||test.stage===24||test.stage===28||test.stage===29?410:parent.width
                height:test.stage>=14?Math.max(940,parent.height):parent.height
                color:Theme.Color.background
                Rectangle {
                    id:side
                    width:settingsPreview.width>=1000?230:0;height:parent.height;clip:true
                    visible:width>0;color:Theme.Color.settings.sidebar
                    Finarchy.SettingsNavigation {
                        x:14;y:14;width:parent.width-28
                        service:dashboardService;selectedPage:test.stage>=26?"libraries":test.stage>=20?"profile":test.stage>=14?"tasks":"dashboard"
                        selectedTab:2
                    }
                }
                Finarchy.Dashboard {
                    id:dashboard
                    visible:test.stage<14
                    service:dashboardService
                    showBack:!side.visible
                    anchors {left:side.right;top:parent.top;right:parent.right;bottom:parent.bottom;margins:22}
                }
                Loader {
                    id:taskPreview
                    active:test.stage>=14&&test.stage<20
                    anchors {left:side.right;top:parent.top;right:parent.right;bottom:parent.bottom;margins:22}
                    sourceComponent:Finarchy.Tasks{service:taskService}
                }
                Loader {
                    id:policyPreview
                    active:test.stage>=20&&test.stage<26
                    anchors {left:side.right;top:parent.top;right:parent.right;bottom:parent.bottom;margins:22}
                    sourceComponent:Column {
                        spacing:18
                        Finarchy.SettingsHeading {
                            width:parent.width
                            category:"YOUR ACCOUNT"
                            title:"Access & permissions"
                            description:"Review your access and protected account permissions."
                        }
                        Finarchy.ProfilePolicy {
                            objectName:"testPermissions"
                            width:parent.width; service:permissionsService; page:test
                        }
                    }
                }
                Loader {
                    id:libraryPreview
                    active:test.stage>=26
                    anchors {left:side.right;top:parent.top;right:parent.right;bottom:parent.bottom;margins:22}
                    sourceComponent:Finarchy.Libraries{service:librariesService}
                }
            }
        }
    }
    Timer {
        interval:100;running:true;repeat:true
        onTriggered:{
            if(test.stage===0){test.apply(test.cases[test.index]);test.stage=1;return}
            if(test.stage===1){
                var c=test.cases[test.index],bg=Theme.Color.background
                var best=Math.max(Contrast.ratio(Qt.rgba(0,0,0,1),bg),Contrast.ratio(Qt.rgba(1,1,1,1),bg))
                test.verify(Contrast.ratio(Theme.Color.muted,bg)>=Math.min(5,best)-0.01,c.name+" secondary text contrast")
                var settings=Theme.Color.settings
                test.verify(Contrast.ratio(settings.text,settings.surface)>=4.49
                    && Contrast.ratio(settings.subtle,settings.surface)>=4.49
                    && Contrast.ratio(settings.highlight,settings.surface)>=4.49
                    && Contrast.ratio(settings.sidebarText,settings.sidebar)>=4.49
                    && Contrast.ratio(settings.selectedText,settings.selected)>=4.49,c.name+" settings panel and navigation contrast")
                test.verify(Qt.colorEqual(Theme.Color.background,c.background)&&Qt.colorEqual(Theme.Color.foreground,c.foreground)&&Qt.colorEqual(Theme.Color.accent,c.accent),c.name+" preserves primary theme colours")
                if(c.name==="already readable")test.verify(Qt.colorEqual(Theme.Color.muted,c.muted),"already-readable muted colour is unchanged")
                test.verify(Qt.colorEqual(selector.palette.text,Theme.Color.foreground)&&Qt.colorEqual(selector.palette.base,bg),c.name+" native control palette follows theme")
                var warningText=test.find(warning,x=>x.objectName==="finarchyProgressWarningMessage")
                var warningTitle=test.find(warning,x=>x.objectName==="finarchyProgressWarningTitle")
                var warningBest=Math.max(Contrast.ratio(Qt.rgba(0,0,0,1),warning.color),Contrast.ratio(Qt.rgba(1,1,1,1),warning.color))
                test.verify(warning.color.a===1&&!Qt.colorEqual(warning.color,bg)&&Qt.colorEqual(warning.border.color,Theme.Color.accent),c.name+" recovery surface is opaque, distinct and theme-accented")
                test.verify(Contrast.ratio(warningText.color,warning.color)>=Math.min(5,warningBest)-0.01&&Contrast.ratio(warningTitle.color,warning.color)>=Math.min(5,warningBest)-0.01,c.name+" recovery heading and message contrast")
                recovery.playbackSyncError="Synthetic save failure"
                test.verify(Contrast.ratio(warningText.color,warning.color)>=Math.min(5,warningBest)-0.01,c.name+" recovery error contrast")
                recovery.playing=true
                test.verify(!test.find(warning,x=>x.objectName==="finarchyRecoveryRetry").enabled&&!test.find(warning,x=>x.objectName==="finarchyRecoveryDiscard").enabled,c.name+" recovery actions stay disabled during playback")
                recovery.playing=false;recovery.playbackSyncError=""
                test.index++
                if(test.index<test.cases.length){test.stage=0;return}
                test.apply(test.cases[0]);test.stage=2;return
            }
            if(test.stage===2){popup.open();test.stage=3;return}
            if(test.stage===3){
                test.verify(test.find(popup.contentItem,x=>x.objectName==="finarchyInboxHeading").text==="What's new","notification heading is What's new")
                test.verify(!test.find(popup.contentItem,x=>typeof x.text==="string"&&x.text.indexOf("Checks every two minutes")>=0),"notification explanatory subtitle is removed")
                test.verify(Qt.colorEqual(popup.palette.buttonText,Theme.Color.foreground),"notification controls use readable theme text")
                test.verify(Contrast.ratio(Theme.Color.muted,Qt.tint(Theme.Color.background,Qt.alpha(Theme.Color.foreground,0.035)))>=4.5,"Afterburn secondary text stays readable on tinted cards")
                test.verify(Contrast.ratio(Shell.Color.muted,Shell.Color.background)<2,"original Afterburn muted token remains untouched")
                test.verify(Contrast.ratio(Contrast.readable(Qt.rgba(1,1,1,0.1),Theme.Color.foreground,Theme.Color.background,5),Theme.Color.background)>=4.99,"alpha is composited before checking text contrast")
                test.stage=4
                popup.contentItem.parent.grabToImage(function(result){test.verify(result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/notifications.png"),"theme notification preview captured");test.stage=5})
                return
            }
            if(test.stage===5){
                test.verify(!!test.find(popup.contentItem,x=>x.text==="● Unread movie")&&!test.find(popup.contentItem,x=>x.text==="Read movie"||x.text==="● Read movie"),"only unread notification rows are rendered")
                test.find(popup.contentItem,x=>x.text==="Mark all read").clicked()
                test.stage=6
                return
            }
            if(test.stage===6){
                test.verify(!test.find(popup.contentItem,x=>x.text==="● Unread movie")&&test.find(popup.contentItem,x=>x.text==="No unread notifications.").visible,"marking all read empties the open popup and shows the unread empty state")
                popup.close()
                test.stage=7
                return
            }
            if(test.stage===7){
                var panels=test.named(dashboard,"dashboardPanels"), server=test.named(dashboard,"dashboardServerPanel"), activity=test.named(dashboard,"dashboardActivityPanel")
                var nav=test.named(side,"settingsAdmin_dashboard"), sessions=test.named(dashboard,"dashboardShowSessions")
                var watching=test.find(dashboard,x=>x.objectName==="dashboardDeviceCard"&&x.session.device==="Living room TV")
                var paused=test.find(dashboard,x=>x.objectName==="dashboardDeviceCard"&&x.session.paused)
                var idle=test.find(dashboard,x=>x.objectName==="dashboardDeviceCard"&&!x.session.playing)
                if(!watching.artworkReady)return
                test.verify(panels.columns===2&&activity.x>0&&activity.y===0,"wide Dashboard places activity beside the server panels")
                var progress=test.named(watching,"dashboardDeviceProgress")
                test.verify(test.named(watching,"dashboardDeviceTitle").text==="S01E03 · The Final Clue"
                    &&test.named(watching,"dashboardDeviceUser").text==="Sam"
                    &&test.named(watching,"dashboardDeviceTime").text==="14:53 / 21:18"
                    &&progress.visible&&Math.abs(progress.value-893/1278)<0.001,"watching device shows artwork, viewer, episode and reported progress")
                test.verify(test.named(paused,"dashboardDeviceState").text==="Paused"&&!test.named(paused,"dashboardDeviceProgress").visible
                    &&test.named(idle,"dashboardDeviceState").text==="Not playing"&&!test.named(idle,"dashboardDeviceTitle").visible
                    &&!idle.artworkReady,"paused and idle devices omit unreported progress and idle cards omit titles and artwork")
                test.verify(nav.selected&&Qt.colorEqual(nav.background.color,Theme.Color.settings.selected)
                    && Qt.colorEqual(server.color,Theme.Color.settings.surface),"selected navigation and server card use live settings colors")
                test.verify(sessions.visible&&sessions.text==="Show all 8 sessions","the Dashboard defaults to a compact sessions preview")
                sessions.clicked()
                test.verify(dashboard.showAllSessions&&sessions.text==="Show fewer sessions","all sessions can be expanded without a server request")
                sessions.clicked()
                test.stage=8
                test.captureSettings("settings-afterburn",9)
                return
            }
            if(test.stage===9){test.apply(test.cases[2]);test.stage=10;return}
            if(test.stage===10){
                var panel=test.named(dashboard,"dashboardServerPanel")
                var scan=test.named(dashboard,"dashboardScanAll")
                test.verify(Qt.colorEqual(panel.color,Theme.Color.settings.surface)&&panel.color.r>0.8&&side.color.r>0.8,"open Dashboard and sidebar update in place for a light theme")
                test.verify(Contrast.ratio(scan.contentItem.color,scan.background.color)>=4.49,"light theme primary action label contrast ("+scan.contentItem.color+" on "+scan.background.color+")")
                test.stage=11
                test.captureSettings("settings-light",12)
                return
            }
            if(test.stage===12){
                var narrow=test.named(dashboard,"dashboardPanels"), below=test.named(dashboard,"dashboardActivityPanel")
                test.verify(narrow.columns===1&&below.x===0&&below.y>0&&below.width===narrow.width,"narrow Dashboard stacks full-width panels without overlap")
                test.stage=13
                test.captureSettings("settings-narrow",14)
                return
            }
            if(test.stage===14){test.apply(test.cases[0]);test.stage=15;return}
            if(test.stage===15){
                var task=test.named(taskPreview.item,"tasksEntry_trickplay")
                var line=test.named(task,"tasksRowLastRun")
                test.verify(task.visible&&line.text.indexOf("Last ran 6 hours ago")===0&&task.taskState==="Running · 42%","task rows render run history and reported progress together")
                test.verify(test.named(side,"settingsAdmin_tasks").selected,"scheduled tasks is selected in the preview sidebar")
                test.stage=16
                test.captureSettings("tasks-afterburn",17)
                return
            }
            if(test.stage===17){test.apply(test.cases[2]);test.stage=18;return}
            if(test.stage===18){
                var lightLine=test.named(taskPreview.item,"tasksRowLastRun")
                var ratio=Contrast.ratio(lightLine.color,Theme.Color.settings.surface)
                test.verify(String(lightLine.color)===String(Theme.Color.settings.subtle)&&ratio>=4.49,
                    "task run history follows light theme and remains readable")
                test.stage=19
                test.captureSettings("tasks-light",20)
                return
            }
            if(test.stage===20){test.apply(test.cases[0]);test.stage=21;return}
            if(test.stage===21){
                var grid=test.named(policyPreview.item,"finarchySettingsFieldGrid")
                var a=grid.itemAt(0),b=grid.itemAt(1), multiline=grid.itemAt(3)
                test.verify(grid.columns===2&&b.x>a.x&&a.y===b.y&&Math.abs(a.width-b.width)<=1&&!b.stacked,
                    "wide settings fit two equal cards with inline toggles")
                test.verify(multiline.x===a.x&&multiline.y>grid.itemAt(2).y&&multiline.width>b.width*2,
                    "multiline settings and the following row remain within the grid")
                test.editedPermission=test.named(b,"policyField_EnableMediaPlayback")
                test.editedPermission.checked=false
                test.stage=22
                test.captureSettings("permissions-wide",23)
                return
            }
            if(test.stage===23){
                var narrowGrid=test.named(policyPreview.item,"finarchySettingsFieldGrid")
                var first=narrowGrid.itemAt(0),second=narrowGrid.itemAt(1),wideField=narrowGrid.itemAt(3)
                var policy=test.named(policyPreview.item,"testPermissions")
                test.verify(narrowGrid.columns===1&&second.x===first.x&&second.y>=first.height&&Math.abs(wideField.width-first.width)<1
                    &&first.width<=policy.width,"narrow settings reflow to a single column without clipping")
                test.verify(test.named(second,"policyField_EnableMediaPlayback")===test.editedPermission
                    &&policy.dirty&&policy.changes().EnableMediaPlayback===false,"resizing preserves the live toggle and its unsaved edit")
                test.stage=24
                test.captureSettings("permissions-narrow",25)
                return
            }
            if(test.stage===25){
                var restored=test.named(policyPreview.item,"finarchySettingsFieldGrid")
                test.verify(restored.columns===2&&test.named(restored.itemAt(1),"policyField_EnableMediaPlayback")===test.editedPermission
                    &&!test.editedPermission.checked,"expanding again restores two columns without recreating the editor")
                test.stage=26
                return
            }
            if(test.stage===26){
                var tiles=test.named(libraryPreview.item,"finarchyAdminLibraryTiles")
                var classics=test.named(tiles,"librariesEntry_classics"),series=test.named(tiles,"librariesEntry_series")
                var cover=test.named(classics,"librariesImage_classics"),name=test.named(series,"librariesTileName")
                if(cover.children[0].status===Image.Loading)return
                test.verify(tiles.columns>=2&&series.x>classics.x&&series.y===classics.y
                    &&cover.height<cover.width&&cover.children[0].status===Image.Ready,"admin Libraries renders a multi-column grid of landscape artwork")
                test.verify(name.text==="Mystery Series"&&name.horizontalAlignment===Text.AlignHCenter
                    &&test.named(series,"librariesTileType").text==="Shows","poster captions center the name and human-readable media type")
                test.stage=27
                test.captureSettings("libraries-wide",28)
                return
            }
            if(test.stage===28){
                var compact=test.named(libraryPreview.item,"finarchyAdminLibraryTiles")
                var firstTile=test.named(compact,"librariesEntry_classics"),secondTile=test.named(compact,"librariesEntry_series")
                test.verify(compact.columns===1&&firstTile.x===secondTile.x&&secondTile.y>=firstTile.height
                    &&firstTile.width<=libraryPreview.width,"library tiles reflow without overflowing a narrow window")
                test.stage=29
                test.captureSettings("libraries-narrow",30)
                return
            }
            if(test.stage===30){
                console.log("THEME_DONE checks="+test.checks+" failures="+test.failures);Qt.exit(test.failures?1:0)
            }
        }
    }
}
