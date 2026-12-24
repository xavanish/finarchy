import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as Controls
import qs.Commons
import qs.Ui

Controls.ScrollView {
  id: editor
  required property var panel
  required property var catalogView
  readonly property var allFeeds: ["trending","movies","shows","upcoming","comingTV"]
  property var draft: []
  clip: true
  contentWidth: availableWidth
  function move(index, delta) {
    var next = draft.slice()
    next.splice(index+delta, 0, next.splice(index,1)[0])
    draft = next
  }
  component Edit: Button {
    bordered:true
    focusable:true
    opacity:enabled ? 1 : 0.45
  }
  Column {
    width: editor.availableWidth
    spacing: Style.space(10)
    DetailText { text:qsTr("Discovery rows"); font.bold:true; font.pixelSize:Style.space(20) }
    DetailText {
      width: parent.width
      text: qsTr("Choose at least one row. The first row with titles supplies the featured selection.")
    }
    Repeater {
      model:editor.draft.concat(editor.allFeeds.filter(key=>!editor.draft.includes(key)))
      RowLayout {
        id: row
        required property int index
        required property string modelData
        readonly property bool included:index < editor.draft.length
        width:parent.width
        DetailText {
          Layout.fillWidth:true
          text:(row.included ? (row.index+1)+". " : "") + editor.catalogView.heading(row.modelData)
          opacity:row.included ? 1 : 0.6
        }
        Edit {
          objectName:"seerrUp_"+row.modelData
          text:"↑"
          Accessible.name:qsTr("Move up")
          visible:row.included
          enabled:row.index>0
          onClicked:editor.move(row.index,-1)
        }
        Edit {
          text:"↓"
          Accessible.name:qsTr("Move down")
          visible:row.included
          enabled:row.index+1<editor.draft.length
          onClicked:editor.move(row.index,1)
        }
        Edit {
          objectName:"seerrToggle_"+row.modelData
          text:row.included ? qsTr("Hide") : qsTr("Show")
          enabled:!row.included || editor.draft.length>1
          onClicked:editor.draft=row.included ? editor.draft.filter(key=>key!==row.modelData)
                                              : editor.draft.concat([row.modelData])
        }
      }
    }
    Row {
      spacing:Style.space(8)
      Edit {
        objectName:"seerrSaveRows"
        text:qsTr("Save rows")
        enabled:!editor.panel.busy && editor.draft.length>0
        onClicked:editor.panel.send({op:"personal",list:"feeds",feeds:editor.draft})
      }
      Edit { text:qsTr("Reset"); onClicked:editor.draft=editor.allFeeds.slice() }
    }
  }
}
