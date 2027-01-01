import QtQuick
import qs.Commons
import "theme" as Commons
import qs.Ui
import "HomeLayout.js" as HomeLayout

Item {
  id: root
  required property var service
  property bool requestsOpen: false
  property alias picker: tonight
  Tonight { id:tonight; service:root.service }
  property alias insights: viewing
  ViewingInsights { id:viewing; service:root.service }
  signal shortcutsRequested()
  signal requestsRequested()
  readonly property var preferences: service.clientSettings || ({})
  function nearRow(top,height) {
    return preferences.lazyRows===false || (top<homeScroll.contentY+homeScroll.height+160
      && top+height>homeScroll.contentY-160)
  }
  readonly property bool customLayout: HomeLayout.custom(preferences)
  readonly property var suggestions: service.homeSuggestions || ({})
  function entries(key) {
    if(key==="libraries")return service.sections
    if(key==="continue")return service.continueItems
    if(key==="nextUp")return service.nextUpHomeItems
    if(key==="newEpisodes")return (service.nextUpHomeItems || []).filter(item=>item.newEpisode && !item.played && !item.positionTicks)
    return suggestions[key] || []
  }
  function categoryError(key) {
    return key==="nextUp" ? service.nextUpHomeError : String((suggestions.errors||{})[key]||"")
  }
  function categoryNote(key) {
    return key==="recommended" ? String(suggestions.recommendationNote||"") : ""
  }
  function categoryShown(key) {
    if(preferences[HomeLayout.flags[key]]===false)return false
    if(key==="recent")return service.sections.some(section=>section.recentlyAdded!==false)
    return entries(key).length>0 || categoryError(key)!=="" || categoryNote(key)!==""
  }
  readonly property bool extraRowsShown: HomeLayout.keys.slice(3).filter(key=>key!=="recent").some(key=>categoryShown(key))
  // Sample the grouped previews round-robin so one large library cannot
  // crowd out all the others. Never initiate paging to populate Spotlight.
  readonly property var featured: {
    if (preferences.showRecent === false || !service.showSpotlight || !service.configured) return []
    var libraries = service.sections.filter(section => section.recentlyAdded !== false && section.items)
    // Use at most two visible suggestion sources, with no extra discovery calls.
    if (preferences.smartSpotlight === true) {
      var personal = []
      for (var source of ["recommended", "because"]) {
        if (preferences[HomeLayout.flags[source]] === false) continue
        var candidate = entries(source).find(entry => !entry.played && !entry.positionTicks &&
          (entry.landscapeImages || []).some(url => /\/Images\/(Backdrop|Thumb)\?/i.test(url)))
        if (candidate) personal.push(candidate)
      }
      if (personal.length) libraries.unshift({items:personal})
    }
    var seen = new Set(), picks = []
    for (var i = 0; i < 12 && picks.length < 6; ++i) {
      for (var section of libraries) {
        var item = section.items[i]
        if (!item || !item.id || !["Movie", "Series", "Episode", "Season"].includes(item.type)) continue
        var key = String(item.seriesId || item.id).replace(/-/g, "").toLowerCase()
        if (seen.has(key)) continue
        if (!(item.landscapeImages || []).some(url => /\/Images\/(Backdrop|Thumb)\?/i.test(url))) continue
        var title = item.seriesId && item.seriesName
          ? {id:item.seriesId, name:item.seriesName, title:item.seriesName, type:"Series", isFolder:true} : item
        if (title.type === "Season" || title.type === "Episode") continue
        seen.add(key)
        picks.push({title:{id:title.id, type:title.type, name:title.name, title:title.title,
                          year:title.year, positionTicks:title.positionTicks, isFolder:title.isFolder}})
        if (picks.length === 6) break
      }
    }
    return picks
  }
  Flickable {
    id: homeScroll
    onMovementEnded:if(root.service.homeScrollY!==undefined)root.service.homeScrollY=contentY
    Timer {
      interval:1
      running:(root.service.homeScrollY || 0)>0
      onTriggered:homeScroll.contentY=Math.min(root.service.homeScrollY,Math.max(0,homeScroll.contentHeight-homeScroll.height))
    }
    anchors.fill: parent
    contentWidth: width
    contentHeight: layout.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    FastScroll { flickable: homeScroll }
    Column {
      id: layout
      width: parent.width
      spacing: Style.space(24)
      Item {
        width: parent.width
        height: Math.max(primary.height, social.y + social.height)
        Flow {
          id: primary
          width:Math.min(parent.width,refresh.width+pick.width+historyButton.width+help.width+3*spacing)
          spacing: Style.space(8)
          Button {
            id:refresh
            objectName: "homeRefresh"
            text: root.service.loading ? "Refreshing…" : "Refresh"
            bordered: true
            onClicked: if (!root.service.loading) {root.service.refreshBranding();root.service.refresh()}
          }
          Button {
            id:pick
            objectName:"homeTonight"
            text:qsTr("Pick for tonight")
            enabled:root.service.configured && !root.service.serverBusy
            onClicked:tonight.open()
          }
          Button {
            id:historyButton
            objectName:"homeViewing"
            text:qsTr("My viewing")
            bordered:true
            enabled:root.service.configured && !root.service.serverBusy && !root.service.playing
            onClicked:viewing.open()
          }
          Button {
            id:help
            objectName: "finarchyShortcutHelpButton"
            text: "?"
            tooltipText: qsTr("Shortcuts")
            Accessible.name: tooltipText
            focusable: true
            width: height
            radius: height / 2
            horizontalPadding: 0
            bordered: true
            onClicked: root.shortcutsRequested()
          }
        }
        Row {
          id: social
          anchors.right: parent.right
          y: primary.width + width + spacing > parent.width ? primary.height + spacing : 0
          spacing: Style.space(8)
          Button {
            objectName: "finarchyRequestsButton"
            text: qsTr("Requests")
            bordered: true
            enabled: !root.service.serverBusy
            onClicked: root.requestsRequested()
          }
          Button {
            objectName: "finarchyDownloads"
            visible: !!root.service.downloads && !root.service.temporaryConnectionId
            text: qsTr("Downloads")
            bordered: true
            onClicked: root.service.downloads.show()
          }
        }
      }
      Text {
        visible: root.service.loading && !welcome.visible
        text: "Loading…"
        color: Commons.Color.muted
        font.family: Style.fontFamily
      }
      Rectangle {
        id:welcome
        objectName:"finarchyWelcome"
        visible:!!root.service.loading && !root.service.sections.length && !root.service.continueItems.length && !root.extraRowsShown
        width:parent.width
        height:Style.space(208)
        radius:Style.space(14)
        gradient:Gradient {
          orientation:Gradient.Horizontal
          GradientStop { position:0; color:Qt.tint(Commons.Color.background,Qt.alpha(Commons.Color.accent,0.28)) }
          GradientStop { position:1; color:Commons.Color.background }
        }
        Column {
          anchors.centerIn:parent; width:parent.width-Style.space(40); spacing:Style.space(10)
          DetailText {
            width:parent.width; horizontalAlignment:Text.AlignHCenter
            text:root.service.userName ? qsTr("Welcome back, %1").arg(root.service.userName) : qsTr("Welcome to Finarchy")
            font.bold:true; font.pixelSize:Style.space(26); maximumLineCount:1; elide:Text.ElideRight
          }
          DetailText {
            width:parent.width; horizontalAlignment:Text.AlignHCenter
            text:qsTr("Loading your library · %1").arg(root.service.serverBranding?.name || "Finarchy")
            maximumLineCount:1; elide:Text.ElideRight
          }
        }
      }
      Text {
        width: parent.width
        visible: root.service.lastError !== ""
        text: root.service.lastError
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Commons.Color.urgent
        font.family: Style.fontFamily
      }
      Loader {
        id: spotlight
        width: layout.width
        visible: active
        active: root.featured.length > 0 && width >= Style.space(360)
        sourceComponent: Spotlight {
          service: root.service
          picks: root.featured
          inView: !root.requestsOpen && spotlight.y + height > homeScroll.contentY && spotlight.y < homeScroll.contentY + homeScroll.height
          height: Math.max(Style.space(252), Math.min(Style.space(540), root.height * 0.39, width * 0.39))
        }
      }
      MediaRow {
        objectName: "finarchyContinueFirst"
        loadArtwork:root.nearRow(y,height)
        pageRow: "continue"
        width: parent.width
        visible: !root.customLayout && root.preferences.showContinue !== false && root.preferences.continueFirst === true && root.service.continueItems.length > 0
        service: root.service
        heading: "Continue watching"
        entries: visible ? root.service.continueItems : []
        landscape: true
        showResume: true
        onSelected: entry => root.service.inspect(entry)
      }
      MediaRow {
        objectName: "finarchyNextUpFirst"
        loadArtwork:root.nearRow(y,height)
        pageRow: "nextUp"
        width: parent.width
        visible: !root.customLayout && root.preferences.showNextUp!==false && root.preferences.continueFirst === true && root.service.nextUpHomeItems.length > 0
        service: root.service
        heading: qsTr("Next Up")
        entries: visible ? root.service.nextUpHomeItems : []
        landscape: true
        onSelected: entry => root.service.inspect(entry)
      }
      DetailText {
        objectName: "homeNextUpErrorFirst"
        width: parent.width
        visible: !root.customLayout && root.preferences.showNextUp!==false && root.preferences.continueFirst === true && root.service.nextUpHomeError !== ""
        text: qsTr("Next Up could not be loaded. Refresh Home to try again.")
        color: Commons.Color.urgent
      }
      MediaRow {
        objectName: "finarchyLibrariesRow"
        loadArtwork:root.nearRow(y,height)
        width: parent.width
        visible: !root.customLayout && root.preferences.showLibraries !== false
        service: root.service
        heading: "My libraries"
        entries: root.service.sections
        libraries: true
        onSelected: entry => root.service.browse(entry, false)
      }
      MediaRow {
        objectName: "finarchyContinueAfterLibraries"
        loadArtwork:root.nearRow(y,height)
        pageRow: "continue"
        width: parent.width
        visible: !root.customLayout && root.preferences.showContinue !== false && root.preferences.continueFirst !== true && root.service.continueItems.length > 0
        service: root.service
        heading: "Continue watching"
        entries: visible ? root.service.continueItems : []
        landscape: true
        showResume: true
        onSelected: entry => root.service.inspect(entry)
      }
      MediaRow {
        objectName: "finarchyNextUpAfterContinue"
        loadArtwork:root.nearRow(y,height)
        pageRow: "nextUp"
        width: parent.width
        visible: !root.customLayout && root.preferences.showNextUp!==false && root.preferences.continueFirst !== true && root.service.nextUpHomeItems.length > 0
        service: root.service
        heading: qsTr("Next Up")
        entries: visible ? root.service.nextUpHomeItems : []
        landscape: true
        onSelected: entry => root.service.inspect(entry)
      }
      DetailText {
        objectName: "homeNextUpErrorAfterContinue"
        width: parent.width
        visible: !root.customLayout && root.preferences.showNextUp!==false && root.preferences.continueFirst !== true && root.service.nextUpHomeError !== ""
        text: qsTr("Next Up could not be loaded. Refresh Home to try again.")
        color: Commons.Color.urgent
      }
      Repeater {
        model: root.customLayout ? HomeLayout.order(root.preferences) : HomeLayout.keys.slice(3)
        Column {
          id:category
          required property string modelData
          objectName:"finarchyHomeCategory_"+modelData
          width:layout.width
          spacing:Style.space(12)
          visible:root.categoryShown(modelData)
          MediaRow {
            objectName:"finarchyHomeRow_"+category.modelData
            loadArtwork:root.nearRow(category.y+y,height)
            pageRow: ["continue", "nextUp", "favorites", "unwatched"].includes(category.modelData) ? category.modelData : ""
            width:parent.width
            visible:category.modelData!=="recent"&&root.entries(category.modelData).length>0
            heading:category.modelData==="because" && root.suggestions.becauseTitle
              ? qsTr("Because you watched %1").arg(root.suggestions.becauseTitle) : HomeLayout.title(category.modelData)
            service:root.service
            entries:visible?root.entries(category.modelData):[]
            libraries:category.modelData==="libraries"
            showResume:category.modelData==="continue"
            landscape:["continue","nextUp","newEpisodes"].indexOf(category.modelData)!==-1
            onSelected:entry=>category.modelData==="libraries"?root.service.browse(entry,false):root.service.inspect(entry)
          }
          Repeater {
            model:category.modelData==="recent"?root.service.sections.filter(section=>section.recentlyAdded!==false):[]
            MediaRow {
              required property var modelData
              objectName: "finarchyRecent_" + modelData.id
              loadArtwork:root.nearRow(category.y+y,height)
              pageRow: "recent"
              pageParentId: modelData.id
              inViewport: category.y + y < homeScroll.contentY + homeScroll.height
                && category.y + y + height > homeScroll.contentY
              width:layout.width
              heading:qsTr("Recently added · %1").arg(modelData.name)
              service:root.service
              entries:modelData.items
              onSelected:entry=>root.service.inspect(entry)
            }
          }
          DetailText {
            width:parent.width
            visible:root.categoryError(category.modelData)!==""
            text:HomeLayout.title(category.modelData)+": "+root.categoryError(category.modelData)
            color:Commons.Color.urgent
          }
          DetailText {
            width:parent.width
            visible:root.categoryNote(category.modelData)!==""
            text:root.categoryNote(category.modelData)
            color:Commons.Color.muted
          }
        }
      }
      DetailText {
        visible:root.service.suggestionsBusy===true
        text:qsTr("Loading suggestions…")
        color:Commons.Color.muted
      }
      DetailText {
        width: parent.width
        visible: !root.service.loading && !root.extraRowsShown && (root.customLayout
          ? !HomeLayout.keys.some(key=>root.categoryShown(key))
          : root.preferences.showLibraries === false && root.preferences.showContinue === false && root.preferences.showRecent === false && (root.preferences.showNextUp===false || root.service.nextUpHomeItems.length === 0 && root.service.nextUpHomeError === ""))
        text: qsTr("All Home sections are hidden. Use Profile → All settings → Home to show them again.")
        color: Commons.Color.muted
      }
    }
  }
}
