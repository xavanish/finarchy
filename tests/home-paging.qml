import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int checks: 0
  function verify(ok, label) {
    if (!ok) throw new Error(label)
    checks++
    console.log("PAGE_OK: " + label)
  }
  function find(item, name) {
    if (item.objectName === name) return item
    for (var child of item.children || []) {
      var found = find(child, name)
      if (found) return found
    }
    return null
  }
  function movies(start, count) {
    return Array.from({length: count}, (_, i) => ({
      id: String(start + i), name: "Movie " + (start + i), type: "Movie", images: []
    }))
  }
  Finarchy.Service {
    id: state
    backendEnabled: false
    configured: true
    windowOpen: true
    userId: "viewer"
    server: "https://example.invalid"
    property var requests: []
    function call(method, params, callback) {
      if (method === "homePage") requests.push({params: params, reply: callback})
    }
  }
  FloatingWindow {
    visible: true
    implicitWidth: 850
    implicitHeight: 720
    Finarchy.Home { id: home; width: 2600; height: 550; service: state }
  }
  Component.onCompleted: {
    var preview = test.movies(0, 11)
    preview.push({id: "episode", seriesId: "11", name: "Episode", type: "Episode"})
    state.sections = [
      {id: "001", name: "Movies", items: preview},
      {id: "002", name: "Shows", items: test.movies(100, 4)},
      {id: "004", name: "Archive", items: []},
      {id: "003", name: "Live", recentlyAdded: false, items: []}
    ]
  }
  Timer {
    interval: 450; running: true
    onTriggered: {
      try {
        var movies = test.find(home, "finarchyRecent_001")
        var shows = test.find(home, "finarchyRecent_002")
        var strip = test.find(movies, "finarchyRowStrip")
        var next = test.find(movies, "finarchyRowNext")
        var prev = test.find(movies, "finarchyRowPrevious")
        var first = state.requests.shift()
        test.verify(first && first.params.parentId === "001" && first.params.start === 0 && !state.requests.length,
          "a screen wider than twelve posters fetches the first library page without a click")
        test.verify(!test.find(home, "finarchyRecent_003"), "Live TV has no recently added row")
        var firstCard = strip.itemAtIndex(0)
        first.reply({items: test.movies(0, 48), nextStart: 48, hasMore: true}, "")
        test.verify(firstCard && strip.itemAtIndex(0) === firstCard && firstCard.entry.id === "0",
          "prefetch keeps existing poster delegates and their artwork")
        test.verify(movies.posters.length === 48 && movies.posters[11].id === "episode" &&
          movies.posters[12].id === "12" && strip.contentX === 0, "grouped preview and first page overlap only once")
        next.clicked()
        test.verify(strip.contentX > 0 && shows.posters.length === 4, "right arrow moves only the selected strip")
        for (var i = 0; i < 10 && !movies.pageBusy; i++) next.clicked()
        var left = strip.contentX
        next.clicked()
        test.verify(state.requests.length === 1 && state.requests[0].params.start === 48, "arrows coalesce requests at the page boundary")
        state.requests.shift().reply(null, "temporary failure")
        test.verify(movies.pageFailed && strip.contentX === left && strip.count === 48, "failed page keeps all loaded posters and scroll position")
        next.clicked()
        state.requests.shift().reply({items: test.movies(48, 48), hasMore: true, nextStart: 96}, "")
        test.verify(strip.count === 96 && strip.contentX > left, "retry advances through the boundary without snapping to the beginning")
        prev.clicked()
        test.verify(Math.abs(strip.contentX - left) < 2, "previous arrow returns to the preceding position")
        for (i = 0; i < 15 && !movies.pageBusy; i++) next.clicked()
        var last = state.requests.shift()
        test.verify(last.params.start === 96, "third page continues beyond the original preview")
        last.reply({items: test.movies(96, 7), hasMore: false, nextStart: 103}, "")
        for (i = 0; i < 5; i++) next.clicked()
        test.verify(strip.count === 103 && !next.enabled && !state.requests.length && strip.atXEnd, "last title is reachable and the row stops at the actual end")
        strip.forceLayout()
        test.verify(strip.itemAtIndex(102).entry.id === "102", "last visible card resolves the correct appended title")
        test.find(shows, "finarchyRowNext").clicked()
        var pending = state.requests.shift()
        test.verify(pending.params.parentId === "002", "a short grouped preview can still request the rest of its library")
        state._homeGeneration++
        pending.reply({items: test.movies(200, 3), nextStart: 3, hasMore: false}, "")
        test.verify(shows.posters.length === 4 && !shows.pageBusy, "a late page cannot repopulate a refreshed Home")
        var archive = test.find(home, "finarchyRecent_004")
        test.find(archive, "finarchyRowNext").clicked()
        state.requests.shift().reply({items: test.movies(300, 5), nextStart: 5, hasMore: false}, "")
        test.verify(archive.posters.length === 5 && test.find(archive, "finarchyRowStrip").height > 0,
          "an empty Latest preview can still show older library titles")
        console.log("HOME_PAGING_DONE checks=" + test.checks)
        Qt.quit()
      } catch (error) {
        console.error("Paging test failed: " + error)
        Qt.exit(1)
      }
    }
  }
}
