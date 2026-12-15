import QtQuick
import qs.Commons
import "theme" as Commons
import qs.Ui

Item {
  id: root
  required property var service
  readonly property var item: service.detail || ({})
  readonly property var streams: item.streams || []
  readonly property var people: item.people || []
  readonly property bool folder: item.isFolder === true
  readonly property bool canOpenSeries: item.type === "Episode"
    && typeof item.seriesId === "string" && item.seriesId !== ""
    && !service.detailLoading

  function openSeries() {
    if (canOpenSeries) service.inspect({id:item.seriesId,type:"Series",isFolder:true,
      name:item.seriesName || item.title || ""})
  }

  function join(values) { return (values || []).join(", ") }
  function peopleOf(type) { return people.filter(p => p.type === type).map(p => p.name).join(", ") }
  function streamsOf(type) { return streams.filter(s => s.Type === type).map(s => s.DisplayTitle || s.Codec || "").join("\n") }
  function runtime() {
    var minutes = Math.round((item.runtimeTicks || 0) / 600000000)
    return minutes ? (minutes >= 60 ? qsTr("%1h %2m").arg(Math.floor(minutes / 60)).arg(minutes % 60) : qsTr("%1m").arg(minutes)) : ""
  }
  function summary() {
    var values = []
    if (item.year) values.push(String(item.year) + (item.endDate ? "–" + String(item.endDate).slice(0, 4) : ""))
    if (runtime()) values.push(runtime())
    if (item.officialRating) values.push(item.officialRating)
    if (item.communityRating !== null && item.communityRating !== undefined) values.push("★ " + Number(item.communityRating).toLocaleString(Qt.locale(), 'f', 1))
    if (item.criticRating !== null && item.criticRating !== undefined) values.push(qsTr("Critics %1%").arg(item.criticRating))
    return values.join("  ·  ")
  }

  Flickable {
    id: detailsScroll
    anchors.fill: parent
    contentWidth: width
    contentHeight: page.height
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    FastScroll { flickable: detailsScroll }
    Column {
      id: page
      width: parent.width
      spacing: Style.space(20)
      Flow {
        width: parent.width
        spacing: Style.space(8)
        Button { text: qsTr("Back"); bordered: true; onClicked: root.service.backDetails() }
        Button { text: qsTr("Home"); bordered: true; onClicked: root.service.homeView() }
      }
      DetailText { visible: root.service.detailLoading; text: qsTr("Loading details…") }
      DetailText {
        width: parent.width
        visible: root.service.lastError !== ""
        text: root.service.lastError
        color: Commons.Color.urgent
      }
      Item {
        width: parent.width
        height: hero.height + Style.space(90)
        Artwork {
          anchors { left: parent.left; right: parent.right; top: parent.top }
          height: Style.space(250)
          candidates: root.item.backdropImages || root.item.landscapeImages || []
          requestedWidth: 1280
          opacity: 0.3
        }
        Row {
          id: hero
          y: Style.space(90)
          width: parent.width
          spacing: Style.space(24)
          Artwork {
            width: Math.min(Style.space(260), hero.width * 0.28)
            height: width * 1.5
            candidates: root.item.images || [root.item.image || ""]
            fillMode: Image.PreserveAspectFit
          }
          Column {
            width: Math.max(0, parent.width - parent.children[0].width - parent.spacing)
            spacing: Style.space(14)
            DetailText {
              id: heading
              objectName: "finarchyDetailHeading"
              width: parent.width
              text: root.item.title || root.item.name || ""
              font.pixelSize: Style.space(27)
              font.bold: true
              activeFocusOnTab: root.canOpenSeries
              font.underline: root.canOpenSeries && (headingPointer.containsMouse || activeFocus)
              Accessible.role: root.canOpenSeries ? Accessible.Link : Accessible.StaticText
              Accessible.name: text
              Accessible.onPressAction: root.openSeries()
              Keys.onReturnPressed: root.openSeries()
              Keys.onEnterPressed: root.openSeries()
              Keys.onSpacePressed: root.openSeries()
              MouseArea {
                id: headingPointer
                anchors.fill: parent
                enabled: root.canOpenSeries
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openSeries()
              }
            }
            DetailText {
              width: parent.width
              visible: !!root.item.originalTitle && root.item.originalTitle !== root.item.name
              text: root.item.originalTitle || ""
              color: Commons.Color.muted
            }
            DetailText { width: parent.width; text: root.summary() }
            DetailText {
              width: parent.width
              visible: !root.folder && !!root.item.runtimeTicks
              text: qsTr("Ends at %1").arg(new Date(Date.now() + Math.max(0, (root.item.runtimeTicks || 0) - (root.item.positionTicks || 0)) / 10000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat))
              color: Commons.Color.muted
            }
            Flow {
              width: parent.width
              spacing: Style.space(8)
              Button {
                visible: !root.folder
                text: root.item.positionTicks > 0 ? qsTr("Resume") : qsTr("Play")
                bordered: true
                enabled: !root.service.detailLoading
                onClicked: root.service.play(root.item, false)
              }
              Button {
                visible: !root.folder && root.item.positionTicks > 0
                text: qsTr("Play from start")
                bordered: true
                onClicked: root.service.play(root.item, true)
              }
              Button {
                objectName: "finarchySaveOffline"
                visible: !!root.service.downloads && root.item.canDownload === true && ["Movie","Episode"].includes(root.item.type)
                enabled: !root.service.detailLoading && !root.service.serverBusy
                readonly property bool saved: !!root.service.downloads && root.service.downloads.contains(root.item.id)
                text: saved ? qsTr("View downloads") : qsTr("Save offline")
                bordered: true
                onClicked: {
                  root.service.downloads.show()
                  if (!saved) root.service.downloads.act("download",root.item)
                }
              }
              Button {
                objectName: "finarchyHostGroup"
                visible: !root.folder && ["Movie", "Episode"].includes(root.item.type)
                enabled: !root.service.detailLoading && !!root.service.together && root.service.together.allowed
                text: qsTr("Watch Together")
                bordered: true
                onClicked: root.service.together.show(root.item)
              }
              Button {
                objectName: "finarchyAdvancedPlay"
                visible: !root.folder && ["Movie", "Episode"].includes(root.item.type)
                enabled: !root.service.detailLoading
                text: qsTr("Advanced · mpv")
                bordered: true
                onClicked: root.service.play(root.item, false, {advanced:true, quality:"direct"})
              }
              Button {
                objectName: "finarchyDetailFavorite"
                visible: ["Movie", "Series"].indexOf(root.item.type) !== -1
                text: root.item.userData && root.item.userData.IsFavorite ? qsTr("♥ Favorite") : qsTr("♡ Favorite")
                bordered: true
                enabled: !root.service.detailLoading && !root.service.userDataLoading
                onClicked: root.service.setUserData("favorite", !(root.item.userData && root.item.userData.IsFavorite))
              }
              Button {
                text: root.item.userData && root.item.userData.Played ? qsTr("✓ Watched") : qsTr("Mark watched")
                bordered: true
                enabled: !root.service.detailLoading && !root.service.userDataLoading
                onClicked: root.service.setUserData("played", !(root.item.userData && root.item.userData.Played))
              }
            }
            QualitySelector {
              visible:!root.folder
              width:Math.min(parent.width,Style.space(480))
              quality:root.service.playbackQuality || "direct"
              onQualityChosen:value=>root.service.playbackQuality=value
            }
            MetadataLine { width: parent.width; label: qsTr("Video"); value: root.streamsOf("Video") }
            MetadataLine { width: parent.width; label: qsTr("Audio"); value: root.streamsOf("Audio") }
            SubtitleSelector {
              width: Math.min(parent.width, Style.space(480))
              visible: !root.folder
              tracks: root.item.subtitles || []
              selectedTrack: root.service.selectedSubtitle
              onChosen: trackIndex => root.service.selectedSubtitle = trackIndex
            }
            DetailText {
              width: parent.width
              visible: (root.item.taglines || []).length > 0
              text: (root.item.taglines || []).join("\n")
              font.pixelSize: Style.space(16)
              font.italic: true
            }
            DetailText { width: parent.width; text: root.item.overview || "" }
            MetadataLine { width: parent.width; label: qsTr("Tags"); value: root.join(root.item.tags) }
            Flow {
              width: parent.width
              spacing: Style.space(8)
              Repeater {
                model: root.item.externalUrls || []
                Button {
                  required property var modelData
                  text: String(modelData.Name || "Link").replace(/</g, "‹").replace(/>/g, "›")
                  bordered: true
                  onClicked: if (/^https?:\/\//i.test(modelData.Url)) Qt.openUrlExternally(modelData.Url)
                }
              }
              Button {
                visible: (root.item.trailers || []).length > 0
                text: qsTr("Trailer ↗")
                bordered: true
                onClicked: {
                  var url = root.item.trailers[0].Url
                  if (/^https?:\/\//i.test(url)) Qt.openUrlExternally(url)
                }
              }
            }
            MetadataLine { width: parent.width; label: qsTr("Director"); value: root.peopleOf("Director") }
            MetadataLine { width: parent.width; label: qsTr("Writers"); value: root.peopleOf("Writer") }
            MetadataLine { width: parent.width; label: qsTr("Studios"); value: (root.item.studios || []).map(s => s.Name).join(", ") }
            MetadataLine { width: parent.width; label: qsTr("Genres"); value: root.join(root.item.genres) }
            MetadataLine { width: parent.width; label: qsTr("Country"); value: root.join(root.item.locations) }
            MetadataLine { width: parent.width; label: qsTr("Status"); value: root.item.status || "" }
            MetadataLine { width: parent.width; label: qsTr("Premiere"); value: root.item.premiereDate ? new Date(root.item.premiereDate).toLocaleDateString(Qt.locale(), Locale.ShortFormat) : "" }
          }
        }
      }
      MediaRow {
        width: parent.width
        visible: (root.item.children || []).length > 0
        heading: root.item.type === "Series" ? qsTr("Seasons") : qsTr("Episodes")
        entries: root.item.children || []
        service: root.service
        onSelected: entry => root.service.inspect(entry)
      }
      Column {
        width: parent.width
        visible: root.people.filter(p => p.type === "Actor").length > 0
        spacing: Style.space(12)
        DetailText { text: qsTr("Cast & crew"); font.pixelSize: Style.space(20); font.bold: true }
        ListView {
          width: parent.width
          height: Style.space(265)
          orientation: ListView.Horizontal
          spacing: Style.space(16)
          clip: true
          model: root.people.filter(p => p.type === "Actor")
          delegate: Column {
            required property var modelData
            width: Style.space(125)
            spacing: Style.space(6)
            Artwork { width: parent.width; height: Style.space(180); candidates: modelData.images || [] }
            DetailText { width: parent.width; text: modelData.name; maximumLineCount: 2; elide: Text.ElideRight }
            DetailText { width: parent.width; text: modelData.role || ""; color: Commons.Color.muted; maximumLineCount: 2; elide: Text.ElideRight }
          }
        }
      }
      Column {
        width: parent.width
        visible: root.streams.length > 0
        spacing: Style.space(12)
        DetailText { text: qsTr("Media information"); font.pixelSize: Style.space(20); font.bold: true }
        MetadataLine { width: parent.width; label: qsTr("Container"); value: root.item.container || "" }
        Repeater {
          model: root.streams
          Column {
            required property var modelData
            width: page.width
            spacing: Style.space(4)
            DetailText { width: parent.width; text: (modelData.Type || "") + " · " + (modelData.DisplayTitle || modelData.Codec || ""); font.bold: true }
            DetailText {
              width: parent.width
              color: Commons.Color.muted
              text: {
                var s = modelData, values = []
                if (s.Codec) values.push(s.Codec.toUpperCase())
                if (s.Language) values.push(s.Language)
                if (s.Width && s.Height) values.push(s.Width + "×" + s.Height)
                if (s.BitRate) values.push(qsTr("%1 kbps").arg(Math.round(s.BitRate / 1000)))
                if (s.Channels) values.push(qsTr("%1 channels").arg(s.Channels))
                if (s.SampleRate) values.push(qsTr("%1 Hz").arg(s.SampleRate))
                if (s.Profile) values.push(s.Profile)
                if (s.BitDepth) values.push(qsTr("%1-bit").arg(s.BitDepth))
                if (s.VideoRange && s.VideoRange !== "Unknown") values.push(s.VideoRange)
                if (s.AverageFrameRate) values.push(qsTr("%1 fps").arg(Number(s.AverageFrameRate).toLocaleString(Qt.locale(), 'f', 2)))
                if (s.IsExternal) values.push(qsTr("External"))
                if (s.IsDefault) values.push(qsTr("Default"))
                if (s.IsForced) values.push(qsTr("Forced"))
                return values.join(" · ")
              }
            }
          }
        }
      }
    }
  }
}
