import QtQuick
import QtTest as Testing
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int checks: 0
  property int failures: 0
  property int activations: 0
  property int libraryStep: 0
  property real offsetBeforeUpdate: 0
  property string markedId: ""
  function verify(ok, label) { checks++; console.log((ok ? "POSTER_OK: " : "POSTER_FAIL: ") + label); if (!ok) failures++ }
  function find(item, name) { if (!item) return null; if (item.objectName === name) return item; for (var c of item.children || []) { var match = find(c, name); if (match) return match } return null }
  function pageItems(start,count) {
    return Array.from({length:count},(_,i)=>({id:"movie-"+(i+start),name:"Movie "+(i+start),type:"Movie",played:false,favorite:false}))
  }
  function finish() {
    console.log("POSTER_RESULT: " + JSON.stringify({checks:checks,failures:failures}))
    Qt.exit(failures ? 1 : 0)
  }
  QtObject {
    id: mock
    property var clientSettings: ({posterSize:"Normal"})
    property int playCalls: 0
    property int menuCalls: 0
    property bool userDataLoading: false
    property var userWrites: []
    function setItemUserData(item, kind, enabled) { userWrites = userWrites.concat([{id:item.id,kind:kind,enabled:enabled}]) }
    function play(item, fromStart) { playCalls++ }
    function loadItemMenu(item, callback) { menuCalls++; callback({item:item,commands:[]}, "") }
  }
  Finarchy.Service {
    id: state
    backendEnabled: false
    configured: true
    server: "https://one.example.invalid"
    userId: "user-a"
    property var pendingUserData: null
    property var pendingLibrary: null
    property var userParams: null
    property string requestedDetailsId: ""
    function call(method, params, callback) {
      if (method === "userData") {pendingUserData=callback;userParams=params}
      if (method === "library") pendingLibrary=callback
      if (method === "itemAction") callback({item:libraryItems.find(item=>item.id===params.itemId),commands:[]},"")
      if (method === "details") {
        requestedDetailsId = params.itemId
        callback({id:params.itemId,type:"Series",isFolder:true,name:"Parent show",children:[]}, "")
      }
    }
  }
  Testing.TestEvent { id: pointer }
  FloatingWindow {
    visible: true
    implicitWidth: 600; implicitHeight: 500
    Finarchy.MediaCard {
      id: card
      x: 30; y: 30
      entry: ({id:"movie-a",type:"Movie",played:false,favorite:false,progress:50})
      service: mock
      onActivated: test.activations++
    }
    Finarchy.Details {
      id: episodeDetails
      visible: false
      width: 600; height: 500
      service: state
    }
    Finarchy.Library { id: library; anchors.fill: parent; visible: false; service:state }
  }
  Timer {
    interval: 200; running: true
    onTriggered: {
      var watched = test.find(card, "finarchyPosterWatched")
      var favorite = test.find(card, "finarchyPosterFavorite")
      var menu = test.find(card, "finarchyPosterMore")
      var artwork = test.find(card, "finarchyArtwork")
      var play = test.find(card, "finarchyPosterPlay")
      test.verify(watched && favorite && !watched.visible && !favorite.visible, "false flags show no badges")
      card.entry = {id:"movie-a",type:"Movie",played:true,favorite:true,progress:50}
      test.verify(watched.visible && favorite.visible, "both movie flags show badges")
      test.verify(watched.x + watched.width <= artwork.width && watched.y >= 0
        && favorite.x >= 0 && favorite.x + favorite.width < watched.x
        && favorite.y === watched.y,
        "badges avoid artwork edges, menu and progress strip")
      test.verify(menu.visible && play.visible && watched.Accessible.name === "Watched"
        && favorite.Accessible.name === "Favorite", "existing controls and accessible labels remain")
      var point = watched.mapToItem(card, watched.width/2, watched.height/2)
      test.verify(pointer.mouseClick(card, point.x, point.y, Qt.LeftButton, Qt.NoModifier, 0)
        && test.activations === 1 && mock.playCalls === 0, "badge is passive and poster navigation still works")
      test.verify(pointer.mouseClick(card, play.x+play.width/2, play.y+play.height/2, Qt.LeftButton, Qt.NoModifier, 0)
        && mock.playCalls === 1, "poster Play remains actionable")
      test.verify(pointer.mouseClick(card, menu.x+menu.width/2, menu.y+menu.height/2, Qt.LeftButton, Qt.NoModifier, 0)
        && mock.menuCalls === 1, "poster menu remains actionable")
      var popup = card.data.find(x => x.objectName === "finarchyPosterMenu")
      test.verify(popup.itemAt(0).objectName === "posterAction_play" && mock.playCalls === 1,
        "opening menu offers playback first without starting it")
      test.verify(popup.itemAt(1).text === "Remove from favorites"
        && !popup.itemAt(2).enabled && popup.itemAt(3).enabled, "menu reflects watched and favorite state")
      popup.itemAt(1).triggered()
      popup.itemAt(3).triggered()
      test.verify(mock.userWrites.length===2 && mock.userWrites[0].kind==="favorite"
        && !mock.userWrites[0].enabled && mock.userWrites[1].kind==="played"
        && !mock.userWrites[1].enabled, "menu removes favorite and marks exact item unwatched")
      popup.resolvedEntry={id:"other",type:"Episode",played:false,favorite:false}
      test.verify(!popup.favoriteAction && popup.itemAt(2).enabled
        && !popup.itemAt(3).enabled, "episode hides favorites but offers watched actions")
      popup.itemAt(2).triggered()
      test.verify(mock.userWrites[2].id==="other" && mock.userWrites[2].enabled, "watched command targets the menu item")
      ;["Season","Series","Movie"].forEach(function(kind) {
        popup.resolvedEntry={id:kind,type:kind,played:false,favorite:false}
        test.verify(popup.userActions && popup.favoriteAction===(kind!=="Season")
          && popup.itemAt(2).enabled && !popup.itemAt(3).enabled,
          kind+" has watched actions and the correct favorite availability")
        popup.resolvedEntry={id:kind,type:kind,played:true,favorite:true}
        test.verify(!popup.itemAt(2).enabled && popup.itemAt(3).enabled,
          kind+" can be marked unwatched after being watched")
      })
      if (popup) popup.close()
      card.landscape = true
       test.verify(favorite.x+favorite.width < watched.x && favorite.y===watched.y,
        "landscape cards keep badges clear of controls")
      card.landscape = false
      card.entry = {id:"episode-b",type:"Episode",played:false,favorite:true}
      test.verify(!watched.visible && !favorite.visible, "episode hides favorites and clears watched on reuse")
      card.entry = {id:"episode-b",type:"Episode",played:true,favorite:false}
      test.verify(watched.visible && !favorite.visible, "episode flags update independently")
      card.entry = {id:"movie-a",type:"Movie"}
      test.verify(!watched.visible && !favorite.visible, "missing user data clears badges on reuse")
      card.entry = {id:"movie-a",type:"Movie",played:"true",favorite:1}
      test.verify(!watched.visible && !favorite.visible, "non-boolean flags cannot show badges")
      ;["Season","Series","Person"].forEach(function(kind) {
        card.entry = {id:"other",type:kind,isFolder:true,played:true,favorite:true}
        test.verify(watched.visible === (kind!=="Person") && favorite.visible === (kind==="Series"),
          kind + " shows the correct watched and favorite indicators")
      })
      card.entry = {id:"movie-a",type:"Movie",played:true,favorite:true}
      card.library = true
      test.verify(!watched.visible && !favorite.visible, "library tiles never show user indicators")
      var entry = {id:"shared",type:"Movie",played:false,favorite:false}
      state.continueItems = [entry]
      state.nextUpHomeItems = [entry]
      state.libraryItems = [entry]
      state.searchItems = [entry]
      state.sections = [{items:[entry]}]
      state.detailHistory = [{id:"season",children:[entry]}]
      state.detail = Object.assign({}, entry, {userData:{Played:false,IsFavorite:false}})
      state.detail = null
      state.setItemUserData(entry, "favorite", true)
      state.pendingUserData({Played:false,IsFavorite:true}, "")
      test.verify(state.libraryItems[0].favorite && !state.detail, "poster action works without opening details")
      state.detail = Object.assign({}, entry, {userData:{Played:false,IsFavorite:false}})
      state.setUserData("favorite", true)
      state.pendingUserData({Played:false,IsFavorite:true}, "")
      test.verify(state.continueItems[0].favorite && state.nextUpHomeItems[0].favorite
        && state.libraryItems[0].favorite && state.searchItems[0].favorite
        && state.sections[0].items[0].favorite && state.detailHistory[0].children[0].favorite
        && state.detail.userData.IsFavorite, "existing detail action updates all poster snapshots")
      state.setUserData("played", true)
      var stale = state.pendingUserData
      state.applyStatus({configured:true,server:"https://two.example.invalid",userId:"user-b",userName:"B",
        playbackSync:{server:"https://two.example.invalid",version:0},connections:{entries:[]}})
      state.detail = {id:"shared",type:"Movie",played:false,favorite:false,userData:{Played:false,IsFavorite:false}}
      state.libraryItems = [{id:"shared",type:"Movie",played:false,favorite:false}]
      stale({Played:true,IsFavorite:true}, "")
       test.verify(!state.detail.played && !state.libraryItems[0].favorite && !state.userDataLoading,
         "late old-profile result cannot mark the new profile")
       card.visible=false
       episodeDetails.visible=true
       state.detail={id:"episode",type:"Episode",title:"Parent show · S01E01",seriesName:"Parent show",seriesId:"parent",userData:{}}
       var favoriteButton=test.find(episodeDetails,"finarchyDetailFavorite")
       var heading=test.find(episodeDetails,"finarchyDetailHeading")
       // Resolve the cinematic banner and action rows before mapping the click.
       for(var ancestor=heading.parent;ancestor && ancestor!==episodeDetails;ancestor=ancestor.parent)
         if(typeof ancestor.forceLayout==="function")ancestor.forceLayout()
       test.verify(!favoriteButton.visible && episodeDetails.canOpenSeries,"episode details hide Favorite and enable show navigation")
       test.verify(pointer.mouseClick(heading,heading.width/2,heading.height/2,Qt.LeftButton,Qt.NoModifier,0)
         && state.requestedDetailsId==="parent" && state.detail.type==="Series"
         && state.detailHistory.slice(-1)[0].id==="episode","clicking episode heading opens the parent show and preserves Back history")
       test.verify(favoriteButton.visible,"complete show details retain Favorite")
       state.detail={id:"season",type:"Season",isFolder:true,userData:{}}
       test.verify(!favoriteButton.visible && !episodeDetails.canOpenSeries,"season details hide Favorite")
       state.detail={id:"movie",type:"Movie",title:"Movie",userData:{}}
       test.verify(favoriteButton.visible && !episodeDetails.canOpenSeries,"movie details retain Favorite without a show link")
       state.detail={id:"episode",type:"Episode",title:"Unknown parent",userData:{}}
       test.verify(!episodeDetails.canOpenSeries,"episode without a parent identity cannot navigate")
       episodeDetails.visible=false
       library.visible=true
       state.browse({id:"movies",name:"Movies"},false)
       state.pendingLibrary({items:test.pageItems(0,60),total:120},"")
       test.libraryStep=1
     }
   }
   Timer {
     interval: 100; running: test.libraryStep>0; repeat: true
     onTriggered: {
       var grid=test.find(library,"finarchyLibraryGrid")
       var offset=()=>grid.contentY-grid.originY
       if(test.libraryStep===1){
         grid.positionViewAtIndex(18,GridView.Beginning)
         grid.contentY+=35
         test.libraryStep=2
       }else if(test.libraryStep===2){
         var index=grid.indexAt(5,grid.contentY+35),tile=grid.itemAtIndex(index)
         if(!tile||offset()<grid.cellHeight){test.verify(false,"a scrolled-down poster is rendered");test.finish();return}
         test.markedId=tile.entry.id
         var more=test.find(tile,"finarchyPosterMore")
         pointer.mouseClick(more,more.width/2,more.height/2,Qt.LeftButton,Qt.NoModifier,0)
         var popup=tile.data.find(x=>x.objectName==="finarchyPosterMenu")
         test.verify(popup.visible&&popup.itemAt(2).enabled,"watched action opens from a poster while scrolled down")
         popup.itemAt(2).triggered();popup.close()
         test.verify(state.userParams.itemId===test.markedId&&state.userParams.kind==="played","watched action targets the scrolled-to poster")
         grid.contentY+=55
         test.offsetBeforeUpdate=offset()
         state.pendingUserData({Played:true,IsFavorite:false},"")
         test.libraryStep=3
       }else if(test.libraryStep===3){
         test.verify(Math.abs(offset()-test.offsetBeforeUpdate)<1&&state.libraryItems.some(item=>item.id===test.markedId&&item.played),
           "watched badge update preserves the latest scroll position")
         var index=state.libraryItems.findIndex(item=>item.id===test.markedId)
         var badge=test.find(grid.itemAtIndex(index),"finarchyPosterWatched")
         test.verify(badge&&badge.visible,"marked poster shows its watched badge")
         state.setItemUserData(state.libraryItems[index],"favorite",true)
         state.pendingUserData({Played:true,IsFavorite:true},"")
         test.libraryStep=4
       }else if(test.libraryStep===4){
         test.verify(Math.abs(offset()-test.offsetBeforeUpdate)<1&&state.libraryItems.some(item=>item.id===test.markedId&&item.favorite),
           "favoriting also preserves the viewport")
         state.loadLibrary(0,false)
         state.pendingLibrary({items:state.libraryItems.slice(),total:120},"")
         test.libraryStep=5
       }else if(test.libraryStep===5){
         test.verify(Math.abs(offset()-test.offsetBeforeUpdate)<1,"refreshing the same library page preserves scroll")
         test.find(library,"finarchyLibraryNext").clicked()
         state.pendingLibrary({items:test.pageItems(60,60),total:120},"")
         test.libraryStep=6
       }else if(test.libraryStep===6){
         test.verify(offset()<1&&state.libraryStart===60&&state.libraryItems[0].id==="movie-60","pagination still starts at the top")
         grid.positionViewAtIndex(18,GridView.Beginning)
         state.updateLibraryOptions({filter:"unwatched"})
         state.pendingLibrary({items:test.pageItems(0,60),total:120},"")
         test.libraryStep=7
       }else if(test.libraryStep===7){
         test.verify(offset()<1&&state.libraryStart===0&&state.libraryOptions.filter==="unwatched","changing filters still starts at the top")
         grid.positionViewAtIndex(18,GridView.Beginning)
         state.browse({id:"nested",name:"Nested folder"},false)
         state.pendingLibrary({items:test.pageItems(0,60),total:60},"")
         test.libraryStep=8
       }else if(test.libraryStep===8){
         test.verify(offset()<1&&state.libraryPath[1].id==="nested","entering a folder still starts at the top")
         test.finish()
       }
     }
   }
}
