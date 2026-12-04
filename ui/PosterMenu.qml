import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons

Controls.Menu {
  id: root
  objectName: "finarchyPosterMenu"
  required property var service
  required property var entry
  property var commands: []
  property var resolvedEntry: entry
  property bool loading: false
  property string error: ""
  property int generation: 0
  readonly property bool userActions: !loading && error === ""
    && resolvedEntry && ["Movie", "Episode", "Series", "Season"].indexOf(resolvedEntry.type) !== -1
  readonly property bool favoriteAction: userActions
    && ["Movie", "Series"].indexOf(resolvedEntry.type) !== -1
  implicitWidth: Style.space(250)
  palette.window: Commons.Color.popups.background
  palette.text: Commons.Color.foreground
  palette.highlight: Commons.Color.accent
  palette.highlightedText: Commons.Color.background
  background: Rectangle { color: Commons.Color.popups.background; border.color: Commons.Color.muted; radius: Style.cornerRadius }
  onAboutToShow: {
    commands = []
    resolvedEntry = entry
    loading = true
    error = ""
    var request = ++generation
    service.loadItemMenu(entry, function(result, failure) {
      if (!root || request !== root.generation) return
      root.loading = false
      if (failure) { root.error = failure; return }
      root.resolvedEntry = result.item || root.entry
      root.commands = result.commands || []
    })
  }
  onClosed: generation += 1
  Controls.MenuItem {
    objectName: "posterAction_favorite"
    visible: root.favoriteAction
    height: visible ? implicitHeight : 0
    enabled: root.favoriteAction && !root.service.userDataLoading
    text: root.resolvedEntry.favorite === true ? qsTr("Remove from favorites") : qsTr("Add to favorites")
    onTriggered: root.service.setItemUserData(root.resolvedEntry, "favorite", root.resolvedEntry.favorite !== true)
  }
  Controls.MenuItem {
    objectName: "posterAction_watched"
    visible: root.userActions
    height: visible ? implicitHeight : 0
    enabled: root.userActions && !root.service.userDataLoading && root.resolvedEntry.played !== true
    text: qsTr("Mark as watched")
    onTriggered: root.service.setItemUserData(root.resolvedEntry, "played", true)
  }
  Controls.MenuItem {
    objectName: "posterAction_unwatched"
    visible: root.userActions
    height: visible ? implicitHeight : 0
    enabled: root.userActions && !root.service.userDataLoading && root.resolvedEntry.played === true
    text: qsTr("Mark as unwatched")
    onTriggered: root.service.setItemUserData(root.resolvedEntry, "played", false)
  }
  Controls.MenuItem {
    visible: root.loading || root.error !== "" || root.commands.length === 0
    height: visible ? implicitHeight : 0
    enabled: false
    contentItem: DetailText {
      width: root.width - Style.space(24)
      text: root.loading ? qsTr("Loading actions…") : root.error || qsTr("No actions available")
      color: root.error ? Commons.Color.urgent : Commons.Color.muted
    }
  }
  Instantiator {
    model: root.commands
    delegate: Controls.MenuItem {
      id: command
      required property var modelData
      objectName: "posterAction_" + modelData.id
      contentItem: DetailText { text: modelData.label; wrapMode: Text.NoWrap; color: command.highlighted ? Commons.Color.background : Commons.Color.foreground }
      onTriggered: root.service.beginItemAction(root.resolvedEntry, modelData.id)
    }
    onObjectAdded: (index, object) => root.insertItem(index + 4, object)
    onObjectRemoved: (index, object) => root.removeItem(object)
  }
}
