import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

Column {
  id:root
  required property var controller
  readonly property var service:controller.service
  property var results:[]
  property bool searched:false
  spacing:Style.space(12)
  Controls.TextField { id:name; width:parent.width; text:root.controller.entry.name||root.controller.entry.title||""; placeholderText:qsTr("Title") }
  Controls.TextField { id:year; width:parent.width; text:root.controller.entry.year?String(root.controller.entry.year):""; placeholderText:qsTr("Year (optional)") }
  Controls.TextField { id:imdb; width:parent.width; placeholderText:qsTr("IMDb ID (optional)") }
  Controls.TextField { id:tmdb; width:parent.width; placeholderText:qsTr("TMDB ID (optional)") }
  Controls.TextField { id:tvdb; width:parent.width; placeholderText:qsTr("TVDB ID (optional)") }
  Controls.CheckBox { id:replaceImages; text:qsTr("Replace all images when applying identification"); checked:false }
  Button {
    text:qsTr("Search")
    bordered:true
    enabled:!root.service.actionLoading
    onClicked:{
      if(year.text!==""&&!isFinite(Number(year.text))){root.service.actionError=qsTr("Enter a valid year.");return}
      var ids={}
      if(imdb.text.trim())ids.Imdb=imdb.text.trim()
      if(tmdb.text.trim())ids.Tmdb=tmdb.text.trim()
      if(tvdb.text.trim())ids.Tvdb=tvdb.text.trim()
      root.searched=true
      root.service.actionRequest("identify.search",{name:name.text,year:year.text?Number(year.text):null,providerIds:ids},function(result){root.results=result.results||[]})
    }
  }
  DetailText { width:parent.width; visible:root.searched&&root.results.length===0&&!root.service.actionLoading; text:qsTr("No identification matches were returned.") }
  Repeater {
    model:root.results
    Column {
      required property var modelData
      width:parent.width
      spacing:Style.space(6)
      DetailText { width:parent.width; font.bold:true; text:(modelData.Name||"")+" · "+(modelData.ProductionYear||"")+" · "+(modelData.SearchProviderName||"") }
      DetailText { width:parent.width; text:modelData.Overview||"" }
      DetailText { width:parent.width; text:JSON.stringify(modelData.ProviderIds||{}) }
      Button {
        text:qsTr("Use this match")
        bordered:true
        enabled:!root.service.actionLoading
        onClicked:{
          var result=modelData,images=replaceImages.checked
          root.controller.confirm(qsTr("Apply this identification and replace the item's metadata? Images will be replaced only if you selected that option."),function(){root.controller.mutate("identify.apply",{result:result,replaceImages:images},false,"")})
        }
      }
    }
  }
}
