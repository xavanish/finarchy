import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui

Item {
  id:root
  objectName:"finarchyLibrary"
  required property var service
  readonly property bool compactFilters:width<Style.space(700)
  property bool narrowFiltersOpen:false
  readonly property bool filtersOpen:!compactFilters || narrowFiltersOpen
  readonly property var preferences:service.clientSettings || ({})
  readonly property real scale:preferences.posterSize==="Small"?0.85:preferences.posterSize==="Large"?1.2:1
  property string displayedPage:""
  function updateGrid() {
    var page=JSON.stringify([service.server,service.userId,service.libraryPath.map(folder=>folder.id),service.libraryStart,service.libraryOptions])
    // Capture the live viewport before replacing the array-backed model. A
    // watched/favorite update changes the array without changing the page.
    var offset=displayedPage===page ? Math.max(0,grid.contentY-grid.originY) : 0
    displayedPage=page
    grid.model=service.libraryItems
    grid.forceLayout()
    if(offset>0)
      grid.contentY=grid.originY+Math.min(offset,Math.max(0,grid.contentHeight-grid.height))
    else
      grid.positionViewAtBeginning()
  }
  Component.onCompleted: updateGrid()
  Column {
    id:heading;width:parent.width;spacing:Style.space(10)
    Row {
      spacing:Style.space(12)
      Button{text:qsTr("Back");bordered:true;onClicked:root.service.browse(null,true)}
      Button{text:qsTr("Home");bordered:true;onClicked:root.service.homeView()}
      Button{text:qsTr("Refresh");bordered:true;enabled:!root.service.libraryBusy;onClicked:root.service.loadLibrary(root.service.libraryStart,false)}
      Button{objectName:"finarchyFilterToggle";visible:root.compactFilters;text:qsTr("Sort / filter");bordered:true;onClicked:root.narrowFiltersOpen=!root.narrowFiltersOpen}
    }
    DetailText{width:parent.width;text:root.service.libraryPath.length?root.service.libraryPath[root.service.libraryPath.length-1].name:"";font.pixelSize:Style.space(22)}
    BrowseControls {
      width:parent.width;visible:root.filtersOpen;options:root.service.libraryOptions
      onUpdated:patch=>root.service.updateLibraryOptions(patch)
    }
    DetailText {
      width:parent.width
      text:root.service.libraryBusy?qsTr("Loading…"):root.service.libraryError || (root.service.libraryItems.length?qsTr("%1–%2 of %3").arg(root.service.libraryStart+1).arg(Math.min(root.service.libraryStart+60,root.service.libraryTotal)).arg(root.service.libraryTotal):qsTr("No matching items. Try changing the filters."))
      color:root.service.libraryError?Commons.Color.urgent:Commons.Color.muted
    }
    DetailText{objectName:"finarchyLibraryPlaybackError";width:parent.width;visible:!!root.service.lastError&&root.service.lastError!==root.service.libraryError;text:String(root.service.lastError || "");color:Commons.Color.urgent}
    Button{visible:!!root.service.libraryError;text:qsTr("Retry");bordered:true;enabled:!root.service.libraryBusy;onClicked:root.service.loadLibrary(root.service.libraryRequestedStart,false)}
    Flow {
      width:parent.width;spacing:Style.space(12)
      Button{objectName:"finarchyLibraryPrevious";text:qsTr("Previous page");bordered:true;enabled:!root.service.libraryBusy&&root.service.libraryStart>0;onClicked:root.service.loadLibrary(Math.max(0,root.service.libraryStart-60),false)}
      Button{objectName:"finarchyLibraryNext";text:qsTr("Next page");bordered:true;enabled:!root.service.libraryBusy&&root.service.libraryStart+60<root.service.libraryTotal;onClicked:root.service.loadLibrary(root.service.libraryStart+60,false)}
    }
  }
  GridView {
    id:grid;objectName:"finarchyLibraryGrid"
    anchors{left:parent.left;right:parent.right;top:heading.bottom;topMargin:Style.space(16);bottom:parent.bottom}
    clip:true;cellWidth:Style.space(174*root.scale);cellHeight:Style.space(304*root.scale)
    boundsBehavior:Flickable.StopAtBounds
    Controls.ScrollBar.vertical:Controls.ScrollBar{}
    FastScroll{flickable:grid}
    delegate:MediaCard {
      required property var modelData
      service:root.service;entry:modelData
      onActivated:root.service.inspect(modelData)
    }
  }
  Connections {
    target:root.service
    function onLibraryItemsChanged(){root.updateGrid()}
  }
}
