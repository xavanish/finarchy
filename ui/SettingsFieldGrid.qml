import QtQuick
import QtQuick.Layouts
import qs.Commons

Item {
  id: root
  objectName: "finarchySettingsFieldGrid"
  required property var descriptors
  required property var values
  readonly property int count: fields.count
  readonly property int columns: width >= Style.space(740) ? 2 : 1
  readonly property real columnWidth: (layout.width - (columns - 1) * layout.columnSpacing) / columns
  signal fieldChanged()
  implicitHeight: layout.implicitHeight
  visible: count > 0

  function itemAt(index) { return fields.itemAt(index) }

  GridLayout {
    id: layout
    width: Math.min(root.width, Style.space(root.columns === 2 ? 1020 : 620))
    columns: root.columns
    uniformCellWidths: true
    rowSpacing: Style.space(12)
    columnSpacing: Style.space(12)
    Repeater {
      id: fields
      model: root.descriptors
      ProfilePolicyField {
        required property var modelData
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        Layout.columnSpan: multiline ? layout.columns : 1
        descriptor: modelData
        originalValue: root.values[modelData.key]
        onChangedChanged: root.fieldChanged()
        onOriginalValueChanged: root.fieldChanged()
      }
    }
  }
}
