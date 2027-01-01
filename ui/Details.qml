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
  readonly property bool alternate: !!item.editionId && (item.editions || []).some(e=>e.id===item.editionId && !e.primary)
  readonly property string titleId: item.id || ""
  property bool covered:false
  property alias seasonPicker:seasonDownloads
  SeasonDownloads {id:seasonDownloads; service:root.service}
  readonly property bool trailerAllowed: !covered && !!titleId && !!service.windowOpen && Window.active &&
    service.clientSettings?.trailerAutoplay===true && item.type==="Movie" && item.localTrailer===true &&
    !service.detailLoading && !service.playing && !service.serverBusy && !service.actionMode &&
    !service.backendActionPending && !service.advancedOpening && !service.together?.active &&
    !service.playbackSyncError && !service.playbackRecoveryCount && !service.interruptedPlayback &&
    !detailsScroll.moving && detailsScroll.contentY<banner.y+banner.height/2
  onTrailerAllowedChanged: if (!trailerAllowed && service?.automaticPreview) service.closePreview()
  Timer {
    id:autoTrailer
    interval:3000
    running:root.trailerAllowed && root.service.trailerCandidate===root.titleId
    onTriggered:if(root.trailerAllowed) root.service.openPreview(true)
  }
  HoverHandler {
    onPointChanged:if(autoTrailer.running)autoTrailer.restart()
  }
  TapHandler { onTapped:if(autoTrailer.running)autoTrailer.restart() }
  readonly property bool showSimilar: ["Movie","Series"].includes(item.type)
  onShowSimilarChanged: if (showSimilar) resetTimer.restart()
  readonly property var cast: people.filter(p=>p.name && ["Actor","Director","Writer","Producer","GuestStar"].includes(p.type))
  property var similar: []
  property var credits: []
  property string personName: ""
  property string personId: ""
  property bool similarFailed: false
  property bool creditsFailed: false
  property bool creditsLoading: false
  property int relatedGeneration: 0
  property int personGeneration: 0
  function loadRelated(person) {
    if (!titleId || typeof service.detailsParams!=="function") return
    var id=titleId, server=service.server, user=service.userId
    var params={itemId:id}
    var seq=person ? ++personGeneration : ++relatedGeneration
    if (person) {
      personId=person.id;personName=person.name
      credits=[];creditsLoading=true;creditsFailed=false
      params.personId=person.id
    } else similarFailed=false
    service.relatedTitles(params,function(data,error){
      if (!root || root.titleId!==id || root.service.server!==server || root.service.userId!==user) return
      if (person && seq===root.personGeneration) {
        root.creditsLoading=false
        root.creditsFailed=!!error
        root.credits=data?.items || []
      } else if (!person && seq===root.relatedGeneration) {
        root.similarFailed=!!error
        root.similar=data?.items || []
      }
    })
  }
  onTitleIdChanged: {
    ++relatedGeneration; ++personGeneration
    similar=[]; credits=[]; personId=""; personName=""
    similarFailed=false; creditsFailed=false; creditsLoading=false
    resetTimer.restart()
    if (service?.clientSettings?.cinematicMotion!==false) bannerReveal.restart()
  }
  Timer {
    id: resetTimer
    interval:1
    onTriggered:{
      var previous=root.service.detailPositions?.[root.titleId]
      castList.contentX=0
      grid.pageIndex=previous && previous.page*12<grid.entries.length ? previous.page : 0
      if (root.showSimilar) root.loadRelated(null)
      detailsScroll.contentY=Math.min(previous?.y || 0,Math.max(0,detailsScroll.contentHeight-detailsScroll.height))
    }
  }
  Component.onDestruction: if (service?.previewUrl || service?.previewLoading) service.closePreview()
  TrailerPlayer { service:root.service }
  readonly property bool canOpenSeries: item.type === "Episode"
    && typeof item.seriesId === "string" && item.seriesId !== ""
    && !service.detailLoading

  function openSeries() {
    if (canOpenSeries) service.inspect({id:item.seriesId,type:"Series",isFolder:true,
      name:item.seriesName || item.title || ""})
  }

  function join(values) { return (values || []).join(", ") }
  function peopleOf(type) { return people.filter(p => p.type === type).map(p => p.name).join(", ") }
  function runtime() {
    var minutes = Math.round((item.runtimeTicks || 0) / 600000000)
    return minutes ? (minutes >= 60 ? qsTr("%1h %2m").arg(Math.floor(minutes / 60)).arg(minutes % 60) : qsTr("%1m").arg(minutes)) : ""
  }
  function summary() {
    var values = []
    if (item.year) values.push(String(item.year) + (item.endDate ? "–" + String(item.endDate).slice(0, 4) : ""))
    if (runtime()) values.push(runtime())
    if (item.officialRating) values.push(item.officialRating)
    if ((item.genres || []).length) values.push(item.genres.slice(0,3).join(" / "))
    return values.join("  ·  ")
  }

  Flickable {
    id: detailsScroll
    onMovementEnded: {
      if(!root.titleId || !root.service.detailPositions)return
      var positions=root.service.detailPositions
      if(Object.keys(positions).length>=24)delete positions[Object.keys(positions)[0]]
      positions[root.titleId]={page:grid.pageIndex,y:contentY}
    }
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
      Rectangle {
        id: banner
        objectName:"finarchyDetailBanner"
        width: parent.width
        height: Math.max(Style.space(224),Math.min(Style.space(420),width*0.39))
        color:"#101118"
        clip:true
        Artwork {
          id:backdrop
          anchors.fill:parent
          candidates: root.item.backdropImages || root.item.landscapeImages || []
          requestedWidth: 1280
          visible:candidates.length>0
        }
        NumberAnimation {
          id:bannerReveal;target:backdrop;property:"scale"
          from:1.04;to:1;duration:Style.duration(420);easing.type:Easing.OutCubic
        }
        Loader {
          anchors.fill:parent
          active:root.trailerAllowed && !!root.service.automaticPreview && !!root.service.previewUrl
          sourceComponent:MutedTrailer {
            route:root.service.previewUrl
            onFinished:root.service.closePreview()
          }
        }
        Rectangle {
          anchors.fill:parent
          gradient: Gradient {
            orientation:Gradient.Horizontal
            GradientStop { position:0; color:"#e6090a0f" }
            GradientStop { position:0.68; color:"#26090a0f" }
            GradientStop { position:1; color:"transparent" }
          }
        }
        Rectangle {
          anchors.fill:parent
          gradient: Gradient {
            GradientStop { position:0.34; color:"transparent" }
            GradientStop { position:1; color:"#ef090a0f" }
          }
        }
        Button {
          objectName:"stopAutomaticTrailer"
          anchors { right:parent.right; top:parent.top; margins:Style.space(12) }
          visible:!!root.service.automaticPreview
          text:qsTr("Stop muted preview")
          bordered:true; z:2
          onClicked:root.service.closePreview()
        }
        Column {
          anchors { left:parent.left; bottom:parent.bottom; margins:Style.space(24) }
          width:parent.width-Style.space(48)
          spacing:Style.space(12)
          Image {
            id: logo
            objectName:"finarchyTitleLogo"
            source: /^http:\/\/127\.0\.0\.1:\d+\/[a-f0-9]{64}\/Items\//.test(root.item.logo || "") ? root.item.logo : ""
            asynchronous:true
            sourceSize.width:800
            visible:status===Image.Ready
            width:Math.min(parent.width*0.7,Style.space(410))
            height:banner.height*0.38
            fillMode:Image.PreserveAspectFit
            horizontalAlignment:Image.AlignLeft
          }
          DetailText {
            width:parent.width
            visible:!logo.visible
            text: root.item.name || root.item.title || ""
            maximumLineCount:2; elide:Text.ElideRight
            font.bold:true; font.pixelSize:Style.space(banner.width<550 ? 26 : 38)
            color:"white"
          }
          DetailText {
            width:parent.width; color:"#efefef"; font.bold:true
            maximumLineCount:2; elide:Text.ElideRight
            text:root.summary()
          }
        }
      }
      Item {
        width:parent.width
        height:hero.height
        Row {
          id: hero
          width: parent.width
          spacing: Style.space(20)
          Artwork {
            width: Math.min(Style.space(220), hero.width * 0.24)
            height: width * 1.5
            candidates: root.item.images || [root.item.image || ""]
            fillMode: Image.PreserveAspectFit
          }
          Column {
            width: Math.max(0, parent.width - parent.children[0].width - parent.spacing)
            spacing: Style.space(12)
            DetailText {
              id: heading
              visible:logo.visible || root.canOpenSeries || root.item.title!==root.item.name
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
            Flow {
              width:parent.width; spacing:Style.space(8)
              Repeater {
                model: {
                  var scores=[]
                  if (Number.isFinite(root.item.communityRating)) scores.push(qsTr("★ %1 / 10").arg(root.item.communityRating.toFixed(1)))
                  if (Number.isFinite(root.item.criticRating)) scores.push(qsTr("Critics %1%").arg(root.item.criticRating))
                  return scores.concat((root.item.ratings || []).map(r=>r.name+"  "+r.value+(r.max===100?"%":" / 10")))
                }
                Rectangle {
                  required property string modelData
                  width:score.implicitWidth+Style.space(20);height:Style.space(30)
                  radius:Style.space(6);color:Qt.alpha(Commons.Color.accent,0.12)
                  DetailText { id:score; objectName:"finarchyRating"; anchors.centerIn:parent; text:parent.modelData; color:Commons.Color.accent; font.bold:true }
                }
              }
            }
            AudioSelector {
              id: edition
              objectName:"finarchyEdition"
              width:Math.min(parent.width,Style.space(480))
              visible:tracks.length>1
              enabled:!root.service.detailLoading
              tracks:(root.item.editions || []).map((e,i)=>({index:i,label:e.label,id:e.id}))
              selectedTrack:tracks.findIndex(e=>e.id===root.item.editionId)
              displayText:qsTr("Edition: %1").arg(currentText)
              onChosen:i=>root.service.chooseEdition(tracks[i].id)
            }
            DetailText {
              width: parent.width; visible:root.alternate
              color:Commons.Color.muted
              text:qsTr("For Save offline or Watch Together, select the original edition.")
            }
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
                visible: !root.folder || ["Series","Season"].includes(root.item.type)
                text: root.item.type==="Series" ? qsTr("▶ Continue series") : root.item.type==="Season" ? qsTr("▶ Play season") : root.item.positionTicks > 0 ? qsTr("Resume") : qsTr("Play")
                bordered: true
                enabled: !root.service.detailLoading
                onClicked: root.service.play(root.item, root.item.type==="Season")
              }
              Button {
                objectName:"finarchyLocalTrailer"
                visible:root.item.localTrailer===true
                text:root.service.previewLoading ? qsTr("Opening…") : qsTr("▶ Trailer")
                enabled:!root.service.detailLoading && !root.service.previewLoading
                bordered:true
                onClicked:root.service.openPreview()
              }
              Button {
                visible: !root.folder && root.item.positionTicks > 0
                text: qsTr("Play from start")
                enabled: !root.service.detailLoading
                bordered: true
                onClicked: root.service.play(root.item, true)
              }
              Button {
                objectName: "finarchySaveOffline"
                visible: !!root.service.downloads && root.item.canDownload === true && ["Movie","Episode"].includes(root.item.type)
                enabled: !root.alternate && !root.service.detailLoading && !root.service.serverBusy && !root.service.temporaryConnectionId
                readonly property bool saved: !!root.service.downloads && root.service.downloads.contains(root.item.id)
                text: saved ? qsTr("View downloads") : root.service.downloads?.queueBusy ? qsTr("Add to queue") : qsTr("Save offline")
                bordered: true
                onClicked: {
                  if (!saved) root.service.downloads.act("download",root.item)
                  root.service.downloads.show()
                }
              }
              Button {
                objectName: "finarchyHostGroup"
                visible: !root.folder && ["Movie", "Episode"].includes(root.item.type)
                enabled: !root.alternate && !root.service.detailLoading && !!root.service.together && root.service.together.allowed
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
            SubtitleSelector {
              width: Math.min(parent.width, Style.space(480))
              visible: !root.folder
              tracks: root.item.subtitles || []
              selectedTrack: root.service.selectedSubtitle
              onChosen: trackIndex => root.service.chooseSubtitle(trackIndex)
            }
            SubtitlePreview {
              width: Math.min(parent.width, Style.space(480))
              visible: !root.folder && tracks.length > 0
              service: root.service
              item: root.item
            }
            Button {
              objectName: "manageSubtitles"
              visible: !root.folder && !root.alternate && ["Movie","Episode"].includes(root.item.type)
              enabled: !root.service.detailLoading && !root.service.actionLoading
              bordered: true
              text: qsTr("Find and manage subtitles…")
              onClicked: {
                var item = root.item, scope = root.service.browsingScope
                root.service.loadItemMenu(item,function(result,error) {
                  if (!root || root.item !== item || scope !== root.service.browsingScope
                      || root.service.actionMode || root.service.playing) return
                  if (error || !result?.commands?.some(c=>c.id==="subtitles")) {
                    root.service.notice = error || qsTr("Jellyfin subtitle management permission required.")
                    return
                  }
                  root.service.beginItemAction(item,"subtitles")
                })
              }
            }
            DetailText {
              width: parent.width
              visible: (root.item.taglines || []).length > 0
              text: (root.item.taglines || []).join("\n")
              font.pixelSize: Style.space(16)
              font.italic: true
            }
            DetailText { width: parent.width; text: root.item.overview || ""; lineHeight:1.2 }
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
      Column {
        id:grid
        objectName:"finarchyEpisodeGrid"
        spacing:Style.space(12)
        width: parent.width
        visible: (root.item.children || []).length > 0
        property int pageIndex:0
        readonly property var entries:root.item.children || []
        readonly property bool episodes:root.item.type==="Season"
        readonly property int columns:Math.max(1,Math.floor((width+spacing)/Style.space(episodes ? 244 : 164)))
        Flow {
          width:parent.width
          spacing:Style.space(10)
          DetailText { text: grid.episodes ? qsTr("Episodes") : qsTr("Seasons"); font.pixelSize:Style.space(20); font.bold:true }
          Button {
            objectName:"chooseOfflineEpisodes"
            visible:grid.episodes && !!root.service.downloads?.account && grid.entries.some(i=>i.offlineSeason===root.titleId)
            enabled:!root.service.detailLoading && !root.service.serverBusy && !root.service.backendActionPending
            text:qsTr("Save episodes…")
            bordered:true
            onClicked:seasonDownloads.open()
          }
          Button { visible:grid.entries.length>12; enabled:grid.pageIndex>0; text:"‹"; bordered:true; onClicked:--grid.pageIndex }
          DetailText { visible:grid.entries.length>12; text:(grid.pageIndex+1)+" / "+Math.ceil(grid.entries.length/12) }
          Button { visible:grid.entries.length>12; enabled:(grid.pageIndex+1)*12<grid.entries.length; text:"›"; bordered:true; onClicked:++grid.pageIndex }
        }
        Grid {
          width:parent.width; columns:grid.columns; spacing:grid.spacing
          Repeater {
            model:grid.entries.slice(grid.pageIndex*12,grid.pageIndex*12+12)
            MediaCard {
              required property var modelData
              service:root.service
              entry:modelData
              landscape:grid.episodes
              width:(grid.width-(grid.columns-1)*grid.spacing)/grid.columns
              onActivated:root.service.inspect(entry)
            }
          }
        }
      }
      Column {
        width: parent.width
        visible: root.cast.length > 0
        spacing: Style.space(12)
        Row {
          width:parent.width
          spacing:Style.space(8)
          DetailText { width:Math.max(0,parent.width-prevCast.width-nextCast.width-2*parent.spacing); text:qsTr("Cast & crew"); font.pixelSize:Style.space(20); font.bold:true }
          Button {
            id:prevCast
            text:"‹"; bordered:true
            Accessible.name:qsTr("Previous people")
            enabled:!castList.atXBeginning
            onClicked:castList.contentX=Math.max(0,castList.contentX-castList.width*0.8)
          }
          Button {
            id:nextCast
            text:"›"; bordered:true
            Accessible.name:qsTr("Next people")
            enabled:!castList.atXEnd
            onClicked:castList.contentX=Math.min(castList.contentWidth-castList.width,castList.contentX+castList.width*0.8)
          }
        }
        ListView {
          id:castList
          width: parent.width
          height: Style.space(265)
          orientation: ListView.Horizontal
          spacing: Style.space(16)
          clip: true
          model: root.cast
          delegate: Column {
            id:person
            objectName:"finarchyPerson"
            required property var modelData
            activeFocusOnTab:!!modelData.id
            Accessible.role:Accessible.Button
            Accessible.name:modelData.name
            function select(){if(modelData.id)root.loadRelated(modelData)}
            Accessible.onPressAction:select()
            Keys.onReturnPressed:select()
            Keys.onSpacePressed:select()
            TapHandler { enabled:!!person.modelData.id; onTapped:person.select() }
            HoverHandler { id:over; enabled:!!person.modelData.id; cursorShape:Qt.PointingHandCursor }
            width: Style.space(125)
            spacing: Style.space(6)
            Artwork { width: parent.width; height: Style.space(180); candidates: modelData.images || [] }
            DetailText { width: parent.width; text: modelData.name; color:over.hovered || person.activeFocus || (!!modelData.id && modelData.id===root.personId) ? Commons.Color.accent : Commons.Color.foreground; maximumLineCount: 2; elide: Text.ElideRight }
            DetailText { width: parent.width; text: modelData.role || modelData.type || ""; color: Commons.Color.muted; maximumLineCount: 2; elide: Text.ElideRight }
          }
        }
      }
      DetailText {
        width:parent.width
        visible:!!root.personId && !root.credits.length && !root.creditsFailed
        text:root.creditsLoading ? qsTr("Loading filmography…") : qsTr("No other titles with %1 in your library.").arg(root.personName)
      }
      Button { visible:root.creditsFailed; bordered:true; text:qsTr("Retry filmography"); onClicked:root.loadRelated({id:root.personId,name:root.personName}) }
      MediaRow {
        objectName:"finarchyFilmography"
        width:parent.width; visible:root.credits.length>0
        heading:qsTr("More with %1").arg(root.personName)
        entries:root.credits; service:root.service
        onSelected:entry=>root.service.inspect(entry)
      }
      Button { visible:root.similarFailed; bordered:true; text:qsTr("Retry similar titles"); onClicked:root.loadRelated(null) }
      MediaRow {
        objectName:"finarchySimilar"
        width:parent.width; visible:root.similar.length>0
        heading:qsTr("More like this")
        entries:root.similar; service:root.service
        onSelected:entry=>root.service.inspect(entry)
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
