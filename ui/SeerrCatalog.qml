import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "theme" as Commons

Flickable {
  id: catalog
  objectName: "seerrCatalog"
  required property var panel
  readonly property bool discover: panel.mode === "discover"
  readonly property bool calendar: panel.mode === "calendar"
  readonly property bool paged: !["track","calendar","picks"].includes(panel.mode)
  readonly property var featured: discover ? (panel.shelves.find(s => s.rows.length)?.rows || []).slice(0, 6) : panel.rows
  readonly property var current: selected || featured[index] || null
  readonly property bool compact: width < Style.space(680)
  readonly property int gap: Style.space(compact ? 10 : 16)
  readonly property int columns: Math.max(2, Math.round((body.width + gap) / (Style.space(compact ? 132 : 163) + gap)))
  readonly property int cardWidth: Math.max(1, Math.floor((body.width + gap) / columns) - gap)
  property int index: 0
  property var selected: null
  property real returnY: 0
  clip: true
  contentWidth: width
  contentHeight: body.implicitHeight + gap
  boundsBehavior: Flickable.StopAtBounds
  Controls.ScrollBar.vertical: Controls.ScrollBar {}

  function heading(key) {
    return ({trending:qsTr("Trending now"), movies:qsTr("Popular movies"), shows:qsTr("Popular series"),
             upcoming:qsTr("Upcoming movies"), comingTV:qsTr("Upcoming series"),
             watchlist:qsTr("Watchlist"), favorites:qsTr("Favorites"), picks:qsTr("For you"),
             calendar:qsTr("Release calendar"),
             mine:qsTr("My requests"), queue:qsTr("Pending approvals"), track:qsTr("Request details"),
             search:qsTr("Results for “%1”").arg(panel.query)})[key] || qsTr("Discover")
  }
  function reset() {
    cancelFlick()
    selected = null
    index = 0
    contentY = returnY = 0
  }
  function selectCard(card) {
    if (panel.busy) return
    cancelFlick()
    panel.message = ""
    returnY = contentY
    selected = card
    contentY = 0
    feature.forceActiveFocus()
  }
  function back() {
    if (!selected) return
    panel.message = ""
    selected = null
    cancelFlick()
    contentY = Math.max(0, Math.min(returnY, contentHeight-height))
  }
  function move(delta) {
    if (!featured.length || selected || panel.busy) return
    panel.message = ""
    index = (index + delta + featured.length) % featured.length
  }
  function art(path, wide) {
    return visible ? panel.art(path, wide) : ""
  }

  component Nav: Button {
    bordered: true
    focusable: true
    enabled: !catalog.panel.busy
    opacity: enabled ? 1 : 0.4
  }
  component Poster: SeerrPoster {
    width: catalog.cardWidth
    selected: !!catalog.current && card.kind === catalog.current.kind && card.mid === catalog.current.mid
              && card.rid === catalog.current.rid
    onActivated: catalog.selectCard(card)
    onActiveFocusChanged: if (activeFocus) {
      var top = mapToItem(body, 0, 0).y
      catalog.contentY = Math.max(0, Math.min(top, Math.max(catalog.contentY, top+height-catalog.height)))
    }
  }
  Column {
    id: body
    width: Math.max(1, catalog.width - Style.space(12))
    spacing: Style.space(18)
    RowLayout {
      visible: !catalog.discover
      width: parent.width
      DetailText {
        Layout.fillWidth: true
        text: catalog.heading(catalog.panel.mode)
        font.bold: true
        font.pixelSize: Style.space(18)
        maximumLineCount: 1
        elide: Text.ElideRight
      }
      Nav {
        visible: catalog.paged
        text: "‹"
        Accessible.name: qsTr("Previous page")
        enabled: !catalog.panel.busy && catalog.panel.page > 1
        onClicked: catalog.panel.browse(catalog.panel.mode,catalog.panel.page-1)
      }
      DetailText { visible: catalog.paged; text: qsTr("Page %1").arg(catalog.panel.page) }
      Nav {
        visible: catalog.paged
        objectName: "seerrNextPage"
        text: "›"
        Accessible.name: qsTr("Next page")
        enabled: !catalog.panel.busy && catalog.panel.more
        onClicked: catalog.panel.browse(catalog.panel.mode,catalog.panel.page+1)
      }
    }
    DetailText {
      width:parent.width
      visible:!!text
      color:Commons.Color.muted
      text:catalog.calendar ? qsTr("Upcoming film releases and series premieres from Seerr. Dates may change.")
          : catalog.panel.mode==="picks" ? qsTr("Recommendations from Seerr for up to three recent favorites, then watchlist titles.")
          : ["watchlist","favorites"].includes(catalog.panel.mode)
            ? (catalog.panel.listsPersistent ? qsTr("Saved on this device for your account.") : qsTr("Temporary list for this session."))
          : ""
    }
    DetailText {
      objectName: "seerrTrackingStatus"
      width: parent.width
      visible: catalog.panel.tracking.monitoring || !!catalog.panel.tracking.error
      color: catalog.panel.tracking.error ? Commons.Color.urgent : Commons.Color.muted
      text: catalog.panel.tracking.error ? qsTr("Could not check requests: %1").arg(catalog.panel.tracking.error)
          : !catalog.panel.alerts ? qsTr("Refresh for progress, or turn on Alerts for automatic updates and notifications.")
          : qsTr("Checking 50 recent requests every 30 seconds · Last check: %1").arg(catalog.panel.tracking.checked || "…")
    }
    SeerrFeature {
      id: feature
      width: parent.width
      visible: !!catalog.current
      view: catalog
      card: catalog.current || ({})
      artSource: catalog.art(card.backdrop || card.poster, true)
      Keys.onLeftPressed: catalog.move(-1)
      Keys.onRightPressed: catalog.move(1)
    }
    DetailText {
      visible: !catalog.panel.busy && !catalog.current && !catalog.panel.shelves.length && !catalog.panel.message
      width:parent.width
      text: catalog.panel.mode === "queue" ? qsTr("No pending approvals.")
          : catalog.panel.mode === "watchlist" ? qsTr("Choose + Watchlist on a title to save it here.")
          : catalog.panel.mode === "favorites" ? qsTr("Choose ☆ Favorite on a title to save it here.")
          : catalog.panel.mode === "picks" ? qsTr("No recommendations yet. Try adding a favorite or a watchlist title.")
          : catalog.calendar ? qsTr("No upcoming dates reported.")
          : catalog.panel.mode === "mine" ? qsTr("No requests yet.") : qsTr("No titles found.")
      color: Commons.Color.muted
    }
    Repeater {
      model: catalog.panel.shelves
      Column {
        id: shelf
        required property var modelData
        objectName: "seerrShelf_" + modelData.mode
        width: body.width
        spacing: Style.space(10)
        readonly property bool inView: y + height > catalog.contentY && y < catalog.contentY + catalog.height + Style.space(50)
        RowLayout {
          width: parent.width
          DetailText {
            Layout.fillWidth: true
            text: catalog.heading(shelf.modelData.mode)
            font.bold: true
            font.pixelSize: Style.space(19)
            maximumLineCount: 1
            elide: Text.ElideRight
          }
          Nav {
            objectName: "seerrShowAll_" + shelf.modelData.mode
            text: shelf.modelData.failed ? qsTr("Retry") : qsTr("See all")
            onClicked: catalog.panel.browse(shelf.modelData.mode)
          }
          Nav {
            text: "‹"
            Accessible.name: qsTr("Previous titles")
            enabled: !strip.atXBeginning
            onClicked: strip.contentX = Math.max(strip.originX, strip.contentX-strip.width*0.85)
          }
          Nav {
            text: "›"
            Accessible.name: qsTr("Next titles")
            enabled: !strip.atXEnd
            onClicked: strip.contentX = Math.min(strip.originX+strip.contentWidth-strip.width, strip.contentX+strip.width*0.85)
          }
        }
        DetailText {
          visible: !strip.count
          color: Commons.Color.muted
          text: shelf.modelData.failed ? qsTr("This row could not load.") : qsTr("No titles in this row.")
        }
        ListView {
          id: strip
          width: parent.width
          height: count ? Math.ceil(catalog.cardWidth * 1.5) + Style.space(60) : 0
          visible: count > 0
          orientation: ListView.Horizontal
          spacing: catalog.gap
          boundsBehavior: Flickable.StopAtBounds
          clip: true
          model: shelf.modelData.rows
          delegate: Poster {
            required property var modelData
            card: modelData
            artSource: shelf.inView ? catalog.art(card.poster, false) : ""
          }
        }
      }
    }
    Repeater {
      model:catalog.calendar ? catalog.panel.rows : []
      Column {
        id: release
        required property int index
        required property var modelData
        width:body.width
        spacing:Style.space(7)
        DetailText {
          visible:release.index===0 || catalog.panel.rows[release.index-1]?.date !== release.modelData.date
          text:Qt.formatDate(new Date(release.modelData.date+"T12:00:00"),"dddd, d MMMM yyyy")
          color:Commons.Color.accent
          font.bold:true
        }
        Nav {
          objectName:"seerrRelease_"+release.index
          width:parent.width
          text:(catalog.panel.saved("favorites",release.modelData) ? "★  " : "")
               + release.modelData.title+"  ·  "+(release.modelData.kind==="tv" ? qsTr("Series") : qsTr("Movie"))
          onClicked:catalog.selectCard(release.modelData)
        }
      }
    }
    Flow {
      id: grid
      width: parent.width
      spacing: catalog.gap
      Repeater {
        model: catalog.panel.mode === "track" || catalog.calendar ? [] : catalog.panel.rows
        Poster {
          required property var modelData
          card: modelData
          artSource: grid.y + y + height > catalog.contentY && grid.y + y < catalog.contentY + catalog.height + Style.space(50)
                     ? catalog.art(card.poster, false) : ""
        }
      }
    }
  }
}
