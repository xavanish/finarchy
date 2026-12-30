import QtQuick
import QtQuick.Layouts
import qs.Commons
import "theme" as Commons
import "settings" as Settings
import "HomeLayout.js" as HomeLayout

Column {
  id: root
  objectName:"finarchyHomeOrder"
  required property var original
  property var rows: HomeLayout.order(original)
  readonly property var firstButton: cards.count && cards.itemAt(0) ? cards.itemAt(0).downButton : null
  readonly property bool dirty: JSON.stringify(rows)!==JSON.stringify(HomeLayout.order(original))
  spacing: Style.space(8)
  onOriginalChanged: reset()
  function reset() { rows=HomeLayout.order(original) }
  function move(index,step) {
    var next=index+step
    if(index<0 || index>=rows.length || next<0 || next>=rows.length)return
    var values=rows.slice(),key=values[index];values.splice(index,1);values.splice(next,0,key);rows=values
  }
  DetailText { width: parent.width; text: qsTr("Home row order"); font.weight: Font.DemiBold }
  DetailText { width: parent.width; text: qsTr("Move rows below, then save your Home settings. Hidden rows keep their position."); color: Commons.Color.settings.subtle }
  Repeater {
    id: cards
    model: root.rows
    Settings.Card {
      id: card
      readonly property alias downButton: down
      required property string modelData
      required property int index
      readonly property string rowTitle: HomeLayout.title(modelData)
      width: root.width
      padding: Style.space(16)
      radius: Style.space(10)

      RowLayout {
        width: parent.width
        spacing: Style.space(8)
        DetailText {
          Layout.fillWidth: true
          Layout.minimumWidth: 0
          text: card.rowTitle
          wrapMode: Text.Wrap
          font.weight: Font.Medium
          color: Commons.Color.settings.text
        }
        Settings.Button {
          objectName: "homeMoveUp_" + card.modelData
          text: qsTr("Move up")
          Accessible.name: qsTr("Move %1 up").arg(card.rowTitle)
          bordered: true
          enabled: card.index > 0
          onClicked: root.move(card.index, -1)
        }
        Settings.Button {
          id: down
          objectName: "homeMoveDown_" + card.modelData
          text: qsTr("Move down")
          Accessible.name: qsTr("Move %1 down").arg(card.rowTitle)
          bordered: true
          enabled: card.index < root.rows.length - 1
          onClicked: root.move(card.index, 1)
        }
      }
    }
  }
}
