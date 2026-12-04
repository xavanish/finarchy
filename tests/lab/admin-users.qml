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
  property bool probeBusy:false
  property bool probeFailed:false
  property bool captureBusy:false
  property double captureSince:0
  readonly property string target:Quickshell.env("FINARCHY_ADMIN_TARGET")
  readonly property string renamed:Quickshell.env("FINARCHY_ADMIN_RENAMED")
  readonly property string work:Quickshell.env("FINARCHY_ADMIN_WORK")
  property var window:app.data[0]
  property var page:find(window.contentItem,"finarchyUsers")
  property var dialog:page?page.data.find(x=>x.objectName==="usersConfirmation"):null
  FileView{id:control;path:h.work+"/native-control.private.json"}
  Testing.TestEvent{id:pointer}
  Finarchy.Service{id:service;windowOpen:true}
  Finarchy.App{id:app;service:service;opened:true}
  Process {
    id:auditor
    property string action:"baseline"
    command:["python3",Quickshell.env("FINARCHY_ADMIN_PROBE"),action]
    onExited:function(code,status){h.probeBusy=false;h.probeFailed=code!==0}
  }
  function probe(action){probeBusy=true;probeFailed=false;auditor.action=action;auditor.running=true}
  function done(){if(probeBusy)return false;if(probeFailed)throw new Error("Independent native audit failed; inspect private evidence");return true}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var c of item.children||[]){var r=find(c,name);if(r)return r}return null}
  function verify(ok,label){checks++;console.log((ok?"ADMIN_OK: ":"ADMIN_FAIL: ")+label);if(!ok)failures++}
  function advance(n){step=n;since=Date.now()}
  function click(item){if(!item||!item.visible||!item.enabled)throw new Error("Native Users control unavailable");pointer.mouseClick(item,item.width/2,item.height/2,Qt.LeftButton,Qt.NoModifier,0)}
  function capture(name){captureBusy=true;captureSince=Date.now();if(!page.grabToImage(function(result){h.verify(result.saveToFile(h.work+"/"+name+".png"),"saved native "+name+" capture");h.captureBusy=false})){captureBusy=false;throw new Error("Capture rejected")}}
  function finish(){console.log("ADMIN_RESULT: "+JSON.stringify({checks:checks,failures:failures}));Qt.quit()}
  Timer {
    interval:100;running:true;repeat:true
    onTriggered:{
      if(h.busy)return
      h.busy=true
      try{
        if(Date.now()-h.since>35000)throw new Error("Native Users phase timed out: "+h.step)
        if(h.captureBusy){if(Date.now()-h.captureSince>5000)throw new Error("Native Users capture timed out");return}
        if(h.step===0){
          if(!service.ready)return
          if(!service.configured||service.playing||service.playbackRecoveryCount)throw new Error("Unexpected native administrator profile")
          service.refreshAccount();h.advance(20)
        }else if(h.step===20){
          if(service.accountLoading)return
          if(!service.account.administrator)throw new Error("Native account read did not confirm administrator")
          service.openUsers();h.advance(1)
        }else if(h.step===1){
          if(!h.page||service.usersBusy)return
          var selected=service.usersList.find(x=>x.id===h.target)
          if(!selected)throw new Error("Owned target absent from native list")
          h.page.searchText=selected.name
          var card=h.find(h.page,"usersAccount_"+h.target)
          if(!card)return
          h.click(card);h.advance(2)
        }else if(h.step===2){
          if(service.usersBusy||!service.usersData||service.usersData.user.id!==h.target)return
          h.verify(h.page.user.id===h.target&&!h.page.detail.own,"native Users selects only the disposable non-self target")
          h.probe("baseline");h.advance(3)
        }else if(h.step===3){
          if(!h.done())return
          h.find(h.page,"usersName").text=h.renamed
          h.click(h.find(h.page,"usersRename"));h.advance(4)
        }else if(h.step===4){
          if(!h.dialog||!h.dialog.visible)return
          h.verify(h.dialog.modal&&h.page.pendingAction==="name.save","actual rename button opens real modal confirmation")
          h.click(h.dialog.standardButton(Controls.Dialog.No));h.probe("cancel");h.advance(5)
        }else if(h.step===5){
          if(!h.done())return
          h.verify(!h.dialog.visible&&!service.usersSaving,"Cancel closes confirmation without submitting a mutation")
          h.click(h.find(h.page,"usersRename"));h.advance(6)
        }else if(h.step===6){
          if(!h.dialog.visible)return
          control.setText('{"dropRename":true}')
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(7)
        }else if(h.step===7){
          if(service.usersBusy||!service.usersNeedsRefresh)return
          h.verify(service.usersError.toLowerCase().indexOf("refresh")>=0&&h.find(h.page,"usersError").visible,"lost real write response is visibly uncertain and requires refresh")
          h.verify(!h.find(h.page,"usersName").enabled,"uncertain-write state disables mutation form")
          h.capture("users-uncertain");h.probe("uncertain");h.advance(8)
        }else if(h.step===8){
          if(!h.done())return
          var button=h.find(h.page,"usersRename")
          pointer.mouseClick(button,button.width/2,button.height/2,Qt.LeftButton,Qt.NoModifier,0)
          var serial=service._nextId
          service.usersRequest("name.save",{userId:h.target,expectedName:service.usersData.user.name,name:h.renamed})
          h.verify(service._nextId===serial,"uncertain-write service guard rejects a new RPC before sending it")
          h.advance(9)
        }else if(h.step===9){
          if(Date.now()-h.since<500)return
          h.probe("blocked");h.advance(10)
        }else if(h.step===10){
          if(!h.done())return
          h.verify(service.usersNeedsRefresh&&!service.usersSaving,"native disabled retry and programmatic guard send no duplicate write")
          control.setText('{"dropRename":false}')
          h.click(h.find(h.page,"usersRefresh"));h.advance(11)
        }else if(h.step===11){
          if(!h.dialog.visible)return
          h.verify(h.page.pendingAction==="leave","Refresh explicitly confirms discarding stale local draft")
          h.click(h.dialog.standardButton(Controls.Dialog.Yes));h.advance(12)
        }else if(h.step===12){
          if(service.usersBusy||service.usersNeedsRefresh||!service.usersData)return
          h.verify(service.usersData.user.name===h.renamed&&h.find(h.page,"usersName").text===h.renamed,"fresh native read reconciles already-applied rename without replay")
          h.probe("refreshed");h.capture("users-refreshed");h.advance(13)
        }else if(h.step===13){
          if(!h.done())return
          h.verify(true,"independent real-server audits confirm Cancel retention, one write and refresh reconciliation")
          h.finish()
        }
      }catch(error){h.verify(false,String(error));h.finish()}finally{h.busy=false}
    }
  }
}
