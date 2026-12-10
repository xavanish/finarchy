import QtQuick
import Quickshell
import "ui" as Finarchy
import "ui/HomeLayout.js" as HomeLayout

ShellRoot {
  id:test
  property int checks:0
  property int failures:0
  function verify(ok,label){checks++;if(!ok)failures++;console.log((ok?"HOME_OK: ":"HOME_FAIL: ")+label)}
  function find(item,name){if(!item)return null;if(item.objectName===name)return item;for(var child of item.children||[]){var match=find(child,name);if(match)return match}return null}
  property var settings:({homeOrder:[],showLibraries:true,showContinue:true,showRecent:true,showNextUp:true,showRecommended:true,showBecause:true,showFavorites:true,showUnwatched:true})
  Finarchy.Service {
    id:state
    backendEnabled:false;configured:true;windowOpen:true
    profileOpen:true
    server:"https://one.example.invalid";userId:"user-a"
    clientSettings:test.settings
    property var calls:[]
    function call(method,params,callback){calls=calls.concat([{method:method,params:params,callback:callback}])}
  }
  QtObject {id:profilePage;property int confirms:0;function confirm(action,message){confirms++}function requestTab(tab){}}
  FloatingWindow {
    visible:true;implicitWidth:900;implicitHeight:700
    Finarchy.Home {id:home;anchors.fill:parent;service:state}
    Finarchy.NativePreferences {id:preferences;visible:false;width:850;service:state;page:profilePage;section:5}
  }
  Timer {
    interval:200;running:true
    onTriggered:{
      var movie={id:"movie",name:"Movie",type:"Movie",played:false,favorite:true}
      state.sections=[{id:"library",name:"Library",items:[movie]}]
       var episode={id:"episode",type:"Episode",name:"Episode",seriesName:"Show",episodeCode:"S03E01",minutesLeft:18,positionTicks:450000000}
       state.continueItems=[episode];state.nextUpHomeItems=[Object.assign({},episode,{id:"next"})]
      state.homeSuggestions={recommended:[movie],because:[movie],becauseTitle:"Watched title",favorites:[movie],unwatched:[movie],errors:{}}
      test.verify(test.find(home,"finarchyHomeRow_recommended").visible&&test.find(home,"finarchyHomeRow_because").heading==="Because you watched Watched title","Home shows server suggestions and their watched-title explanation")
      var order=["favorites","libraries","continue","nextUp","recommended","because","unwatched","recent"]
      state.clientSettings=Object.assign({},test.settings,{homeOrder:order})
       test.verify(home.customLayout&&!test.find(home,"finarchyLibrariesRow").visible,"custom order replaces rather than duplicates legacy rows")
       var continueRow=test.find(home,"finarchyHomeRow_continue")
       test.verify(test.find(continueRow,"finarchyResumeCard").visible
         && test.find(continueRow,"finarchyResumeInfo").text==="S03E01 · 18 minutes left","Resume shows the episode and remaining time within the ordered Continue Watching row")
       test.find(continueRow,"finarchyResumeButton").clicked()
       var resume=state.calls.slice(-1)[0]
       test.verify(resume.method==="play"&&resume.params.itemId==="episode"&&resume.params.fromStart===false
         && resume.params.positionTicks===undefined,"Resume asks for fresh playback rather than sending the cached position")
      var first=test.find(home,"finarchyHomeCategory_favorites")
      var categories=first.parent.children.filter(child=>String(child.objectName).indexOf("finarchyHomeCategory_")===0)
      test.verify(categories.map(child=>child.modelData).join(",")===order.join(","),"all Home categories follow the saved order")
      state.clientSettings=Object.assign({},state.clientSettings,{showFavorites:false,showNextUp:false})
       test.verify(!first.visible&&!test.find(home,"finarchyHomeCategory_nextUp").visible,"each row can be hidden without disturbing the order")
       state.clientSettings=Object.assign({},state.clientSettings,{showContinue:false})
       test.verify(!test.find(continueRow,"finarchyResumeCard").visible,"hiding Continue Watching also hides the Resume card")
       state.profileData={clientSettings:test.settings,clientSettingsFields:[
         {section:5,key:"showLibraries",kind:"boolean",label:"Show My libraries"},
         {section:5,key:"showContinue",kind:"boolean",label:"Show Continue watching"}
       ]}
       var editor=test.find(preferences,"finarchyHomeOrder")
       var fieldGrid=test.find(preferences,"finarchySettingsFieldGrid")
       test.verify(fieldGrid.columns===2&&editor.width===fieldGrid.columnWidth&&editor.width<preferences.width/2,
         "row order aligns with one toggle column on a wide page")
       preferences.width=380
       test.verify(fieldGrid.columns===1&&editor.width===preferences.width,
         "row order uses the full toggle column on a narrow page")
       preferences.width=850
      var before=state.calls.length
      test.find(editor,"homeMoveUp_favorites").clicked()
      test.verify(editor.dirty&&preferences.dirty&&preferences.changes().homeOrder.indexOf("favorites")===4,"Move up produces an unsaved ordered draft")
      test.verify(state.calls.length===before,"reordering alone sends no save")
      preferences.requestSave()
      test.verify(profilePage.confirms===1,"profile reorder uses explicit save confirmation")
      preferences.submit()
      var save=state.calls.slice(-1)[0]
      test.verify(save.method==="profile"&&save.params.action==="client.save"&&save.params.changes.homeOrder.length===8&&save.params.expected.homeOrder.length===0,"confirmed save carries full order and expected per-account settings")
      preferences.discard()
      test.verify(!preferences.dirty&&editor.rows.join(",")===HomeLayout.keys.join(","),"discard restores the previous order")
      state.refreshSuggestions()
      var stale=state.calls.slice(-1)[0]
      state.applyStatus({configured:true,server:"https://two.example.invalid",userId:"user-b",clientSettings:test.settings,playbackSync:{},connections:{entries:[]}})
      stale.callback({recommended:[movie],favorites:[movie]},"")
      test.verify(state.homeSuggestions.recommended.length===0&&state.homeSuggestions.favorites.length===0,"late responses cannot leak another profile's recommendations or favorites")
      console.log("HOME_RESULT: "+JSON.stringify({checks:checks,failures:failures}))
      Qt.exit(failures?1:0)
    }
  }
}
