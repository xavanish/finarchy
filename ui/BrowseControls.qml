import QtQuick
import qs.Commons
import qs.Ui

Flow {
  id:root
  required property var options
  property bool includeEpisodes:true
  signal updated(var patch)
  spacing:Style.space(12)
  Dropdown {
    id:sortField
    objectName:"finarchyBrowseSort"
    label:qsTr("Sort by");value:root.options.sort || "name"
    width:Style.space(170)
    options:[{value:"name",label:qsTr("Name")},{value:"added",label:qsTr("Date added")},{value:"year",label:qsTr("Release year")},{value:"rating",label:qsTr("Community rating")},{value:"runtime",label:qsTr("Runtime")}]
    onChanged:value=>root.updated({sort:value})
  }
  Dropdown {
    objectName:"finarchyBrowseOrder"
    label:qsTr("Direction");value:root.options.descending?"descending":"ascending"
    width:Style.space(150)
    options:[{value:"ascending",label:qsTr("Ascending")},{value:"descending",label:qsTr("Descending")}]
    onChanged:value=>root.updated({descending:value==="descending"})
  }
  Dropdown {
    objectName:"finarchyBrowseFilter"
    label:qsTr("Watch status");value:root.options.filter || "all"
    width:Style.space(170)
    options:[{value:"all",label:qsTr("All titles")},{value:"unwatched",label:qsTr("Unwatched")},{value:"watched",label:qsTr("Watched")},{value:"favorite",label:qsTr("Favorites")},{value:"resume",label:qsTr("In progress")}]
    onChanged:value=>root.updated({filter:value})
  }
  Dropdown {
    objectName:"finarchyBrowseType"
    label:qsTr("Media type");value:root.options.type || "all"
    width:Style.space(150)
    options:[{value:"all",label:qsTr("All types")},{value:"movies",label:qsTr("Movies")},{value:"shows",label:qsTr("TV shows")}].concat(root.includeEpisodes?[{value:"episodes",label:qsTr("Episodes")}]:[])
    onChanged:value=>root.updated({type:value})
  }
  Item {
    width:reset.implicitWidth;height:sortField.implicitHeight
    Button {
      id:reset;anchors.bottom:parent.bottom
      objectName:"finarchyBrowseReset";text:qsTr("Reset filters");bordered:true
      onClicked:root.updated({sort:"name",descending:false,filter:"all",type:"all"})
    }
  }
}
