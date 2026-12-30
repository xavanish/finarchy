import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

Column {
  id: root
  required property var controller
  readonly property var service: controller.service
  property var results: []
  property bool searched: false
  spacing: Style.space(12)
  DetailText { text: qsTr("Available subtitle tracks"); font.bold: true }
  Repeater {
    model: root.service.actionData.tracks || []
    Column {
      required property var modelData
      width: parent.width
      spacing: Style.space(6)
      DetailText { width: parent.width; text: modelData.label }
      Button {
        visible: modelData.external === true
        text: qsTr("Delete subtitle")
        bordered: true
        enabled: !root.service.actionLoading
        onClicked: {
          var index=modelData.index
          root.controller.confirm(qsTr("Delete this external subtitle file from Jellyfin? This cannot be undone."),function(){root.controller.mutate("subtitles.delete",{index:index},true,"subtitles.get")})
        }
      }
    }
  }
  DetailText { width: parent.width; text: qsTr("Embedded subtitle tracks are part of the video file and cannot be deleted separately.") }
  Flow {
    width: parent.width; spacing: Style.space(8)
    Button { text: qsTr("Ελληνικά"); bordered:true; onClicked:language.text="ell" }
    Button { text: qsTr("English"); bordered:true; onClicked:language.text="eng" }
  }
  Controls.TextField {
    id: language; width: parent.width; text:"ell"; placeholderText:qsTr("Three-letter language code: ell, eng, …"); maximumLength:3
    onTextChanged: { root.searched=false; root.results=[] }
  }
  Controls.CheckBox { id: forced; text:qsTr("Forced subtitle (for uploads)") }
  Controls.CheckBox { id: hearing; text:qsTr("Hearing impaired (for uploads)") }
  Flow {
    width: parent.width
    spacing: Style.space(8)
    Button { text:qsTr("Upload subtitles…"); bordered:true; enabled:!root.service.actionLoading; onClicked:root.controller.pickFile("subtitles",{language:language.text,forced:forced.checked,hearingImpaired:hearing.checked}) }
    Button {
      text:qsTr("Search subtitle providers")
      bordered:true
      enabled:!root.service.actionLoading && /^[a-zA-Z]{3}$/.test(language.text)
      onClicked: {
        var code=language.text
        root.results=[]; root.searched=false
        root.service.actionRequest("subtitles.search",{language:code.toLowerCase()},function(result){
          if (!root || code!==language.text) return
          root.searched=true
          root.results=result.results||[]
        })
      }
    }
  }
  DetailText { width:parent.width; visible:root.searched&&root.results.length===0&&!root.service.actionLoading; text:qsTr("No subtitles were returned by the configured providers.") }
  Repeater {
    model:root.results
    Column {
      required property var modelData
      width:parent.width
      spacing:Style.space(6)
      DetailText { width:parent.width; text:(modelData.Name||"") + "\n" + [modelData.ProviderName,modelData.Format,modelData.ThreeLetterISOLanguageName,modelData.Comment].filter(v=>!!v).join(" · ") }
      Button {
        text:qsTr("Download subtitle")
        bordered:true
        enabled:!root.service.actionLoading
        onClicked:{var id=modelData.Id;root.controller.confirm(qsTr("Download this subtitle to the Jellyfin server?"),function(){root.controller.mutate("subtitles.download",{subtitleId:id},true,"subtitles.get")})}
      }
    }
  }
}
