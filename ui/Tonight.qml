import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Ui
import "theme" as Commons

Controls.Popup {
  id: root
  required property var service
  anchors.centerIn: parent
  width: Math.min(Style.space(780),parent.width-Style.space(16))
  height: Math.min(Style.space(570),parent.height-Style.space(16))
  padding: Style.space(16)
  modal:true
  focus:true
  background: Rectangle { radius:Style.space(12); color:Commons.Color.background; border.color:Commons.Color.popups.border }
  property int generation:0
  property var pool:[]
  property int cursor:0
  property bool busy:false
  property string message:""
  readonly property var moods:[[],["comedy","family","animation"],["romance"],["action","adventure"],
    ["thriller","horror","mystery"],["documentary","drama","history"],["fantasy","science fiction","sci-fi"]]
  readonly property var matches: {
    const tags=moods[mood.currentIndex] || []
    const limit=[0,60,90,120,150][duration.currentIndex]
    const query=actor.text.trim().toLowerCase()
    return pool.filter(m=>(!limit || (m.minutes && m.minutes<=limit))
      && (!tags.length || m.genres.some(g=>tags.includes(g.toLowerCase())))
      && (genre.currentIndex<=0 || m.genres.includes(genre.currentText))
      && (!query || m.actors.some(a=>a.toLowerCase().includes(query))))
  }
  readonly property var pick:matches[cursor] || null
  onMatchesChanged:cursor=0
  function resetFilters() {
    mood.currentIndex=duration.currentIndex=genre.currentIndex=0
    actor.clear()
  }
  function fetchPicks() {
    const token=++generation, scope=service.browsingScope
    busy=true
    message=""
    pool=[]
    genre.currentIndex=0
    service.call("tonight",{personalize:personal.checked},function(result,error) {
      if (!root || token!==root.generation || !root.visible || scope!==root.service.browsingScope) return
      root.busy=false
      if (error || !result) { root.message=qsTr("Could not load picks. Check your connection and playback access."); return }
      root.pool=result.items
      if (!root.pool.length) root.message=qsTr("No unwatched movies in this sample.")
      else if (result.historyFailed) root.message=qsTr("History unavailable. Using favorites and ratings.")
      else if (personal.checked && !result.hasHistory) root.message=qsTr("No recent watches. Using favorites and ratings.")
    })
  }
  function choose(play) {
    if (!pick || !visible || service.serverBusy || busy) return
    const item={id:pick.id,type:"Movie",name:pick.title,title:pick.title,images:pick.images || []}
    close()
    if (play) service.play(item,false)
    else service.inspect(item)
  }
  onOpened:{
    personal.checked=service.clientSettings?.personalizeTonight===true
    fetchPicks()
  }
  onAboutToHide:{ generation++; pool=[]; busy=false; message=""; resetFilters(); personal.checked=false }
  Connections {
    target:root.service
    ignoreUnknownSignals:true
    function onBrowsingScopeChanged(){root.close()}
    function onWindowOpenChanged(){if(!root.service.windowOpen)root.close()}
    function onPlayingChanged(){if(root.service.playing)root.close()}
    function onServerBusyChanged(){if(root.service.serverBusy)root.close()}
  }
  contentItem:ColumnLayout {
    spacing:Style.space(10)
    RowLayout {
      DetailText { Layout.fillWidth:true; text:qsTr("Pick for tonight"); font.bold:true; font.pixelSize:Style.space(22) }
      Button { text:qsTr("Close"); bordered:true; onClicked:root.close() }
    }
    Flickable {
      Layout.fillWidth:true; Layout.fillHeight:true
      clip:true; contentWidth:width; contentHeight:body.implicitHeight
      boundsBehavior:Flickable.StopAtBounds
      Controls.ScrollBar.vertical:Controls.ScrollBar {}
      ColumnLayout {
        id:body
        width:parent.width-Style.space(10)
        spacing:Style.space(12)
        GridLayout {
          Layout.fillWidth:true
          columns:width>Style.space(620)?4:2
          Controls.ComboBox {
            id:mood; objectName:"tonightMood"; Layout.fillWidth:true; Layout.preferredWidth:1
            Accessible.name:qsTr("Mood")
            model:[qsTr("Any mood"),qsTr("Lighthearted"),qsTr("Romantic"),qsTr("Adventurous"),qsTr("Suspenseful"),qsTr("Thoughtful"),qsTr("Otherworldly")]
          }
          Controls.ComboBox {
            id:duration; objectName:"tonightTime"; Layout.fillWidth:true; Layout.preferredWidth:1
            Accessible.name:qsTr("Maximum runtime")
            model:[qsTr("Any length"),"≤ 60 min","≤ 90 min","≤ 120 min","≤ 150 min"]
          }
          Controls.ComboBox {
            id:genre; objectName:"tonightGenre"; Layout.fillWidth:true; Layout.preferredWidth:1
            Accessible.name:qsTr("Genre")
            model:[qsTr("Any genre")].concat(Array.from(new Set(root.pool.reduce((all,m)=>all.concat(m.genres),[]))).sort())
          }
          Controls.TextField {
            id:actor; objectName:"tonightActor"; Layout.fillWidth:true; Layout.preferredWidth:1
            placeholderText:qsTr("Actor name"); Accessible.name:placeholderText; maximumLength:96
            color:Commons.Color.foreground; placeholderTextColor:Commons.Color.muted
            background:Rectangle {radius:Style.space(6);color:Commons.Color.settings.surface;border.color:actor.activeFocus?Commons.Color.accent:Commons.Color.settings.border}
          }
        }
        Flow {
          Layout.fillWidth:true; spacing:Style.space(8)
          Controls.CheckBox {
            id:personal; objectName:"tonightPersonal"; text:qsTr("Use recent watches")
            palette.windowText:Commons.Color.foreground
            onClicked:root.fetchPicks()
          }
          Button { text:qsTr("Reset filters"); bordered:true; onClicked:root.resetFilters() }
          Button { text:qsTr("New sample"); enabled:!root.busy; bordered:true; onClicked:root.fetchPicks() }
        }
        DetailText {
          Layout.fillWidth:true
          text:root.busy ? qsTr("Finding unwatched movies…") : root.message ||
            (!root.pick ? qsTr("No matches. Try fewer filters or a new sample.") :
             qsTr("Pick %1 of %2 · %3 movies sampled").arg(root.cursor+1).arg(root.matches.length).arg(root.pool.length))
          color:Commons.Color.muted
        }
        RowLayout {
          visible:!!root.pick; Layout.fillWidth:true; spacing:Style.space(18)
          Artwork {
            visible:body.width>Style.space(450)
            Layout.preferredWidth:Style.space(174); Layout.preferredHeight:Style.space(261)
            Layout.alignment:Qt.AlignTop; requestedWidth:348
            candidates:root.pick?.images || []
          }
          ColumnLayout {
            Layout.fillWidth:true; Layout.alignment:Qt.AlignTop; spacing:Style.space(10)
            DetailText {
              Layout.fillWidth:true; font.pixelSize:Style.space(24); font.bold:true
              text:root.pick?.title || ""
            }
            DetailText {
              Layout.fillWidth:true
              text:root.pick ? [root.pick.year,root.pick.minutes ? root.pick.minutes+" min":"",root.pick.rating!=null?"★ "+root.pick.rating.toFixed(1):"",...root.pick.genres].filter(Boolean).join(" · ") : ""
            }
            DetailText {
              Layout.fillWidth:true; font.bold:true; color:Commons.Color.accent
              text:{
                const m=root.pick
                if (!m) return ""
                const reasons=[]
                if (m.favorite) reasons.push(qsTr("In your favorites"))
                if (m.matchGenre) reasons.push(qsTr("You recently watched %1").arg(m.matchGenre))
                if (m.matchActor) reasons.push(qsTr("%1 appeared in a recent watch").arg(m.matchActor))
                return reasons.join(" · ") || qsTr("Unwatched in your library")
              }
            }
            DetailText { Layout.fillWidth:true; text:root.pick?.overview || ""; maximumLineCount:5; elide:Text.ElideRight }
            DetailText {
              Layout.fillWidth:true; color:Commons.Color.muted
              text:root.pick?.actors.filter(a=>a.toLowerCase().includes(actor.text.trim().toLowerCase())).slice(0,4).join(", ") || ""
            }
          }
        }
      }
    }
    Flow {
      Layout.fillWidth:true; spacing:Style.space(8); visible:!!root.pick
      Button { text:qsTr("Details"); onClicked:root.choose(false) }
      Button {
        text:qsTr("Play"); bordered:true
        enabled:!root.service.backendActionPending && !root.service.together?.active
        onClicked:root.choose(true)
      }
      Button {
        text:qsTr("Another pick"); bordered:true; enabled:root.matches.length>1
        onClicked:root.cursor=(root.cursor+1)%root.matches.length
      }
    }
  }
}
