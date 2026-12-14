import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Rectangle {
  id: root
  required property var descriptor
  property var originalValue
  readonly property var friendlyLabels: ({AudioLanguagePreference:qsTr("Audio language"),SubtitleLanguagePreference:qsTr("Subtitle language"),SubtitleMode:qsTr("Show subtitles"),RememberSubtitleSelections:qsTr("Remember subtitle selections"),RememberAudioSelections:qsTr("Remember audio selections"),PlayDefaultAudioTrack:qsTr("Prefer the default audio track"),EnableNextEpisodeAutoPlay:qsTr("Play the next episode automatically")})
  readonly property string label: descriptor.label || friendlyLabels[descriptor.key] || descriptor.key.replace(/([a-z0-9])([A-Z])/g,"$1 $2").replace(/([A-Z])([A-Z][a-z])/g,"$1 $2")
  readonly property string initialText: descriptor.kind === "list" || descriptor.kind === "schedules"
    ? JSON.stringify(originalValue === undefined ? null : originalValue,null,2)
    : originalValue === undefined || originalValue === null ? "" : String(originalValue)
  readonly property bool changed: !descriptor.locked && !!control.item && control.item.modified
  readonly property bool multiline: descriptor.kind === "list" || descriptor.kind === "schedules"
  readonly property bool stacked: multiline || width < Style.space(descriptor.kind === "boolean" ? 230 : 390)
  readonly property string help: descriptor.help ? String(descriptor.help) : descriptor.locked ? qsTr("Protected for your current account / server-managed state.")
    : descriptor.kind === "schedules" ? qsTr('JSON array of schedules: [{"DayOfWeek":"Everyday","StartHour":0,"EndHour":24}]. Overnight periods need two entries. Empty array means no schedule restriction.')
    : descriptor.kind === "list" ? qsTr('JSON array of strings, for example ["value"]. Use library/channel UUIDs for folder/channel lists; [] clears the list. Block Unrated Items accepts Movie, Trailer, Series, Music, Book, LiveTvChannel, LiveTvProgram, ChannelContent, Other.')
    : descriptor.kind === "integer" && descriptor.nullable === true ? qsTr("Leave blank for no rating limit.")
    : /LanguagePreference$/.test(descriptor.key) ? qsTr("Language code: ell = Greek, eng = English. Leave empty for no preference.") : ""
  implicitHeight: (stacked ? labels.implicitHeight + control.height + Style.space(12) : Math.max(labels.implicitHeight,control.height)) + Style.space(32)
  radius: Style.space(10)
  color: Commons.Color.settings.surface
  border.color: root.changed ? Commons.Color.settings.highlight : Commons.Color.settings.border
  function collect() { return control.item.collectValue() }
  function reset() { if(control.item) control.item.resetValue() }
  Column {
    id: labels
    x: Style.space(16)
    y: root.stacked ? Style.space(16) : (root.height-height)/2
    width: Math.max(1,root.width-Style.space(root.stacked ? 32 : 48)-(root.stacked ? 0 : control.width))
    spacing: Style.space(6)
    DetailText { width: parent.width; text: root.label; wrapMode: Text.Wrap; font.weight: Font.Medium; color: Commons.Color.settings.text }
    DetailText { width: parent.width; visible: text !== ""; text: root.help; wrapMode: Text.Wrap; color: Commons.Color.settings.subtle; font.pixelSize: Style.space(12) }
  }
  Loader {
    id: control
    x: root.width-width-Style.space(16)
    y: root.stacked ? labels.y+labels.height+Style.space(12) : (root.height-height)/2
    width: root.descriptor.kind === "boolean" ? Style.space(44) : root.stacked ? Math.max(1,root.width-Style.space(32)) : Math.min(Style.space(200),root.width*0.42)
    sourceComponent: root.descriptor.kind === "boolean" ? booleanInput : root.descriptor.kind === "enum" ? enumInput : root.descriptor.kind === "list" || root.descriptor.kind === "schedules" ? jsonInput : textInput
  }
  Component {
    id: booleanInput
    Controls.Switch {
      id: box
      objectName: "policyField_" + root.descriptor.key
      Accessible.name: root.label
      enabled: !root.descriptor.locked
      checked: root.originalValue === true
      implicitHeight: Style.space(36); padding: 0
      readonly property bool modified: checked !== (root.originalValue === true)
      function collectValue() { return checked }
      function resetValue() { checked = root.originalValue === true }
      indicator: Rectangle {
        y: (box.height-height)/2; width: Style.space(42); height: Style.space(24); radius: height/2
        color: box.checked ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground,0.18)
        opacity: box.enabled ? 1 : 0.4
        border.color: box.activeFocus ? Commons.Color.foreground : "transparent"
        Rectangle { x: Style.space(box.checked ? 21 : 3); y: Style.space(3); width: Style.space(18); height: width; radius: width/2; color: box.checked ? Commons.Color.settings.actionText : Commons.Color.settings.text }
      }
    }
  }
  Component {
    id: textInput
    Controls.TextField {
      objectName: "policyField_" + root.descriptor.key
      Accessible.name: root.label
      enabled: !root.descriptor.locked
      text: root.initialText
      font.family: "sans-serif"; font.pixelSize: Style.space(14)
      color: Commons.Color.foreground
      implicitHeight: Style.space(40); padding: Style.space(10)
      background: Rectangle { radius: Style.space(7); color: Qt.alpha(Commons.Color.foreground,0.04); border.color: parent.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground,0.14) }
      selectByMouse: true; maximumLength: 512
      placeholderText: root.descriptor.nullable ? qsTr("Not set") : ""
      readonly property bool modified: text !== root.initialText
      function resetValue() { text = root.initialText }
      function collectValue() {
        if(root.descriptor.key === "subtitleLanguages") {
          var codes = text.split(",").map(code => code.trim().toLowerCase())
          if(codes.join(", ").length > 80 || codes.some(code => !/^[a-z]{2,3}$/.test(code)))
            throw new Error(qsTr("Enter two- or three-letter subtitle codes separated by commas, for example ell, eng (80 characters maximum)."))
          return codes.join(", ")
        }
        if(root.descriptor.kind !== "integer") return text
        if(text.trim() === "" && root.descriptor.nullable) return null
        if(!/^-?\d+$/.test(text.trim()) || Number(text)>(root.descriptor.maximum === undefined ? 2147483647 : root.descriptor.maximum) || Number(text)<(root.descriptor.minimum || 0)) throw new Error(qsTr("Enter an integer between %1 and %2.").arg(root.descriptor.minimum || 0).arg(root.descriptor.maximum === undefined ? 2147483647 : root.descriptor.maximum))
        return Number(text)
      }
    }
  }
  Component {
    id: enumInput
    Controls.ComboBox {
      id: combo
      objectName: "policyField_" + root.descriptor.key
      Accessible.name: root.label
      model: (root.descriptor.choices || []).indexOf(root.originalValue) >= 0 ? root.descriptor.choices : (root.descriptor.choices || []).concat(root.originalValue ? [root.originalValue] : [])
      currentIndex: model.indexOf(root.originalValue)
      implicitHeight: Style.space(40)
      palette.window: Commons.Color.background; palette.base: Commons.Color.background; palette.text: Commons.Color.foreground; palette.button: Commons.Color.background; palette.buttonText: Commons.Color.foreground; palette.highlight: Commons.Color.accent
      background: Rectangle { radius: Style.space(7); color: Qt.alpha(Commons.Color.foreground,0.04); border.color: combo.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground,0.14) }
      readonly property bool modified: currentText !== (root.originalValue || "")
      function collectValue() { return currentText }
      function resetValue() { currentIndex = model.indexOf(root.originalValue) }
      contentItem: DetailText { text: combo.displayText; leftPadding: Style.space(10); rightPadding: combo.indicator.width + combo.spacing; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; wrapMode: Text.NoWrap }
      delegate: Controls.ItemDelegate {
        required property var modelData
        width: combo.width
        contentItem: DetailText { text: String(modelData) }
      }
    }
  }
  Component {
    id: jsonInput
    Controls.TextArea {
      objectName: "policyField_" + root.descriptor.key
      Accessible.name: root.label
      text: root.initialText
      textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap; selectByMouse: true
      font.family: Style.fontFamily; font.pixelSize: Style.space(13); color: Commons.Color.foreground
      padding: Style.space(12)
      background: Rectangle { radius: Style.space(7); color: Qt.alpha(Commons.Color.foreground,0.04); border.color: parent.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground,0.14) }
      implicitHeight: Math.max(Style.space(80),contentHeight+topPadding+bottomPadding)
      readonly property bool modified: text !== root.initialText
      function resetValue() { text = root.initialText }
      function collectValue() {
        var value=JSON.parse(text)
        if(value!==null && !Array.isArray(value)) throw new Error(qsTr("Enter a JSON array or null."))
        return value
      }
    }
  }
}
