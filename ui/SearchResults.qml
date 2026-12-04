import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Item {
  id:root
  objectName:"finarchySearchResults"
  required property var service
  readonly property bool compactFilters:width<Style.space(700)
  property bool narrowFiltersOpen:false
  readonly property bool filtersOpen:!compactFilters || narrowFiltersOpen
  readonly property real scale:service.clientSettings.posterSize==="Small"?0.85:service.clientSettings.posterSize==="Large"?1.2:1
  Column {
    id:heading;width:parent.width;spacing:Style.space(8)
    Row {
      spacing:Style.space(12)
      Button{text:qsTr("Home");bordered:true;onClicked:root.service.homeView()}
      Button{objectName:"finarchyFilterToggle";visible:root.compactFilters;text:qsTr("Sort / filter");bordered:true;onClicked:root.narrowFiltersOpen=!root.narrowFiltersOpen}
    }
    DetailText{width:parent.width;text:qsTr("Search: %1").arg(root.service.searchQuery);font.pixelSize:Style.space(22)}
    BrowseControls{width:parent.width;includeEpisodes:false;visible:root.filtersOpen;options:root.service.searchOptions;onUpdated:patch=>root.service.updateSearchOptions(patch)}
    DetailText{width:parent.width;text:root.service.searchBusy?qsTr("Searching…"):root.service.searchError || (root.service.searchTotal?(root.service.searchTotal===1?qsTr("1 result"):qsTr("%1 results").arg(root.service.searchTotal)):qsTr("No matching movie or TV-show titles."));color:root.service.searchError?Commons.Color.urgent:Commons.Color.muted}
    DetailText{objectName:"finarchySearchPlaybackError";width:parent.width;visible:!!root.service.lastError;text:String(root.service.lastError || "");color:Commons.Color.urgent}
    Button{visible:!!root.service.searchError;text:qsTr("Retry");bordered:true;onClicked:root.service.searchMedia(root.service.searchQuery,root.service.searchItems.length>0)}
  }
  GridView {
    id:grid;objectName:"finarchySearchGrid"
    anchors{left:parent.left;right:parent.right;top:heading.bottom;topMargin:Style.space(16);bottom:parent.bottom}
    clip:true;cellWidth:Style.space(174*root.scale);cellHeight:Style.space(304*root.scale)
    model:root.service.searchItems
    boundsBehavior:Flickable.StopAtBounds
    Controls.ScrollBar.vertical:Controls.ScrollBar{}
    FastScroll{flickable:grid}
    delegate:MediaCard {
      required property var modelData
      service:root.service;entry:modelData
      onActivated:root.service.inspect(modelData)
    }
    footer:Item {
      width:grid.width;height:loadMore.visible?Style.space(64):0
      Button{
        id:loadMore;objectName:"finarchySearchMore"
        visible:root.service.searchNextStart<root.service.searchTotal
        enabled:!root.service.searchBusy
        text:root.service.searchBusy?qsTr("Loading…"):qsTr("Load more results")
        bordered:true;onClicked:root.service.searchMedia(root.service.searchQuery,true)
      }
    }
  }
}
