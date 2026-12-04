import QtQuick
import QtQuick.Controls as Controls
import QtTest as Testing
import Quickshell
import Quickshell.Io
import "ui" as Finarchy
ShellRoot {
  id:h
  property int step:0
  property int checks:0
  property int failures:0
  property double since:Date.now()
  property bool busy:false
  property bool auditBusy:false
  property bool auditFailed:false
  property bool captureBusy:false
  property double captureSince:0
  readonly property string work:Quickshell.env("FINARCHY_LIBRARY_WORK")
  readonly property string target:Quickshell.env("FINARCHY_LIBRARY_ID")
  readonly property string valid:Quickshell.env("FINARCHY_LIBRARY_VALID_ID")
  readonly property string renamed:Quickshell.env("FINARCHY_LIBRARY_NAME")
  readonly property bool loseResponse:Quickshell.env("FINARCHY_LIBRARY_LOSE_RESPONSE")==="1"
  property var window:app.data[0]
  property var page:find(window.contentItem,"finarchyLibraries")
  property var dialog:page?page.data.find(x=>x.objectName==="librariesConfirmation"):null
  Finarchy.Service{id:service;windowOpen:true}
  Finarchy.App{id:app;service:service;opened:true}
  Testing.TestEvent{id:pointer}
  FileView{id:control;path:h.work+"/control.private.json"}
  Process {
    id:auditor
    property string action:"baseline"
    command:["python3",Quickshell.env("FINARCHY_LIBRARY_PROBE"),action]
    onExited:function(code,status){h.auditBusy=false;h.auditFailed=code!==0}
  }
  function audit(action){auditBusy=true;auditFailed=false;auditor.action=action;auditor.running=true}
  function audited(){if(auditBusy)return false;if(auditFailed)throw new Error("Independent pending-library audit failed");return true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function verify(ok,label){checks++;console.log((ok?"LIBRARY_OK: ":"LIBRARY_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function reveal(item){
    for(var parent=item.parent;parent;parent=parent.parent){
      if(parent.contentY!==undefined&&parent.contentHeight!==undefined){
        var point=item.mapToItem(parent,0,0)
        if(point.y<0||point.y+item.height>parent.height){
          parent.contentY=Math.max(0,Math.min(parent.contentHeight-parent.height,parent.contentY+point.y-(parent.height-item.height)/2))
          return false
        }
      }
    }
    return true
  }
  function click(item){
    if(!item||!item.visible||!item.enabled)throw new Error("Native pending-library control unavailable")
    if(!reveal(item))return false
    console.log("LIBRARY_CLICK: "+item.objectName)
    if(!pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0))throw new Error("Native click delivery rejected")
    return true
  }
  function capture(name){captureBusy=true;captureSince=Date.now();if(!page.grabToImage(function(result){h.verify(result.saveToFile(h.work+"/"+name+".png"),"saved "+name+" capture");h.captureBusy=false})){captureBusy=false;throw new Error("Capture rejected")}}
  function finish(){console.log("LIBRARY_RESULT: "+JSON.stringify({checks:checks,failures:failures}));Qt.quit()}
  Timer {
    interval:100;running:true;repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        if(Date.now()-h.since>35000)throw new Error("Pending-library phase timeout: "+h.step)
        if(h.captureBusy){if(Date.now()-h.captureSince>5000)throw new Error("Pending-library capture timeout");return}
        if(h.step===0){
          if(!service.ready)return
          if(!service.configured||service.playing||service.playbackRecoveryCount)throw new Error("Unexpected native profile")
          service.refreshAccount();h.advance(1)
        }else if(h.step===1){
          if(service.accountLoading)return
          if(!service.account.administrator)throw new Error("Expected own administrator")
          service.openLibraries();h.advance(2)
        }else if(h.step===2){
          if(!h.page||service.librariesBusy)return
          if(!h.click(h.find(h.page,"librariesEntry_"+h.target)))return
          h.advance(3)
        }else if(h.step===3){
          if(service.librariesBusy||!service.libraryAdminData)return
          h.verify(h.page.library.id===h.target,"native form selects only owned library before rename")
          h.audit("baseline");h.advance(4)
        }else if(h.step===4){
          if(!h.audited())return
          h.find(h.page,"librariesName").text=h.renamed
          h.capture("pending-before-rename");h.advance(41)
        }else if(h.step===41){
          if(!h.click(h.find(h.page,"librariesRename")))return
          h.advance(5)
        }else if(h.step===5){
          if(!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.page.pendingAction==="name.save","actual Rename opens explicit confirmation")
          if(!h.click(h.dialog.standardButton(Controls.Dialog.No)))return
          h.audit("cancel");h.advance(6)
        }else if(h.step===6){
          if(!h.audited())return
          h.verify(!h.dialog.visible&&!service.librariesSaving,"Cancel submits no mutation and preserves independent full state")
          if(!h.click(h.find(h.page,"librariesRename")))return
          h.advance(7)
        }else if(h.step===7){
          if(!h.dialog.visible)return
          control.setText(JSON.stringify({dropRename:h.loseResponse}))
          if(!h.click(h.dialog.standardButton(Controls.Dialog.Yes)))return
          h.advance(8)
        }else if(h.step===8){
          if(service.librariesBusy)return
          if(h.loseResponse){
            if(!service.librariesNeedsRefresh)return
            h.verify(service.librariesError.toLowerCase().indexOf("refresh")>=0&&!h.find(h.page,"librariesName").enabled,"lost response visibly locks unsafe resubmission")
            var serial=service._nextId
            service.librariesRequest("name.save",{libraryId:h.target,name:h.renamed})
            h.verify(service._nextId===serial,"uncertain rename cannot silently queue another RPC")
            h.audit("pending");h.advance(9)
          }else{
            if(service.libraryAdminData||!service.librariesList.length)return
            h.verify(!service.librariesError&&!service.librariesNeedsRefresh,"acknowledged rename returns to usable list without old-ID error")
            h.audit("pending");h.advance(11)
          }
        }else if(h.step===9){
          if(!h.audited())return
          control.setText('{"dropRename":false}')
          if(!h.click(h.find(h.page,"librariesRefresh")))return
          h.advance(10)
        }else if(h.step===10){
          if(!h.dialog.visible)return
          h.verify(h.page.pendingAction==="leave","uncertain Refresh asks before discarding stale draft")
          if(!h.click(h.dialog.standardButton(Controls.Dialog.Yes)))return
          h.advance(11)
        }else if(h.step===11){
          if(!h.audited()||service.librariesBusy||service.libraryAdminData||!service.librariesList.length)return
          var row=service.librariesList.find(x=>x.name===h.renamed)
          var pending=h.find(h.page,"librariesEntry_")
          if(!pending||!h.reveal(pending))return
          h.verify(row&&row.identityPending===true&&row.id==="","real unresolved server identity is explicit, never fabricated")
          h.verify(!pending.enabled&&pending.text.indexOf(h.renamed)===0,"pending library remains visible and cannot open an editor")
          var notice=h.find(h.page,"librariesPendingIdentityNotice")
          h.verify(notice.visible&&notice.textFormat===Text.PlainText,"native list explains read-only pending state in plain text")
          h.verify(!service.librariesError&&!service.librariesNeedsRefresh&&h.page.selectedId==="","reconciled list is not trapped on obsolete selection")
          pointer.mouseClick(pending,pending.width/2,pending.height/2,Qt.LeftButton,Qt.NoModifier,0)
          h.verify(!service.libraryAdminData,"clicking disabled unresolved entry leaves editor closed")
          h.audit("refreshed");h.capture("pending-library-list");h.advance(12)
        }else if(h.step===12){
          if(!h.audited())return
          var good=h.find(h.page,"librariesEntry_"+h.valid)
          if(!good||!h.reveal(good))return
          h.verify(good&&good.enabled,"unrelated valid library remains available")
          if(!h.click(good))return
          h.advance(13)
        }else if(h.step===13){
          if(service.librariesBusy||!service.libraryAdminData)return
          h.verify(service.libraryAdminData.library.id===h.valid&&!h.page.dirty,"valid library opens normally without edits to it")
          h.audit("valid");h.capture("pending-valid-library");h.advance(14)
        }else if(h.step===14){
          if(!h.audited())return
          h.verify(true,"independent audits prove one accepted rename and unchanged original definitions")
          h.finish()
        }
      }catch(error){h.verify(false,String(error));h.finish()}finally{h.busy=false}
    }
  }
}
