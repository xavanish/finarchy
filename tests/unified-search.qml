import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int step: 0
  property int reads: 0
  property var held
  property var inspected
  readonly property var panel: app.requestsPopup
  readonly property var lookup: panel.mainSearch
  readonly property string term: "Echo & Ridge"
  readonly property string dir: Quickshell.env("FINARCHY_TEST_DIR")
  readonly property string art: Quickshell.env("FINARCHY_TEST_ART")
  function find(item, name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child,name)
      if (found) return found
    }
    return null
  }
  function control(name) { return find(panel.contentItem,name) }
  function main(name) { return find(app.data[0].contentItem,name) }
  function submit(text) {
    var field=main("finarchyMediaSearch")
    field.text=text
    field.accepted()
  }
  function check(ok, label) {
    if (!ok) { console.error("ERROR: "+label+" step "+step); Qt.quit(); return }
    console.log("PASS: "+label)
  }
  function image(i) { return "file://"+(art ? art+"/"+i+".jpg" : dir+"/poster.png") }
  function capture(name) {
    if (Quickshell.env("FINARCHY_TEST_OUTPUT"))
      app.data[0].contentItem.children[0].grabToImage(result=>result.saveToFile(dir+"/"+name+".png"))
  }
  Finarchy.Service {
    id: fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    userId:"one"; server:"https://example.invalid"
    userName:"demo"; seerrScope:"a".repeat(64)
    function call(method, params, callback) {
      if (method !== "search") return
      test.reads++
      var items = [{id:"local",type:"Movie",name:"Echoes",tmdbId:20,images:[test.image(1)],year:2024},
                   {id:"unknown",type:"Movie",name:"Echo Ridge",images:[test.image(2)],year:1994}]
      if (params.query === "TV & film") {test.held=callback;return}
      if (params.query === "Empty") items=[]
      if (params.start) items=[{id:"later",type:"Movie",name:"Echo Ridge",tmdbId:19,images:[]}]
      callback({items:items,total:items.length ? 3 : 0,nextStart:params.start+items.length},null)
    }
    function inspect(item) { test.inspected=item }
  }
  Finarchy.App { id:app; service:fixture; opened:true }
  Timer {
    interval:120;running:true;repeat:true
    onTriggered:{
      var panel=test.panel, lookup=test.lookup
      if (panel.busy || lookup.loading) return
      var page=test.main("finarchySearchResults"), grid=test.main("finarchySearchGrid")
      switch(test.step) {
      case 0:
        test.submit(test.term)
        break
      case 1:
        test.check(grid.count===2 && !lookup.included && !lookup.requested && !panel.busy,"Jellyfin-only until opted in")
        test.main("finarchyIncludeSeerr").clicked()
        break
      case 2:
        test.check(panel.visible && lookup.signingInFor===test.term && !lookup.included,"sign-in precedes query sharing")
        test.control("seerrAddress").text=Quickshell.env("FINARCHY_TEST_SEERR")
        test.control("seerrPassword").text="sample"
        test.control("seerrConnect").clicked()
        break
      case 3:
        test.check(!panel.visible && lookup.ready && lookup.more && lookup.requested===test.term,"sign-in returns to the combined search")
        test.check(page.extraTitles.length===3 && grid.count===5 && page.extraTitles[0].kind==="tv","Jellyfin first, match by type and ID, keep unknown IDs and remove remote repeats")
        test.check(test.main("finarchyMediaSearch").placeholderText.includes("Seerr"),"main field signals dual search")
        test.main("finarchyMediaCard").activated()
        test.check(test.inspected.id==="local","library poster retains Jellyfin details")
        for (var i=0;i<3;i++) {
          var card=page.extraTitles[i]
          test.main("seerrPoster_"+card.kind+"_"+card.mid).artSource=test.image(3+i)
        }
        break
      case 4:
        test.capture("combined")
        break
      case 5:
        test.main("seerrPoster_tv_19").activated()
        test.check(panel.visible && panel.fromSearch && test.control("seerrCatalog").current.kind==="tv" && !panel.review,"Seerr poster opens details without playback or submission")
        test.control("seerrRequest").clicked()
        break
      case 6:
        test.check(panel.review && panel.review.seasons.join(",")==="2","unified TV search still requires eligible-season confirmation")
        test.control("seerrClose").clicked()
        break
      case 7:
        test.check(!panel.visible && !panel.review && grid.count===5,"close returns to the same results")
        test.main("finarchyAllSeerr").clicked()
        test.control("seerrNextPage").clicked()
        break
      case 8:
        test.check(panel.page===2 && panel.rows.length===1 && lookup.rows.length===5,"Seerr paging is independent")
        panel.close()
        fixture.searchMedia(test.term,true)
        break
      case 9:
        test.check(grid.count===5 && page.extraTitles.length===2 && page.extraTitles[0].kind==="tv","later Jellyfin pages replace only the matching movie")
        test.held=lookup.revision
        fixture.updateSearchOptions({type:"movies"})
        break
      case 10:
        test.check(lookup.revision===test.held && page.extraTitles.length===2 && !page.extraTitles.some(c=>c.kind==="tv"),"media filter applies without another Seerr read")
        test.submit("TV & film")
        break
      case 11:
        test.check(fixture.searchBusy && grid.count===1 && lookup.ready,"Seerr results arrive independently of Jellyfin")
        test.held(null,"Library unavailable")
        test.check(fixture.searchError && grid.count===1,"Jellyfin error leaves Seerr results usable")
        test.submit("Outage")
        break
      case 12:
        test.check(lookup.error.includes("503") && grid.count===2 && !fixture.searchError,"Seerr failure leaves Jellyfin results usable")
        test.held=test.reads
        test.main("finarchyRetrySeerr").clicked()
        break
      case 13:
        test.check(lookup.error.includes("503") && test.reads===test.held,"retry only the failed source")
        test.submit("Empty")
        lookup.sync()
        test.check(panel.operation==="titleSearch","first request is in flight")
        test.submit("Outage")
        test.submit(test.term)
        break
      case 14:
        test.check(lookup.ready && lookup.requested===test.term && grid.count===5,"ignore old responses and coalesce queued searches")
        test.submit("Empty")
        lookup.sync()
        lookup.toggle()
        break
      case 15:
        test.check(!lookup.included && !lookup.rows.length && !lookup.requested && !lookup.error,"turning off Seerr discards late results")
        test.submit(test.term)
        break
      case 16:
        test.check(!lookup.included && !lookup.requested && grid.count===2,"signed-in session alone does not share queries")
        test.main("finarchyIncludeSeerr").clicked()
        break
      case 17:
        test.check(lookup.ready && grid.count===5,"reuse current authenticated session")
        page.width=420
        page.height=380
        test.step=30;return
      case 30:
        test.check(page.compactFilters && grid.height>100 && grid.contentHeight>grid.height,"narrow combined search keeps scrollable results")
        test.capture("narrow")
        test.step=40;return
      case 40:
        test.main("finarchyFilterToggle").clicked()
        test.step=31;return
      case 31:
        test.check(page.filtersOpen && grid.height>100 && grid.headerItem.height>100 && grid.atYBeginning,"filters open at the top and scroll with results on short displays")
        fixture.homeView()
        break
      case 32:
        test.check(lookup.included && !lookup.rows.length && !lookup.requested,"Home clears search results but keeps the active session choice")
        test.main("finarchyRequestsButton").clicked()
        break
      case 33:
        test.check(panel.visible && panel.mode==="discover" && panel.shelves.length===5,"Home opens discovery after signing in through unified search")
        panel.close()
        test.submit("Empty")
        break
      case 34:
        test.check(lookup.ready && !grid.count && !lookup.more && !lookup.error,"no results in either source")
        test.submit("Expired")
        test.step=18;return
      case 18:
        test.check(!panel.user && !lookup.included && !!lookup.error && grid.count===2,"expiry returns to private Jellyfin search")
        test.main("finarchyIncludeSeerr").clicked()
        break
      case 19:
        test.control("seerrClose").clicked()
        test.submit(test.term)
        test.main("finarchyIncludeSeerr").clicked()
        break
      case 20:
        test.control("seerrPassword").text="sample"
        test.control("seerrConnect").clicked()
        break
      case 21:
        test.check(lookup.ready,"explicit reconnect restores results")
        test.main("finarchyAllSeerr").clicked()
        test.control("seerrNextPage").clicked()
        test.check(panel.operation==="browse","second page still in flight")
        panel.close()
        panel.open()
        test.step=41;return
      case 41:
        test.check(panel.mode==="discover" && !panel.query && !panel.rows.length && panel.shelves.length===5 && lookup.ready,
                   "reopening after cancelled paging loads discovery without reviving the search")
        panel.close()
        test.submit("Empty")
        lookup.sync()
        fixture.userId="two"
        fixture.seerrScope="b".repeat(64)
        test.step=22;return
      case 22:
        test.check(!lookup.included && !panel.user && !lookup.rows.length && !lookup.error,"account switch destroys in-flight search and opt-in")
        console.log("UNIFIED_SEARCH_DONE")
        Qt.quit()
      }
      test.step++
    }
  }
  Timer {interval:14000;running:true;onTriggered:{console.error("ERROR: unified search timeout step "+test.step);Qt.quit()}}
}
