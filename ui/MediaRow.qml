import QtQuick
import qs.Commons
import "theme" as Commons
import qs.Ui

Column {
  id: root
  property string heading: ""
  property var entries: []
  property string pageRow: ""
  property string pageParentId: ""
  property bool inViewport: true
  property bool loadArtwork: true
  readonly property int homeGeneration: pageRow && service ? service._homeGeneration || 0 : 0
  // Keep the original media objects (including nested artwork and tracks).
  // Only append indices to the view, so existing delegates survive each page.
  readonly property var posters: []
  readonly property var seenTitles: new Set()
  ListModel { id: posterSlots }
  function appendPosters(items, merge) {
    var slots = []
    for (var item of items) {
      if (pageRow) {
        var key = titleKey(item)
        if (merge && seenTitles.has(key)) continue
        seenTitles.add(key)
      }
      slots.push({slot: posters.length})
      posters.push(item)
    }
    if (slots.length) posterSlots.append(slots)
    return slots.length
  }
  property int pageStart: 0
  property int pageGeneration: 0
  property bool hasMore: false
  property bool pageBusy: false
  property bool pageFailed: false
  property bool advancePending: false
  readonly property real endX: Math.max(0, strip.contentWidth - strip.width)
  readonly property real stepX: Math.max(1, strip.width * 0.8)
  readonly property bool canPage: hasMore && visible && width > 0 && !!service && service.configured
    && !service.loading && typeof service.loadHomePage === "function"

  function resetPages() {
    if (!entries) return
    pageGeneration++
    posterSlots.clear()
    // Retiring delegates may live until the next frame. Don't rebind their
    // entries to a replacement array while the model is being cleared.
    posters.length = 0
    seenTitles.clear()
    appendPosters(entries, false)
    pageBusy = pageFailed = advancePending = false
    // The grouped Latest and filtered suggestion previews don't share a
    // cursor with the paged lists. Start at zero and merge by title ID.
    pageStart = pageRow === "nextUp" ? Number((service && service.nextUpHomeCount) || entries.length)
      : pageRow === "continue" ? entries.length : 0
    hasMore = pageRow === "recent" || (!!pageRow && Math.max(pageStart, entries.length) >= 12)
    strip.contentX = 0
    prefetch.restart()
  }
  onHomeGenerationChanged: resetPages()
  onEntriesChanged: resetPages()
  onPageRowChanged: resetPages()
  onPageParentIdChanged: resetPages()
  onCanPageChanged: if (canPage) prefetch.restart()
  onInViewportChanged: if (inViewport) prefetch.restart()
  Component.onCompleted: resetPages()

  function titleKey(entry) {
    var id = (pageRow === "recent" || pageRow === "nextUp") && entry.seriesId ? entry.seriesId : entry.id
    return String(id).replace(/-/g, "").toLowerCase()
  }
  function loadPage() {
    if (!canPage || pageBusy) return
    pageBusy = true
    pageFailed = false
    var generation = pageGeneration
    service.loadHomePage(pageRow, pageParentId, pageStart, function(result, error) {
      if (!root || generation !== root.pageGeneration) return
      root.pageBusy = false
      if (error || !result || !Array.isArray(result.items)) {
        root.pageFailed = true
        root.advancePending = false
        return
      }
      root.hasMore = result.hasMore === true && result.nextStart > root.pageStart
      root.pageStart = result.nextStart
      var added = root.appendPosters(result.items, true)
      if (added) strip.forceLayout()
      if (root.advancePending) strip.contentX = Math.min(root.endX, strip.contentX + root.stepX)
      root.advancePending = false
      if (added) prefetch.restart()
    })
  }
  function backward() {
    advancePending = false
    strip.contentX = Math.max(0, strip.contentX - stepX)
  }
  function forward() {
    var target = strip.contentX + stepX
    if ((target > endX || pageFailed) && canPage) {
      advancePending = true
      loadPage()
    } else {
      strip.contentX = Math.min(endX, target)
    }
  }
  Keys.onLeftPressed: backward()
  Keys.onRightPressed: forward()
  Timer {
    id: prefetch
    interval: 80
    onTriggered: {
      if (root.canPage && root.inViewport && !root.pageFailed
          && root.endX - strip.contentX < strip.width * 0.4) root.loadPage()
    }
  }
  property bool libraries: false
  property bool landscape: false
  property var service: null
  property bool showResume: false
  readonly property var resumeEntry: showResume && service ? entries.find(entry =>
    entry.positionTicks > 0 && !entry.isFolder && ["Movie", "Episode", "Video", "MusicVideo"].includes(entry.type)) || null : null
  readonly property string posterSize: service && service.clientSettings ? service.clientSettings.posterSize || "Normal" : "Normal"
  readonly property real posterScale: posterSize === "Small" ? 0.85 : posterSize === "Large" ? 1.2 : 1
  signal selected(var entry)
  spacing: Style.space(10)
  Row {
    width: parent.width
    spacing: Style.space(8)
    Text {
      width: Math.max(0, parent.width - Style.space(120) - pageStatus.width - (pageStatus.visible ? parent.spacing : 0))
      text: root.heading
      textFormat: Text.PlainText
      color: Commons.Color.foreground
      font.family: Style.fontFamily
      font.pixelSize: Style.space(19)
      font.bold: true
      elide: Text.ElideRight
    }
    DetailText {
      id: pageStatus
      visible: root.pageBusy || root.pageFailed
      width: visible ? Math.min(Style.space(root.pageFailed ? 205 : 78), parent.width * 0.45) : 0
      horizontalAlignment: Text.AlignRight
      text: root.pageFailed ? qsTr("Load failed. Press › to retry.") : qsTr("Loading…")
      color: root.pageFailed ? Commons.Color.urgent : Commons.Color.muted
      anchors.verticalCenter: parent.verticalCenter
    }
    Button {
      objectName: "finarchyRowPrevious"
      text: "‹"
      bordered: true
      enabled: strip.contentX > 0 || root.advancePending
      opacity: enabled ? 1 : 0.4
      Accessible.name: qsTr("Previous titles")
      focusable: true
      onClicked: root.backward()
    }
    Button {
      objectName: "finarchyRowNext"
      text: "›"
      bordered: true
      enabled: strip.contentX < root.endX || root.canPage
      opacity: enabled ? 1 : 0.4
      Accessible.name: qsTr("Next titles")
      focusable: true
      onClicked: root.forward()
    }
  }
  Rectangle {
    objectName: "finarchyResumeCard"
    visible: !!root.resumeEntry
    width: parent.width
    height: Style.space(66)
    radius: Style.space(6)
    color: Qt.alpha(Commons.Color.accent, 0.12)
    Row {
      anchors { fill: parent; margins: Style.space(10) }
      spacing: Style.space(12)
      Column {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, parent.width - resumeButton.width - parent.spacing)
        DetailText {
          width: parent.width
          text: root.resumeEntry ? root.resumeEntry.seriesName || root.resumeEntry.name || root.resumeEntry.title : ""
          font.bold: true
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }
        DetailText {
          objectName: "finarchyResumeInfo"
          width: parent.width
          readonly property var entry: root.resumeEntry || ({})
          readonly property string timeLeft: entry.minutesLeft === 1 ? qsTr("1 minute left")
            : entry.minutesLeft > 1 ? qsTr("%1 minutes left").arg(entry.minutesLeft) : ""
          text: [entry.episodeCode || "", timeLeft].filter(Boolean).join(" · ")
          color: Commons.Color.muted
          wrapMode: Text.NoWrap
          elide: Text.ElideRight
        }
      }
      Button {
        id: resumeButton
        objectName: "finarchyResumeButton"
        anchors.verticalCenter: parent.verticalCenter
        text: qsTr("▶ Resume")
        bordered: true
        enabled: !!root.resumeEntry
        onClicked: root.service.play(root.resumeEntry, false)
      }
    }
  }
  Text {
    visible: posterSlots.count === 0 && !root.pageBusy && !root.pageFailed
    text: "Nothing recently added."
    color: Commons.Color.muted
    font.family: Style.fontFamily
    font.pixelSize: Style.space(13)
  }
  ListView {
    id: strip
    objectName: "finarchyRowStrip"
    width: parent.width
    height: posterSlots.count ? Style.space(root.libraries ? 180 : root.landscape ? 198 : 284 * root.posterScale) : 0
    orientation: ListView.Horizontal
    spacing: Style.space(16)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    model: posterSlots
    onContentXChanged: if (root.canPage && !root.pageBusy) prefetch.restart()
    onWidthChanged: if (root.canPage) prefetch.restart()
    delegate: MediaCard {
      required property int slot
      artworkActive:root.visible && root.loadArtwork
      entry: root.posters[slot]
      library: root.libraries
      landscape: root.libraries || root.landscape
      service: root.service
      onActivated: root.selected(entry)
    }
  }
}
