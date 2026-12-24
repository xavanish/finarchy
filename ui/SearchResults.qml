import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Item {
  id:root
  objectName:"finarchySearchResults"
  required property var service
  required property var panel
  readonly property var lookup: panel.mainSearch
  readonly property bool compactFilters:width<Style.space(700)
  property bool narrowFiltersOpen:false
  readonly property bool filtersOpen:!compactFilters || narrowFiltersOpen
  readonly property real posterScale:service.clientSettings.posterSize==="Small"?0.85:service.clientSettings.posterSize==="Large"?1.2:1
  readonly property var extraTitles: {
    if (!lookup.ready) return []
    var seen = new Set()
    for (var item of service.searchItems) {
      if (item.tmdbId) seen.add((item.type === "Movie" ? "movie:" : "tv:") + item.tmdbId)
    }
    var type = service.searchOptions.type
    return lookup.rows.filter(card => {
      if ((type === "movies" && card.kind !== "movie") || (type === "shows" && card.kind !== "tv")) return false
      var key = card.kind + ":" + card.mid
      if (seen.has(key)) return false
      seen.add(key)
      return true
    })
  }
  component Action: Button {
    bordered: true
    focusable: true
  }
  Flow {
    id:heading;width:parent.width;spacing:Style.space(8)
    Action{text:qsTr("Home");onClicked:root.service.homeView()}
    Action{
      objectName:"finarchyFilterToggle"
      visible:root.compactFilters
      text:qsTr("Sort / filter")
      onClicked:{
        root.narrowFiltersOpen=!root.narrowFiltersOpen
        Qt.callLater(grid.positionViewAtBeginning)
      }
    }
    Action {
      objectName: "finarchyIncludeSeerr"
      text: (root.lookup.included ? "✓ " : "+ ") + qsTr("Include Seerr")
      tooltipText: qsTr("Send this and future main searches to Seerr until turned off or Finarchy closes")
      selected: root.lookup.included
      enabled: root.lookup.included || (!root.service.serverBusy && (!!root.panel.user || !root.panel.busy))
      onClicked: root.lookup.toggle()
    }
    Action {
      objectName: "finarchyAllSeerr"
      visible: root.lookup.ready && (!!root.lookup.rows.length || root.lookup.more)
      text: qsTr("See all on Seerr ›")
      enabled: !root.panel.busy && !root.service.serverBusy
      onClicked: root.panel.showSearch(null)
    }
  }
  GridView {
    id:grid;objectName:"finarchySearchGrid"
    anchors{left:parent.left;right:parent.right;top:heading.bottom;topMargin:Style.space(10);bottom:parent.bottom}
    clip:true;cellWidth:Style.space(174*root.posterScale);cellHeight:Style.space(304*root.posterScale)
    model: root.service.searchItems.concat(root.extraTitles)
    boundsBehavior:Flickable.StopAtBounds
    // GridView puts the header above item zero. Follow its changing origin
    // while at the top, without pulling readers back from a lower row.
    property real previousTop: 0
    onOriginYChanged: {
      if (!moving && contentY <= previousTop + 1) contentY = originY
      previousTop = originY
    }
    Controls.ScrollBar.vertical:Controls.ScrollBar{}
    FastScroll{flickable:grid}
    header: Column {
      width: grid.width - Style.space(10)
      spacing: Style.space(8)
      bottomPadding: Style.space(12)
      DetailText {
        width:parent.width
        text:qsTr("Search: %1").arg(root.service.searchQuery)
        font.pixelSize:Style.space(22)
        maximumLineCount: 2
        elide: Text.ElideRight
      }
      BrowseControls{width:parent.width;includeEpisodes:false;visible:root.filtersOpen;options:root.service.searchOptions;onUpdated:patch=>root.service.updateSearchOptions(patch)}
      Flow {
        width: parent.width
        spacing: Style.space(12)
        DetailText {
          text: "Jellyfin · " + (root.service.searchBusy ? qsTr("Searching…") : root.service.searchTotal===1 ? qsTr("1 result") : qsTr("%1 results").arg(root.service.searchTotal))
          color: Commons.Color.muted
        }
        DetailText {
          visible: root.lookup.included && !root.lookup.error
          color: Commons.Color.accent
          text: root.lookup.loading ? qsTr("Seerr · Searching…")
              : qsTr("Seerr · %1 additional").arg(root.extraTitles.length) + (root.lookup.more ? qsTr(" · More pages") : "")
        }
      }
      DetailText {
        width:parent.width
        visible: root.filtersOpen && root.lookup.included
        text: qsTr("Sorting and watch status apply to Jellyfin. Media type filters both sources.")
        color: Commons.Color.muted
        font.pixelSize: Style.space(12)
      }
      DetailText {
        width:parent.width
        visible: !grid.count && !root.service.searchBusy && !root.service.searchError && !root.lookup.loading && !root.lookup.error
        text: !root.lookup.included ? qsTr("No matches in Jellyfin. Select Include Seerr to search for a title to request.")
              : root.lookup.more ? qsTr("No matches on this page. See all on Seerr to browse more results.")
              : qsTr("No matching movie or TV-show titles.")
      }
      DetailText {
        width:parent.width
        visible: root.lookup.included && !!root.panel.sessionWarning
        text: root.panel.sessionWarning
        color: Commons.Color.urgent
      }
      DetailText{width:parent.width;visible:!!root.service.searchError;text:root.service.searchError;color:Commons.Color.urgent}
      DetailText{
        objectName:"finarchySearchPlaybackError"
        width:parent.width
        visible:!!root.service.lastError
        text:String(root.service.lastError || "")
        color:Commons.Color.urgent
        onTextChanged: if (text) Qt.callLater(grid.positionViewAtBeginning)
      }
      Action{visible:!!root.service.searchError;text:qsTr("Retry Jellyfin");onClicked:root.service.searchMedia(root.service.searchQuery,root.service.searchItems.length>0)}
      DetailText {
        width:parent.width
        visible: !!root.lookup.error
        color: Commons.Color.urgent
        text: "Seerr · " + root.lookup.error
      }
      Action {
        objectName: "finarchyRetrySeerr"
        visible: !!root.lookup.error && root.lookup.included
        text: qsTr("Retry Seerr")
        onClicked: root.lookup.refresh()
      }
    }
    delegate: Loader {
      id: tile
      required property var modelData
      sourceComponent: modelData.kind ? remoteCard : localCard
      Component {
        id: localCard
        MediaCard {
          service:root.service;entry:tile.modelData
          onActivated:root.service.inspect(entry)
          SeerrBadge {
            x: Style.space(6)
            y: Style.space(231 * root.posterScale - 32)
            label: root.lookup.included ? "Jellyfin" : ""
          }
        }
      }
      Component {
        id: remoteCard
        SeerrPoster {
          width: Style.space(154 * root.posterScale)
          card: tile.modelData
          selected: false
          showRequestable: true
          enabled: !root.panel.busy && !root.service.serverBusy
          artSource: root.visible && !root.panel.visible ? root.panel.art(card.poster, false) : ""
          onActivated: root.panel.showSearch(card)
          SeerrBadge {
            x: Style.space(7)
            y: Style.space(7)
            label: "Seerr"
          }
        }
      }
    }
    footer:Item {
      width:grid.width;height:loadMore.visible?Style.space(64):0
      Button{
        id:loadMore;objectName:"finarchySearchMore"
        visible:root.service.searchNextStart<root.service.searchTotal
        enabled:!root.service.searchBusy
        text:root.service.searchBusy?qsTr("Loading…"):qsTr("Load more from Jellyfin")
        bordered:true;onClicked:root.service.searchMedia(root.service.searchQuery,true)
      }
    }
  }
}
