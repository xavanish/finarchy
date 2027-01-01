import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: harness
  property int phase: 0
  property int checks: 0
  property int failures: 0
  property double phaseAt: Date.now()
  property int pollsBeforeTimer: 0
  readonly property var appWindow: app && app.data.length ? app.data[0] : null
  readonly property var dashboard: find(appWindow ? appWindow.contentItem : null,"finarchyDashboard")
  property var statusCallback: null
  function verify(value,message) {
    checks++
    if(value)console.log("CHECK_OK: "+message)
    else {failures++;console.error("CHECK_FAILED: "+message)}
  }
  function find(item,name) {
    if(!item)return null
    if(item.objectName===name)return item
    for(var child of item.children || []) {
      var match=find(child,name)
      if(match)return match
    }
    return null
  }

  Finarchy.Service {
    id: service
    backendEnabled: false
    ready: true
    configured: true
    windowOpen: true
    server: "https://scan-test.example.invalid"
    userId: "synthetic-admin"
    account: ({administrator:true})
    property var calls: []
    property var scanStatus: ({available:true,state:"Idle",progress:null,
      lastResult:{status:"Completed",startUtc:"old-start",endUtc:"old-end",hasError:false}})
    property var postCallback: null
    property bool holdStatus: false
    property string statusError: ""
    function call(method,params,callback) {
      calls=calls.concat([{method:method,params:params}])
      if(method!=="dashboard") {callback(null,"unexpected method");return}
      if(params.action==="scanStatus") {
        if(holdStatus) {harness.statusCallback=callback;return}
        if(statusError) {callback(null,statusError);return}
        callback(scanStatus,"")
      } else if(params.action==="scanAll") {
        postCallback=callback
      } else {
        callback({server:{name:"Synthetic server",pendingRestart:true},sessionTotal:3,
          playback:{playing:1,paused:1,transcoding:1,directPlay:0,directStream:0,videoEncodes:1,ratedTranscodes:1,outputBitrate:4500000},
          sessions:[{playing:true,method:"Transcode",transcode:{videoDirect:false,audioDirect:true,
            width:1920,height:1080,bitrate:4500000,reasons:["subtitles","bitrate"]}},
            {playing:true,paused:true,method:"Transcode"},{playing:false}],
          activity:[{severity:"Warning"},{severity:"Info"},{severity:"Error"}]},"")
      }
    }
  }

  Finarchy.App { id:app; service:service; opened:true }

  Component.onCompleted: service.openDashboard()

  Timer {
    interval: 50
    repeat: true
    running: true
    onTriggered: {
      try {
        if(harness.phase===0) {
          if(!service.dashboardOpen || !service.dashboardData || !service.dashboardScanStatus)return
          const before=service.calls.length
          harness.verify(service.dashboardData.receivedAt>0 &&
            harness.find(dashboard,"dashboardTranscodeRate").text.includes("4.50 Mb/s") &&
            harness.find(dashboard,"dashboardRestartAdvice").text.includes("paused"),"snapshot reports bitrate and warns before maintenance")
          const details=harness.find(dashboard,"dashboardDeviceMethod").text
          harness.verify(details.includes("1920×1080") && details.includes("Video converted") &&
            details.includes("Audio copied") && details.includes("subtitle compatibility"),"device explains transcode")
          for (const key of ["transcode","active","paused","idle","all"]) {
            harness.find(dashboard,"dashboardFilter_"+key).clicked()
            harness.verify(dashboard.filteredSessions.length===(key==="all"?3:1),"session filter "+key)
          }
          harness.find(dashboard,"dashboardIssuesOnly").clicked()
          harness.verify(dashboard.issuesOnly && dashboard.issues.length===2 && service.calls.length===before,"filters use only local data")
          const original=service.dashboardScanStatus
          service.dashboardScanStatus={available:true,state:"Running"}
          harness.verify(harness.find(dashboard,"dashboardScanAdvice").text.includes("overlap"),"scan overlap advice")
          service.dashboardScanStatus={available:true,state:"Idle",lastResult:{status:"Failed"}}
          harness.verify(harness.find(dashboard,"dashboardScanAdvice").text.includes("error"),"failed scan advice")
          service.dashboardScanStatus=original
          var button=harness.find(dashboard,"dashboardScanAll")
          var dialog=harness.find(dashboard,"dashboardScanConfirmation")
          harness.verify(!dialog,"Dashboard no longer presents a scan confirmation dialog")
          harness.verify(button.enabled,"administrator can request a scan with one click when idle")
          var statuses=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          harness.verify(statuses>=1,"opening Dashboard immediately reads scan status through the Service method")
          var route=service._dashboardRouteGeneration,server=service.server,user=service.userId
          harness.verify(!service.requestDashboardScan("https://stale.example.invalid",user,route)
            && !service.requestDashboardScan(server,"stale-user",route)
            && !service.requestDashboardScan(server,user,route-1),"stale Dashboard identity and route cannot request a scan")
          harness.verify(service.calls.filter(x=>x.params.action==="scanAll").length===0,"stale scan requests send no mutation")
          button.clicked()
          var posts=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanAll")
          harness.verify(posts.length===1&&posts[0].params.confirmed===true,"one button click sends exactly one explicit scan-intent request")
          harness.verify(service.dashboardScanBusy&&!button.enabled,"the button locks while the single request is in flight")
          harness.verify(!service.requestDashboardScan(server,user,route)
            && service.calls.filter(x=>x.params.action==="scanAll").length===1,"a duplicate request while busy sends no second POST")
          service.postCallback({requested:true},"")
          service.postCallback=null
          harness.verify(service.dashboardScanRequestPending
            && service.dashboardScanNotice.indexOf("Waiting")>=0,"accepted request remains pending while Jellyfin still reports the old idle result")
          service.scanStatus={available:true,state:"Running",progress:37.5,lastResult:service.scanStatus.lastResult}
          service.refreshDashboardScanStatus()
          var bar=harness.find(dashboard,"dashboardScanProgressBar")
          var text=harness.find(dashboard,"dashboardScanProgressText")
          harness.verify(bar.visible&&!bar.indeterminate&&Math.abs(bar.value-37.5)<0.01
            && text.text.indexOf("37.5%")>=0,"real Jellyfin status displays the sanitized 37.5% progress")
          harness.verify(!button.enabled&&!service.requestDashboardScan(server,user,route),"known running task blocks duplicate scan requests")
          service.scanStatus={available:true,state:"Running",progress:null,lastResult:service.scanStatus.lastResult}
          service.refreshDashboardScanStatus()
          harness.verify(bar.visible&&bar.indeterminate&&text.text.indexOf("progress not reported")>=0,"missing percentage is shown as indeterminate, never invented")
          service.scanStatus={available:true,state:"Idle",progress:null,
            lastResult:{status:"Completed",startUtc:"new-start",endUtc:"new-end",hasError:false}}
          service.refreshDashboardScanStatus()
          harness.verify(!service.dashboardScanRequestPending&&service.dashboardScanNotice.indexOf("Completed")>=0,
            "only a changed terminal RefreshLibrary result ends the accepted-request wait")
          harness.verify(button.enabled,"a reported terminal result permits a later intentional request")
          service.dashboardScanStatus=null
          service.scanStatus={available:true,state:"Idle",progress:null,
            lastResult:{status:"Completed",startUtc:"prior-start",endUtc:"prior-end",hasError:false}}
          button.clicked()
          var postsAfterUnknownBaseline=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanAll")
          harness.verify(postsAfterUnknownBaseline.length===2&&postsAfterUnknownBaseline[1].params.confirmed===true,
            "a later single click sends one request when no current status baseline is known")
          service.postCallback({requested:true},"")
          service.postCallback=null
          harness.verify(service.dashboardScanRequestPending
            && service.dashboardScanNotice.indexOf("Waiting")>=0
            && service.dashboardScanStatus.lastResult.startUtc==="prior-start",
            "unknown baseline plus an old idle Completed result cannot falsely finish the new request")
          service.scanStatus={available:true,state:"Running",progress:37.5,lastResult:service.scanStatus.lastResult}
          service.refreshDashboardScanStatus()
          harness.verify(service.dashboardScanRequestPending
            && service.dashboardScanStatus.progress===37.5,
            "an observed run keeps the request pending while Jellyfin reports real progress")
          service.scanStatus={available:true,state:"Idle",progress:null,
            lastResult:{status:"Completed",startUtc:"fresh-start",endUtc:"fresh-end",hasError:false}}
          service.refreshDashboardScanStatus()
          harness.verify(!service.dashboardScanRequestPending
            && service.dashboardScanNotice.indexOf("Completed")>=0,
            "an observed run ends only when Jellyfin reports a changed terminal result")
          harness.pollsBeforeTimer=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          harness.phaseAt=Date.now()
          harness.phase=1
        } else if(harness.phase===1) {
          if(Date.now()-harness.phaseAt<2300)return
          var pollCount=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          harness.verify(pollCount>harness.pollsBeforeTimer,"visible administrator Dashboard polls read-only scan status periodically")
          harness.verify(service.calls.filter(x=>x.params.action==="scanAll").length===2,
            "periodic status polling never repeats the scan mutation")
          service.holdStatus=true
          service.refreshDashboardScanStatus()
          var late=harness.statusCallback
          harness.verify(!!late&&service.dashboardScanStatusBusy,"status poll can be invalidated while its read is pending")
          var callsBeforeWindowClose=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          service.windowOpen=false
          harness.verify(service.dashboardOpen&&!service.dashboardScanStatus
            && !service.dashboardScanStatusBusy && !service.refreshDashboardScanStatus()
            && !service.requestDashboardScan(service.server,service.userId,service._dashboardRouteGeneration)
            && service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanAll").length===2,
            "closed window stops status reads and rejects scan submission even while Dashboard route remains open")
          late({available:true,state:"Running",progress:99,lastResult:null},"")
          harness.verify(!service.dashboardScanStatus,"a status reply arriving after window close cannot repopulate scan state")
          service.holdStatus=false
          service.scanStatus={available:true,state:"Running",progress:37.5,lastResult:null}
          service.windowOpen=true
          var reopenedPollCount=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          harness.verify(!!service.dashboardScanStatus && !service.dashboardScanStatusBusy
            && reopenedPollCount===callsBeforeWindowClose+1,
            "reopening the window immediately refreshes status for the still-open Dashboard")
          service.holdStatus=true
          service.refreshDashboardScanStatus()
          late=harness.statusCallback
          service.closeDashboard()
          service.holdStatus=false
          late({available:true,state:"Running",progress:99,lastResult:null},"")
          var closedPollCount=service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length
          harness.verify(!service.dashboardOpen&&!service.dashboardScanStatus
            && !service.refreshDashboardScanStatus()
            && service.calls.filter(x=>x.method==="dashboard"&&x.params.action==="scanStatus").length===closedPollCount,
            "closing Dashboard stops polling and ignores a late read result")
          service.openDashboard()
          service.server="https://different-server.example.invalid"
          harness.verify(!service.dashboardOpen&&!service.dashboardScanStatus,
            "server changes stop scan-status polling and clear the old server result")
          service.server="https://scan-test.example.invalid"
          service.openDashboard()
          service.userId="different-user"
          harness.verify(!service.dashboardOpen&&!service.dashboardScanStatus,
            "user changes stop scan-status polling and clear the old account result")
          service.userId="synthetic-admin"
          service.openDashboard()
          service.statusError="Scheduled tasks require an active administrator."
          service.refreshDashboardScanStatus()
          harness.verify(!service.dashboardOpen&&!service.dashboardScanStatus,
            "fresh admin rejection stops scan polling and closes Dashboard")
          harness.verify(!service.requestDashboardScan(server,user,route),"non-administrator cannot submit a scan request")
          harness.phase=2
          console.log("FINARCHY_DASHBOARD_SCAN_CHECK_DONE checks="+harness.checks+" failures="+harness.failures)
          Qt.quit()
        }
      } catch(error) {
        harness.failures++
        console.error("CHECK_FAILED: "+String(error))
        harness.phase=1
        console.log("FINARCHY_DASHBOARD_SCAN_CHECK_DONE checks="+harness.checks+" failures="+harness.failures)
        Qt.quit()
      }
    }
  }
}
