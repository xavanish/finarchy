import QtQuick
import qs.Commons
import "theme" as Commons

Column {
  id: root
  required property var values
  property var preferredOrder: []
  spacing: Style.space(12)
  function label(key) {
    if (key === "Id") return qsTr("User ID")
    return key.replace(/([a-z0-9])([A-Z])/g, "$1 $2").replace(/([A-Z])([A-Z][a-z])/g, "$1 $2")
  }
  function display(value) {
    if (value === null || value === undefined) return qsTr("Not provided by Jellyfin")
    if (typeof value === "boolean") return value ? qsTr("Yes") : qsTr("No")
    if (Array.isArray(value) && value.length === 0) return qsTr("None")
    if (typeof value === "object") return JSON.stringify(value, null, 2)
    return String(value) || qsTr("Not set")
  }
  Repeater {
    model: Object.keys(root.values || {}).sort(function(a,b) {
      var ai = root.preferredOrder.indexOf(a), bi = root.preferredOrder.indexOf(b)
      if (ai < 0) ai = root.preferredOrder.length
      if (bi < 0) bi = root.preferredOrder.length
      return ai !== bi ? ai - bi : a.localeCompare(b)
    })
    Column {
      required property var modelData
      width: root.width
      spacing: Style.space(3)
      DetailText { text: root.label(modelData); color: Commons.Color.muted; font.pixelSize: Style.space(12) }
      TextEdit {
        objectName: "profileValue_" + modelData
        width: parent.width
        text: root.display(root.values[modelData])
        textFormat: TextEdit.PlainText
        readOnly: true
        selectByMouse: true
        wrapMode: TextEdit.Wrap
        color: Commons.Color.foreground
        font.family: Style.fontFamily
        font.pixelSize: Style.space(14)
      }
    }
  }
}
