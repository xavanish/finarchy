import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import "settings" as Settings
import "HomeLayout.js" as HomeLayout
import "SettingLabels.js" as Labels

Controls.TextField {
  id: search
  objectName: "settingsSearch"
  required property var profile
  required property var sections
  required property string scope
  required property real availableHeight
  signal chosen(int tab, string key)
  placeholderText: qsTr("Find a setting (Ctrl+F)")
  Accessible.name: placeholderText
  maximumLength: 80
  selectByMouse: true
  implicitHeight: Style.space(40)
  padding: Style.space(10)
  color: Commons.Color.foreground
  placeholderTextColor: Commons.Color.settings.subtle
  background: Rectangle {
    radius: Style.space(8)
    color: Commons.Color.settings.surface
    border.color: search.activeFocus ? Commons.Color.accent : Commons.Color.settings.border
  }
  onScopeChanged: clear()
  onProfileChanged: clear()
  readonly property var matches: {
    const query = text.trim().toLowerCase()
    if (!query || !profile) return []
    const words = query.split(/\s+/)
    const results = []
    function add(tab, key, label, aliases) {
      const section = sections[tab]
      const context = tab < 4 ? qsTr("Jellyfin account") : qsTr("This device")
      const terms = [label, section, context, aliases, tab === 7 ? "captions" : ""].join(" ").toLowerCase()
      if (words.every(word => terms.includes(word)))
        results.push({tab, key, label, detail: section + " · " + context})
    }
    sections.forEach((name, tab) => add(tab, "", name, tab === 0 ? "profile avatar" : ""))
    if (profile.clientSettings && !profile.clientSettingsError) {
      for (const field of profile.clientSettingsFields || []) {
        if (field.key === "continueFirst" && HomeLayout.custom(profile.clientSettings)) continue
        add(field.section, field.key, Labels.label(field),
            field.key === "subtitleLanguages" ? "Greek priority ell eng English" : field.help || "")
      }
      add(5, "homeOrder", qsTr("Home row order"), "move reorder")
      add(9, "clearArtCache", qsTr("Clear artwork cache"), "images")
    }
    add(7, "subtitleTiming", qsTr("Timing and second subtitle"), "dual double delay sync session")
    if (profile.canEdit === true)
      for (const field of profile.configurationFields || [])
        add(3, field.key, Labels.label(field), "")
    return results
  }
  function choose(index) {
    const result = matches[index]
    if (!result || !enabled) return
    clear()
    chosen(result.tab, result.key)
  }
  onMatchesChanged: list.currentIndex = matches.length ? 0 : -1
  onAccepted: choose(list.currentIndex)
  Keys.onDownPressed: if (matches.length) list.incrementCurrentIndex()
  Keys.onUpPressed: if (matches.length) list.decrementCurrentIndex()
  Keys.onEscapePressed: event => { event.accepted = !!text; clear() }
  Rectangle {
    visible: search.activeFocus && !!search.text.trim()
    y: search.height
    width: search.width
    height: Math.min(search.availableHeight, Style.space(320), Math.max(Style.space(52),list.contentHeight+4))
    color: Commons.Color.popups.background
    border.color: Commons.Color.settings.border
    Settings.DetailText {
      anchors.centerIn: parent
      visible: !search.matches.length
      text: qsTr("No matching settings")
    }
    ListView {
      id: list
      anchors.fill: parent
      anchors.margins: 2
      clip: true
      model: search.matches
      delegate: Settings.Button {
        required property int index
        required property var modelData
        width: ListView.view.width
        focusable: false
        leftAlign: true
        selected: ListView.isCurrentItem
        text: modelData.label + "\n" + modelData.detail
        onClicked: search.choose(index)
      }
    }
  }
}
