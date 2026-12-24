import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int checks: 0
  property int step: 0
  property var pending
  readonly property string path: Quickshell.env("FINARCHY_TEST_DIR")
  function verify(ok, message) {
    if (!ok) throw new Error(message)
    ++checks
    console.log("SPOTLIGHT_OK: " + message)
  }
  function find(item, name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child, name)
      if (found) return found
    }
    return null
  }
  function movie(id) {
    return {id:id, name:"The Last Horizon", title:"The Last Horizon", type:"Movie", year:2026,
      images:[], landscapeImages:["file://" + path + "/Images/Thumb?test", "file://" + path + "/Images/Backdrop?test"]}
  }
  function verifyFrame(hero, label) {
    var image = hero.front.picture
    verify(image.paintedWidth > 0 && Math.abs(image.paintedWidth / image.paintedHeight - 16/9) < 0.01
      && image.paintedHeight <= hero.height + 1 && image.paintedWidth <= hero.width + 1
      && image.x >= -1 && image.y >= -1 && Math.abs(image.x + image.width - hero.width) < 1
      && image.scale === 1 && hero.front.scale === 1, label + " preserves the entire 16:9 backdrop")
  }
  Finarchy.Service {
    id: state
    backendEnabled: false; configured: true; windowOpen: true
    userId:"one"; server:"https://example.invalid"
    property var requests: []
    property string inspected: ""
    property string resumed: ""
    function inspect(item) { inspected = item.id }
    function play(item, fromStart) { if (!fromStart) resumed = item.id }
    function call(method, params, callback) {
      if (method === "details") requests.push({id:params.itemId, smart:params.spotlight, reply:callback})
      if (method === "homePage") callback({items:[], nextStart:0, hasMore:false},"")
    }
  }
  FloatingWindow {
    visible:true; implicitWidth:1200; implicitHeight:840
    Finarchy.Home { id: home; width:1200; height:840; service:state }
  }
  Component.onCompleted: {
    var episode = Object.assign(test.movie("e"), {type:"Episode",seriesId:"abc",seriesName:"The Outer Shore"})
    state.sections = [
      {id:"001",name:"Live",recentlyAdded:false,items:[test.movie("bad")]},
      {id:"002",name:"Films",items:[test.movie("1"),test.movie("2")]},
      {id:"003",name:"Series",items:[episode,episode]}
    ]
  }
  Timer {
    interval: 1000; running: true; repeat: true
    onTriggered: {
      try {
        var hero = test.find(home,"finarchySpotlight")
        if (test.step === 0) {
          test.verify(hero && hero.height > 240 && hero.picks.length === 3, "round-robin excludes Live TV and repeated episodes")
          test.verify(!hero.front && !hero.pick.art && !hero.title.landscapeImages, "waiting for private artwork never loads the list URL")
          test.verify(!hero.inlineArt("https://example.invalid/art?api_key=fixture","jpeg"),"network artwork rejected even with an older helper")
          test.verify(state.requests.length === 1 && state.requests[0].id === "1" && state.requests[0].smart, "analyzes only the visible title")
          state.requests.shift().reply({id:"1",type:"Movie",runtimeTicks:75000000000,officialRating:"PG",
            logo:"data:image/png;base64,"+Quickshell.env("FINARCHY_TEST_AVATAR"),
            backdrop:"data:image/jpeg;base64,"+Quickshell.env("FINARCHY_TEST_BANNER"),
            frame:{top:0.05,bottom:0.57,focus:0.24,left:0.8},
            overview:"Two explorers follow a mysterious signal beyond the edge of the known world. A final message from home forces them to choose between discovery and the journey back.",
            genres:["Adventure","Sci-Fi"],trailers:[{Url:"file:///bad"},{Url:"https://example.invalid/trailer"}]},"")
          test.verify(hero.trailer === "https://example.invalid/trailer" && hero.metadata.includes("125 min"), "metadata and web trailer belong to the visible movie")
          test.find(hero,"spotlightPause").clicked()
          test.verify(state.spotlightPaused && !hero.motion,"pause stops motion")
          test.find(hero,"spotlightPlay").clicked()
          test.find(hero,"spotlightDetails").clicked()
          test.verify(state.resumed === "1" && state.inspected === "1","play and details use the featured movie")
        } else if (test.step === 1) {
          var art = hero.front.picture
          test.verify(String(art.source).startsWith("data:image/jpeg;base64,") && art.width > art.fit,
            "selected alternative uses more of the banner than the fallback")
          test.verify(art.y + 0.05*art.height >= -1 && art.y + 0.57*art.height <= hero.height + 1,
            "the crop protects the full face band")
          test.verify(test.find(hero,"spotlightLogo").visible && !test.find(hero,"spotlightTitle").visible,
            "a decoded Jellyfin logo replaces title text")
          hero.grabToImage(result=>{
            result.saveToFile(test.path+"/wide.png")
            home.width = 380
          })
        } else if (test.step === 2) {
          test.verify(hero.compact && hero.width === 380,"compact layout follows window width")
          test.verifyFrame(hero, "compact layout")
          hero.grabToImage(result=>result.saveToFile(test.path+"/compact.png"))
        } else if (test.step === 3) {
          home.width = 2536
          home.height = 1390
          test.find(hero,"spotlightNext").clicked()
          test.verify(hero.title.id === "abc" && !hero.trailer, "next selects the series without carrying the movie trailer")
          test.verify(test.find(hero,"spotlightTitle").visible,"missing logo restores text immediately")
        } else if (test.step === 4) {
          var nav = test.find(hero,"spotlightNavigation")
          test.verify(!hero.front,"no prior title or authenticated URL appears while the series loads")
          test.verify(nav.y > hero.height / 2 && nav.y + nav.height <= hero.height,
            "navigation stays together at the bottom after enlarging a compact window")
          test.pending = state.requests.shift()
          test.verify(test.pending.id === "abc","series metadata requested by series ID")
          hero.move(-1)
          test.pending.reply({id:"abc",overview:"Series"},"")
          test.verify(hero.info.overview.startsWith("Two explorers"),"late detail response cannot replace current summary")
          hero.move(-1)
          test.verify(hero.title.id === "2","previous wraps to last title")
        } else if (test.step === 5) {
          test.verify(state.requests.length === 1,"returning to a cached item does not refetch")
          state.requests.shift().reply({id:"2",backdrop:"data:image/jpeg;base64,"+Quickshell.env("FINARCHY_TEST_BANNER")},"")
        } else if (test.step === 6) {
          test.verifyFrame(hero, "maximized layout")
          hero.grabToImage(result=>result.saveToFile(test.path+"/maximized.png"))
          hero.reset()
        } else if (test.step === 7) {
          var late = state.requests.shift()
          state.userId = "two"
          late.reply({id:"2",overview:"Previous user"},"")
          test.verify(!hero.info.overview,"account changes invalidate old metadata")
          state.applySettings({showSpotlight:false})
          test.verify(!test.find(home,"finarchySpotlight"),"compact Home setting removes the banner")
          state.clientSettings = {showRecent:false}
          state.applySettings({showSpotlight:true})
          test.verify(!test.find(home,"finarchySpotlight"),"hidden Recently added stays private")
          console.log("SPOTLIGHT_DONE checks="+test.checks)
          Qt.quit()
        }
        ++test.step
      } catch (e) { console.error("Spotlight failed: "+e); Qt.exit(1) }
    }
  }
}
