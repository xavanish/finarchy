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
  readonly property string renamed:Quickshell.env("FINARCHY_LIBRARY_NAME")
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
  function audited(){if(auditBusy)return false;if(auditFailed)throw new Error("Independent library audit failed; inspect private evidence");return true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var found=find(c,name);if(found)return found}return null}
  function verify(ok,label){checks++;console.log((ok?"LIBRARY_OK: ":"LIBRARY_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function click(item){if(!item||!item.visible||!item.enabled)throw new Error("Library control unavailable");pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0)}
  function capture(name){captureBusy=true;captureSince=Date.now();if(!page.grabToImage(function(result){h.verify(result.saveToFile(h.work+"/"+name+".png"),"saved native "+name+" capture");h.captureBusy=false})){captureBusy=false;throw new Error("Capture rejected")}}
  function finish(){console.log("LIBRARY_RESULT: "+JSON.stringify({checks:checks,failures:failures}));Qt.quit()}
  Timer {
    interval:100;running:true;repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        if(Date.now()-h.since>35000)throw new Error("Native library phase timed out: "+h.step)
        if(h.captureBusy){if(Date.now()-h.captureSince>5000)throw new Error("Library capture timed out");return}
        if(h.step===0){
          if(!service.ready)return
          if(!service.configured||service.playing||service.playbackRecoveryCount)throw new Error("Unexpected native profile")
          service.refreshAccount();h.advance(1)
        }else if(h.step===1){
          if(service.accountLoading)return
          if(!service.account.administrator)throw new Error("Native account is not an administrator")
          service.openLibraries();h.advance(2)
        }else if(h.step===2){
          if(!h.page||service.librariesBusy)return
          var entry=h.find(h.page,"librariesEntry_"+h.target)
          if(!entry)throw new Error("Owned native library entry absent")
          h.click(entry);h.advance(3)
        }else if(h.step===3){
          if(service.librariesBusy||!service.libraryAdminData||service.libraryAdminData.library.id!==h.target)return
          h.verify(h.page.library.id===h.target,"native Libraries selects exact run-owned target")
          h.audit("baseline");h.advance(4)
        }else if(h.step===4){
          if(!h.audited())return
          h.find(h.page,"librariesName").text=h.renamed
          h.click(h.find(h.page,"librariesRename"));h.advance(5)
        }else if(h.step===5){
          if(!h.dialog||!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.page.pendingAction==="name.save","actual rename opens real confirmation")
          h.click(h.dialog.standardButton(Controls.Dialog.No));h.audit("cancel");h.advance(6)
        }else if(h.step===6){
          if(!h.audited())return
          h.verify(!h.dialog.visible&&!service.librariesSaving,"Cancel closes confirmation without a server mutation")
          h.click(h.find(h.page,"librariesRename"));h.advance(7)
        }else if(h.step===7){
          if(!h.dialog.visible)return
          control.setText('{"dropRename":true}')
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(8)
        }else if(h.step===8){
          if(service.librariesBusy||!service.librariesNeedsRefresh)return
          h.verify(service.librariesError.toLowerCase().indexOf("refresh")>=0&&h.find(h.page,"librariesError").visible,"lost real write response visibly requires refresh")
          h.verify(!h.find(h.page,"librariesName").enabled,"uncertain library mutation disables form")
          h.capture("library-uncertain");h.audit("uncertain");h.advance(9)
        }else if(h.step===9){
          if(!h.audited())return
          var button=h.find(h.page,"librariesRename")
          pointer.mouseClick(button,button.width/2,button.height/2,Qt.LeftButton,Qt.NoModifier,0)
          var serial=service._nextId
          service.librariesRequest("name.save",{libraryId:h.target,expected:service.libraryAdminData.expected,name:h.renamed})
          h.verify(service._nextId===serial,"refresh-required guard blocks retry before another RPC")
          h.advance(10)
        }else if(h.step===10){
          if(Date.now()-h.since<500)return
          h.audit("blocked");h.advance(11)
        }else if(h.step===11){
          if(!h.audited())return
          h.verify(service.librariesNeedsRefresh&&!service.librariesSaving,"disabled click and service guard produce no duplicate mutation")
          control.setText('{"dropRename":false}')
          h.click(h.find(h.page,"librariesRefresh"));h.advance(12)
        }else if(h.step===12){
          if(!h.dialog.visible)return
          h.verify(h.page.pendingAction==="leave","Refresh explicitly confirms discarding stale local draft")
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(13)
        }else if(h.step===13){
          if(service.librariesBusy||service.librariesNeedsRefresh||!service.libraryAdminData)return
          h.verify(service.libraryAdminData.library.name===h.renamed&&h.find(h.page,"librariesName").text===h.renamed,"fresh native data reconciles applied rename without replay")
          h.audit("refreshed");h.capture("library-refreshed");h.advance(14)
        }else if(h.step===14){
          if(!h.audited())return
          h.verify(true,"independent full-definition audits confirm no unrelated library change and exactly one rename")
          h.finish()
        }
      }catch(error){h.verify(false,String(error));h.finish()}finally{h.busy=false}
    }
  }
}
