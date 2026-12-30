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
  function target(key) {
    for (let i=0; i<count; ++i) {
      const field = itemAt(i)
      if (field && field.descriptor.key === key) return field.editor
    }
    return null
  }
  function summary(patch) {
    function display(value) {
      if (Array.isArray(value)) return qsTr("%1 entries").arg(value.length)
      if (typeof value === "boolean") return value ? qsTr("On") : qsTr("Off")
      return value == null || value === "" ? qsTr("Unset") : String(value).slice(0,100)
    }
    let text = ""
    for (let i=0; i<count; ++i) {
      const field = itemAt(i), key = field.descriptor.key
      if (Object.hasOwnProperty.call(patch,key))
        text += "\n• " + field.label + ": " + display(values[key]) + " → " + display(patch[key])
    }
    return text
  }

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
