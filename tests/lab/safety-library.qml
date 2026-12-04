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
  readonly property string secondary:Quickshell.env("FINARCHY_LIBRARY_SECONDARY_PATH")
  property var window:app.data[0]
  property var page:find(window.contentItem,"finarchyLibraries")
  property var dialog:page?page.data.find(x=>x.objectName==="librariesConfirmation"):null
  Finarchy.Service{id:service;windowOpen:true}
  Finarchy.App{id:app;service:service;opened:true}
  Testing.TestEvent{id:pointer}
  Process {
    id:auditor
    property string action:"baseline"
    command:["python3",Quickshell.env("FINARCHY_LIBRARY_PROBE"),action]
    stderr:StdioCollector {id:auditErrors;onStreamFinished:if(auditErrors.text)console.warn("LIBRARY_AUDIT_ERROR: "+auditErrors.text)}
    onExited:function(code,status){h.auditBusy=false;h.auditFailed=code!==0}
  }
  function audit(action){auditBusy=true;auditFailed=false;auditor.action=action;auditor.running=true}
  function audited(){if(auditBusy)return false;if(auditFailed)throw new Error("Independent library safety audit failed");return true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function removeFolder(item){if(!item)return null;if(item.modelData===secondary)return item.children.find(x=>x.text==="Remove folder…")||null;for(var c of item.children||[]){var r=removeFolder(c);if(r)return r}return null}
  function verify(ok,label){checks++;console.log((ok?"LIBRARY_OK: ":"LIBRARY_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function reveal(item){
    for(var parent=item.parent;parent;parent=parent.parent){
      if(parent.contentY!==undefined&&parent.contentHeight!==undefined){
        var point=item.mapToItem(parent,0,0)
        if(point.y<0||point.y+item.height>parent.height){parent.contentY=Math.max(0,Math.min(parent.contentHeight-parent.height,parent.contentY+point.y-(parent.height-item.height)/2));return false}
      }
    }
    return true
  }
  function click(item){if(!item||!item.visible||!item.enabled)throw new Error("Native safety control unavailable");if(!reveal(item))return false;if(!pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0))throw new Error("Native click delivery rejected");return true}
  function yes(){return dialog.standardButton(Controls.Dialog.Yes)}
  function no(){return dialog.standardButton(Controls.Dialog.No)}
  function capture(name,item){captureBusy=true;captureSince=Date.now();if(!(item||page).grabToImage(function(result){h.verify(result.saveToFile(h.work+"/"+name+".png"),"saved "+name+" capture");h.captureBusy=false})){captureBusy=false;throw new Error("Capture rejected")}}
  function finish(){console.log("LIBRARY_RESULT: "+JSON.stringify({checks:checks,failures:failures}));Qt.quit()}
  Timer {
    interval:100;running:true;repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        if(Date.now()-h.since>35000)throw new Error("Library safety phase timeout: "+h.step)
        if(h.captureBusy){if(Date.now()-h.captureSince>5000)throw new Error("Library safety capture timeout");return}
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
          h.verify(h.page.library.id===h.target&&!h.page.dirty,"native selects exact owned library with clean draft")
          h.audit("baseline");h.advance(4)
        }else if(h.step===4){
          if(!h.audited())return
          h.find(h.page,"librariesAddPath").text=h.secondary
          h.capture("safety-before-add");h.advance(41)
        }else if(h.step===41){
          if(!h.click(h.find(h.page,"librariesSubmitPath")))return
          h.advance(5)
        }else if(h.step===5){
          if(!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.page.pendingAction==="path.add","native Add folder opens explicit confirmation")
          if(!h.click(h.no()))return
          h.audit("add-cancel");h.advance(6)
        }else if(h.step===6){
          if(!h.audited())return
          if(!h.reveal(h.find(h.page,"librariesSubmitPath")))return
          h.verify(h.find(h.page,"librariesAddPath").text===h.secondary&&!service.librariesSaving,"Cancel preserves folder draft and submits no write")
          if(!h.click(h.find(h.page,"librariesSubmitPath")))return
          h.advance(7)
        }else if(h.step===7){
          if(!h.dialog.visible)return
          if(!h.click(h.yes()))return
          h.advance(8)
        }else if(h.step===8){
          if(service.librariesBusy)return
          if(service.librariesError)throw new Error("Native add-folder failed")
          h.verify(h.page.library.id===h.target&&h.page.library.paths.indexOf(h.secondary)>=0&&!h.page.dirty,"confirmed folder add reloads exact real identity and clears saved draft")
          h.audit("added");h.advance(9)
        }else if(h.step===9){
          if(!h.audited())return
          if(!h.click(h.removeFolder(h.page)))return
          h.advance(10)
        }else if(h.step===10){
          if(!h.dialog.visible)return
          h.verify(h.page.pendingAction==="path.remove","native secondary-folder removal requires confirmation")
          if(!h.click(h.no()))return
          h.audit("remove-cancel");h.advance(11)
        }else if(h.step===11){
          if(!h.audited())return
          if(!h.click(h.removeFolder(h.page)))return
          h.advance(12)
        }else if(h.step===12){
          if(!h.dialog.visible)return
          if(!h.click(h.yes()))return
          h.advance(13)
        }else if(h.step===13){
          if(service.librariesBusy)return
          if(service.librariesError)throw new Error("Native folder removal failed")
          h.verify(h.page.library.id===h.target&&h.page.library.paths.length===1&&h.page.library.paths.indexOf(h.secondary)<0&&!h.page.dirty,"confirmed removal keeps original folder and clean exact-identity editor")
          h.audit("removed");h.capture("safety-folder-removed");h.advance(14)
        }else if(h.step===14){
          if(!h.audited())return
          if(!h.click(h.find(h.page,"librariesRemove")))return
          h.advance(15)
        }else if(h.step===15){
          if(!h.dialog.visible)return
          h.verify(h.page.pendingAction==="remove"&&!h.yes().enabled,"library removal starts with disabled confirmation")
          if(!h.click(h.no()))return
          h.audit("library-cancel");h.advance(16)
        }else if(h.step===16){
          if(!h.audited())return
          if(!h.click(h.find(h.page,"librariesRemove")))return
          h.advance(17)
        }else if(h.step===17){
          if(!h.dialog.visible)return
          h.find(h.dialog.contentItem,"librariesRemoveName").text="Incorrect confirmation"
          h.advance(18)
        }else if(h.step===18){
          h.verify(!h.yes().enabled,"wrong typed library name cannot enable removal")
          var serial=service._nextId
          pointer.mouseClick(h.yes(),h.yes().width/2,h.yes().height/2,Qt.LeftButton,Qt.NoModifier,0)
          h.verify(service._nextId===serial&&h.dialog.visible,"disabled Yes sends no RPC and leaves confirmation open")
          h.audit("wrong-name");h.capture("safety-wrong-name",h.dialog.contentItem);h.advance(19)
        }else if(h.step===19){
          if(!h.audited())return
          h.find(h.dialog.contentItem,"librariesRemoveName").text=h.page.library.name
          h.advance(20)
        }else if(h.step===20){
          if(!h.yes().enabled)return
          h.verify(h.find(h.dialog.contentItem,"librariesRemoveName").text===h.page.library.name,"only exact current library name enables final confirmation")
          if(!h.click(h.yes()))return
          h.advance(21)
        }else if(h.step===21){
          if(service.librariesBusy)return
          if(service.librariesError)throw new Error("Native typed removal failed")
          h.verify(!service.libraryAdminData&&!service.librariesNeedsRefresh&&!service.librariesList.some(x=>x.id===h.target),"confirmed native typed removal returns to original library list")
          h.audit("deleted");h.capture("safety-library-removed");h.advance(22)
        }else if(h.step===22){
          if(!h.audited())return
          h.verify(true,"independent audits confirm exact three native writes, original definitions and both media files unchanged")
          h.finish()
        }
      }catch(error){h.verify(false,String(error));h.finish()}finally{h.busy=false}
    }
  }
}
