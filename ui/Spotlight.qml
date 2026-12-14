import QtQuick
import qs.Commons
import qs.Ui
import "theme" as Commons

FocusScope {
  id: hero
  objectName: "finarchySpotlight"
  required property var service
  required property var picks
  required property bool inView
  clip: true
  property int current: 0
  property int revision: 0
  property var summaries: ({})
  readonly property var pick: picks[current] || null
  readonly property var title: pick ? pick.title : ({})
  readonly property var info: summaries[title.id] || ({})
  readonly property int generation: service._homeGeneration
  readonly property bool available: visible && inView && service.windowOpen && service.configured && !service.loading && !!pick
  readonly property bool motion: available && !service.spotlightPaused && Style.duration(300) > 0
  readonly property bool rotating: motion && picks.length > 1 && !pointer.hovered && !activeFocus && Window.active
  readonly property bool compact: width < Style.space(720)
  readonly property int inset: Math.round(Math.min(Style.space(64), width * 0.04))
  readonly property string trailer: info.trailer || ""
  readonly property string metadata: {
    var values = [title.type === "Series" ? qsTr("Series") : qsTr("Movie")]
    if (service.clientSettings.showYears !== false && (info.year || title.year)) values.push(info.year || title.year)
    if (info.rating) values.push(info.rating)
    if (info.minutes) values.push(qsTr("%1 min").arg(info.minutes))
    if (info.genres) values.push(info.genres)
    return values.join("   ·   ")
  }

  function reset() {
    ++revision
    current = 0
    summaries = {}
    if (available) fetch.restart()
  }
  onPicksChanged: reset()
  onGenerationChanged: reset()
  onAvailableChanged: {
    if (available) {
      fetch.restart()
      if (!front || front.subject !== pick) fallback.restart()
    } else {
      fetch.stop()
      fallback.stop()
    }
  }
  onPickChanged: {
    if (available) fetch.restart()
    if (pick) {
      // Give the small preview request a head start. Don't download and
      // briefly display the default image when another backdrop wins.
      fallback.stop()
      var cached = summaries[pick.title.id]
      if (cached) showScene(pick, cached)
      else if (available) fallback.restart()
      copyFade.restart()
    }
  }
  Timer {
    id: fallback
    interval: 450
    onTriggered: if (hero.available && (!hero.front || hero.front.subject !== hero.pick))
      hero.showScene(hero.pick, null)
  }
  function showScene(next, summary) {
    var incoming = front === first ? second : first
    incoming.load(next, summary)
  }
  function move(delta) {
    if (picks.length < 2) return
    current = (current + delta + picks.length) % picks.length
    if (turn.running) turn.restart()
  }
  Keys.onLeftPressed: move(-1)
  Keys.onRightPressed: move(1)
  HoverHandler { id: pointer }
  Timer {
    id: turn
    interval: 12000
    repeat: true
    running: hero.rotating
    onTriggered: hero.move(1)
  }
  // Debounce rapid navigation. Keep only the display fields, not streams,
  // cast images or children, and never enter the details/playback route.
  Timer {
    id: fetch
    interval: 250
    onTriggered: {
      if (!hero.available) return
      if (hero.summaries[hero.title.id]) {
        if (!hero.front || hero.front.subject !== hero.pick)
          hero.showScene(hero.pick, hero.summaries[hero.title.id])
        return
      }
      var id = hero.title.id, request = hero.revision
      if (!fallback.running) fallback.start()
      hero.summaries[id] = {}
      hero.service.call("details", {itemId:id, spotlight:true}, function(result, error) {
        if (!hero || request !== hero.revision) return
        if (error || !result || result.id !== id) {
          delete hero.summaries[id]
          return
        }
        var link = Array.isArray(result.trailers) && result.trailers.find(t =>
          t && typeof t.Url === "string" && /^https?:\/\/[^\s]+$/i.test(t.Url))
        var summary = {
          logo: result.logo || "", backdrop: result.backdrop || "", frame: result.frame,
          overview: String(result.overview || "").slice(0, 700).replace(/\s+/g," "),
          rating: result.officialRating, year: result.year,
          minutes: result.type === "Movie" ? Math.round((result.runtimeTicks || 0) / 600000000) : 0,
          genres: Array.isArray(result.genres) ? result.genres.slice(0,2).join(" / ") : "", trailer: link ? link.Url : ""
        }
        hero.summaries = Object.assign({}, hero.summaries, {[id]:summary})
        if (hero.available && hero.title.id === id) {
          fallback.stop()
          hero.showScene(hero.pick, summary)
        }
      })
    }
  }

  Rectangle { anchors.fill: parent; color: "#101118" }
  // Decode into the inactive layer and crossfade when ready.
  property var front: null
  component Scene: Item {
    id: scene
    property alias source: artwork.source
    property alias status: artwork.status
    readonly property alias picture: artwork
    property var subject: null
    property var frame: null
    property var images: []
    property int candidate: 0
    property real travel: 0
    function load(next, summary) {
      subject = next
      candidate = 0
      frame = summary && summary.backdrop ? summary.frame : null
      images = frame ? [summary.backdrop].concat(next.art) : next.art
      source = images[0]
      if (status === Image.Ready) reveal()
    }
    function reveal() {
      if (subject !== hero.pick) return
      hero.front = scene
      drift.stop()
      travel = 0
      if (frame && hero.motion) drift.start()
    }
    anchors.fill: parent
    opacity: hero.front === scene ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: hero.motion ? Style.duration(550) : 0 } }
    onStatusChanged: {
      if (status === Image.Ready) reveal()
      if (status === Image.Error && subject === hero.pick) {
        frame = null
        if (++candidate < images.length) source = images[candidate]
        else hero.front = null
      }
    }
    // The preview reports normalized subject bounds. Recompute the crop on
    // resize, keeping the whole protected band inside the visible height
    // throughout the zoom. Missing analysis falls back to the full frame.
    Image {
      id: artwork
      readonly property real ratio: implicitWidth / Math.max(1, implicitHeight)
      readonly property real fit: Math.min(scene.width, scene.height * ratio)
      readonly property real limit: {
        var f = scene.frame
        if (!f || hero.compact || !(f.top >= 0 && f.bottom <= 1 && f.top < f.bottom)) return fit
        var vertical = scene.height * ratio / Math.max(0.50, f.bottom - f.top)
        var textEdge = copy.width + hero.inset + Style.space(16)
        var horizontal = (scene.width - textEdge) / Math.max(0.1, 1 - f.left)
        return Math.max(fit, Math.min(scene.width, vertical, horizontal))
      }
      anchors.right: parent.right
      width: fit + (limit - fit) * (0.94 + 0.06 * scene.travel)
      height: width / Math.max(0.01, ratio)
      y: {
        var f = scene.frame
        if (!f || height <= scene.height) return (scene.height - height) / 2
        var firstPixel = Math.max(0, f.bottom * height - scene.height)
        var lastPixel = Math.min(height - scene.height, f.top * height)
        return -Math.max(firstPixel, Math.min(lastPixel, f.focus * height - scene.height * 0.40))
      }
      asynchronous: true
      sourceSize.width: 1920
      fillMode: Image.PreserveAspectFit
    }
    Rectangle {
      // Fade the actual artwork into the copy surface, with a shorter
      // transition for group shots that have faces close to the left edge.
      x: artwork.x - 1
      width: artwork.width * (scene.frame ? Math.min(0.38, 0.12 + scene.frame.left * 0.55) : 0.28)
      height: parent.height
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: "#101118" }
        GradientStop { position: 0.5; color: "#77101118" }
        GradientStop { position: 1; color: "#00101118" }
      }
    }
    NumberAnimation {
      id: drift
      target: scene; property: "travel"; from: 0; to: 1
      duration: 12500
      paused: running && (!hero.motion || hero.front !== scene || !hero.Window.active || pointer.hovered)
    }
  }
  Scene { id: first }
  Scene { id: second }
  Rectangle {
    id: scrim
    anchors.fill: parent
    readonly property real edge: Math.min(0.82, (copy.width + hero.inset) / Math.max(1, width))
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0; color: "#101118" }
      GradientStop { position: scrim.edge; color: "#a0101118" }
      GradientStop { position: Math.min(0.94, scrim.edge + 0.14); color: hero.compact ? "#81101118" : "#00101118" }
      GradientStop { position: 1; color: hero.compact ? "#59101118" : "#08101118" }
    }
  }
  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0; color: "#55101118" }
      GradientStop { position: 0.5; color: "transparent" }
      GradientStop { position: 1; color: "#a0101118" }
    }
  }
  Row {
    anchors { left: parent.left; leftMargin: hero.inset; top: parent.top; topMargin: Style.space(22) }
    spacing: Style.space(10)
    Rectangle { width: Style.space(28); height: Style.space(3); color: Commons.Color.accent; anchors.verticalCenter: parent.verticalCenter }
    Text {
      text: qsTr("SPOTLIGHT")
      color: "white"; font.family: Style.fontFamily; font.bold: true
      font.letterSpacing: Style.space(2); font.pixelSize: Style.space(12)
    }
  }
  Column {
    id: copy
    anchors { left: parent.left; leftMargin: hero.inset; verticalCenter: parent.verticalCenter }
    width: Math.min(Style.space(760), hero.width * (hero.compact ? 0.84 : 0.57))
    spacing: Style.space(9)
    NumberAnimation {
      id: copyFade
      target: copy; property: "opacity"; from: 0.35; to: 1; duration: hero.motion ? Style.duration(360) : 0
    }
    Item {
      width: parent.width
      height: Math.floor(Math.min(Style.space(138), hero.height * (hero.height > Style.space(320) ? 0.25 : 0.19)))
      Image {
        id: logo
        objectName: "spotlightLogo"
        width: Math.min(parent.width, hero.width * 0.48, Style.space(520))
        height: parent.height
        asynchronous: true
        source: hero.info.logo || ""
        sourceSize.width: 800
        fillMode: Image.PreserveAspectFit
        horizontalAlignment: Image.AlignLeft
        verticalAlignment: Image.AlignBottom
        visible: status === Image.Ready
        Accessible.name: titleText.text
        Accessible.role: Accessible.Graphic
      }
      Text {
        id: titleText
        objectName: "spotlightTitle"
        visible: !logo.visible
        anchors.fill: parent
        verticalAlignment: Text.AlignVCenter
        color: "white"; textFormat: Text.PlainText
        text: hero.title.name || hero.title.title || ""
        font.family: "sans-serif"; font.weight: Font.ExtraBold
        font.pixelSize: Math.floor(Math.min(Style.space(62), hero.height * 0.15, hero.width * 0.067))
        fontSizeMode: Text.HorizontalFit; minimumPixelSize: Style.space(21); elide: Text.ElideRight
      }
    }
    Text {
      width: parent.width; color: "#e5e6ed"; textFormat: Text.PlainText
      text: hero.metadata; font.family: Style.fontFamily; font.pixelSize: Style.space(13); elide: Text.ElideRight
    }
    Text {
      width: parent.width; color: "#ecedf2"; textFormat: Text.PlainText
      text: hero.info.overview || ""; font.family: "sans-serif"; font.pixelSize: Style.space(hero.compact ? 14 : 16)
      maximumLineCount: hero.height > Style.space(320) ? 3 : 2
      height: Style.space(hero.height > Style.space(320) ? 68 : hero.compact ? 40 : 46)
      wrapMode: Text.WordWrap; elide: Text.ElideRight; lineHeight: 1.15
    }
  }
  component Action: Button {
    focusable: true
    foreground: "white"
    background: "#ad20212a"
    bordered: true
    verticalPadding: Style.space(8)
  }
  Row {
    anchors { left: parent.left; leftMargin: hero.inset; bottom: parent.bottom; bottomMargin: Style.space(22) }
    spacing: Style.space(10)
    Action {
      objectName: "spotlightPlay"
      text: hero.title.positionTicks > 0 ? qsTr("▶  Resume") : qsTr("▶  Play")
      background: Commons.Color.accent
      color: hot || activeFocus ? Qt.lighter(Commons.Color.accent, 1.18) : Commons.Color.accent
      foreground: Commons.Color.settings.actionText
      onClicked: hero.service.play(hero.title, false)
    }
    Action {
      objectName: "spotlightDetails"
      text: qsTr("Details")
      onClicked: hero.service.inspect(hero.title)
    }
    Action {
      objectName: "spotlightTrailer"
      visible: !!hero.trailer && hero.width >= Style.space(415)
      text: qsTr("Trailer ↗")
      onClicked: if (hero.trailer) Qt.openUrlExternally(hero.trailer)
    }
  }
  Row {
    objectName: "spotlightNavigation"
    visible: hero.picks.length > 1 || Style.duration(300) > 0
    anchors { right: parent.right; rightMargin: hero.inset }
    y: hero.compact ? Style.space(20) : hero.height - height - Style.space(22)
    spacing: Style.space(6)
    Row {
      visible: !hero.compact
      anchors.verticalCenter: parent.verticalCenter
      spacing: Style.space(5)
      rightPadding: Style.space(12)
      Repeater {
        model: hero.picks.length
        Rectangle {
          required property int index
          width: Style.space(index === hero.current ? 26 : 7); height: Style.space(5); radius: height / 2
          color: index === hero.current ? Commons.Color.accent : "#bfffffff"
        }
      }
    }
    Action {
      objectName: "spotlightPrevious"; visible: hero.picks.length > 1
      text: "‹"; Accessible.name: qsTr("Previous featured title")
      onClicked: hero.move(-1)
    }
    Action {
      objectName: "spotlightPause"; visible: Style.duration(300) > 0
      text: hero.service.spotlightPaused ? "▶" : "Ⅱ"
      Accessible.name: hero.service.spotlightPaused ? qsTr("Start slideshow") : qsTr("Pause slideshow")
      tooltipText: Accessible.name
      onClicked: hero.service.spotlightPaused = !hero.service.spotlightPaused
    }
    Action {
      objectName: "spotlightNext"; visible: hero.picks.length > 1
      text: "›"; Accessible.name: qsTr("Next featured title")
      onClicked: hero.move(1)
    }
  }
}
