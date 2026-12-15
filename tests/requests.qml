import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  function find(item,name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child,name)
      if (found) return found
    }
    return null
  }
  function check(ok,label) {
    if (!ok) throw new Error(label+" step "+step)
    console.log("PASS: "+label)
  }
  Finarchy.Service {
    id:fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    userId:"one"; server:"https://example.invalid"
    function call(method,params,callback) {}
  }
  Finarchy.App { id:app; service:fixture; opened:true }
  Timer {
    interval:120;running:true;repeat:true
    onTriggered:{
      var content=app.data[0].contentItem
      var panel=app.requestsPopup
      if (panel.busy) return
      function control(name) {return test.find(panel.contentItem,name)}
      if (test.step===0) {
        test.find(content,"finarchyRequestsButton").clicked()
      } else if (test.step===1) {
        test.check(panel.visible,"Home opens Requests")
        control("seerrAddress").text=Quickshell.env("FINARCHY_TEST_SEERR")
        control("seerrLogin").text="demo"
        control("seerrPassword").text="sample"
        control("seerrConnect").clicked()
      } else if(test.step===2) {
        test.check(panel.manager && panel.rows.length===1 && panel.more && !control("seerrPassword").text,"session cookie, permissions and discovery")
        control("seerrSearch").text="TV & film"
        panel.findTitles()
      } else if(test.step===3) {
        test.check(panel.mode==="search" && panel.rows[0].mid===19,"encoded search and media filtering")
        control("seerrRequest").clicked()
      } else if(test.step===4) {
        test.check(panel.review.seasons.join(",")==="2","exclude specials and available seasons")
        control("seerrSeason2").clicked()
        control("seerrConfirm").clicked()
      } else if(test.step===5) {
        test.check(panel.mode==="mine" && panel.rows[0].status==="Pending","season request and personal status")
        panel.browse("queue")
      } else if(test.step===6) {
        test.check(panel.rows[0].canManage,"Seerr manager can review pending requests")
        panel.send({op:"approve",rid:11})
      } else if(test.step===7) {
        test.check(!panel.rows.length && panel.message==="Request approved.","confirmed approval refreshes queue")
        panel.send({op:"updates"})
      } else if(test.step===8) {
        test.check(fixture.notice.includes("Example series"),"availability notice")
        fixture.userId="two"
      } else {
        test.check(!panel.visible && !panel.user && !panel.rows.length && !fixture.notice,"account change clears Seerr session and notice")
        Qt.quit()
      }
      test.step++
    }
  }
  Timer {interval:15000;running:true;onTriggered:{console.error("ERROR: timeout step "+test.step);Qt.quit()}}
}
