import QtQuick
import QtQuick.Controls as Controls
import qs.Commons

Item {
  id: root
  objectName: "finarchyTimeline"
  required property var slider
  required property var session
  required property bool thumbnails
  required property bool showing
  readonly property var chapters: session?.timeline?.chapters || []
  readonly property var sheet: thumbnails ? session?.timeline?.trickplay : null
  readonly property bool browsing: browser.visible
  signal jump(double ms)
  signal dismissed()
  function browse() {
    if (!showing || !slider.enabled || !chapters.length) return
    browser.open()
    chapterList.currentIndex = Math.max(0, chapterAt(slider.value))
    chapterList.positionViewAtIndex(chapterList.currentIndex,ListView.Center)
    chapterList.forceActiveFocus()
  }
  function chapterAt(ms) {
    for (let i=chapters.length-1;i>=0;--i) if (chapters[i].ms<=ms) return i
    return -1
  }
  function stamp(ms) {
    const s=Math.floor(ms/1000)
    return (s>=3600 ? Math.floor(s/3600)+":" : "")+String(Math.floor(s/60)%60).padStart(2,"0")+":"+String(s%60).padStart(2,"0")
  }
  function select(index) {
    if (!browsing || !slider.enabled || !chapters[index]) return
    const ms=chapters[index].ms
    browser.close()
    jump(ms)
  }
  onSessionChanged: if (browser.visible) browser.close()
  onShowingChanged: if (!showing) browser.close()
  anchors.fill: parent
  HoverHandler { id: hover }
  readonly property bool pointing: showing && slider.enabled && !browsing && (hover.hovered || slider.pressed)
  readonly property real fraction: slider.pressed ? slider.position :
    Math.min(1,Math.max(0,(hover.point.position.x-slider.leftPadding)/Math.max(1,slider.availableWidth)))
  readonly property double ms: pointing ? Math.floor(fraction*slider.to) : 0
  readonly property int index: chapterAt(ms)
  readonly property int frame: sheet ? Math.floor(ms/sheet.interval) : -1
  readonly property int cells: sheet ? sheet.cols*sheet.rows : 1
  readonly property bool useSheet: !!sheet && frame>=0 && frame<sheet.count
  readonly property string wanted: !pointing || !thumbnails ? "" : useSheet
    ? sheet.urls[Math.floor(frame/cells)] || "" : chapters[index]?.image || ""
  onWantedChanged: {
    delay.stop()
    if (wanted) delay.start()
    else tile.source=""
  }
  Timer { id:delay; interval:120; onTriggered:tile.source=root.wanted }
  Repeater {
    model: root.chapters
    Rectangle {
      required property var modelData
      x: root.slider.leftPadding+root.slider.availableWidth*modelData.ms/root.slider.to
      visible: modelData.ms>0 && modelData.ms<root.slider.to
      y: 0; width:2; height:Style.space(5); radius:1; color:"white"
    }
  }
  Rectangle {
    objectName:"finarchySeekPreview"
    visible:root.pointing
    width:Math.min(root.width,Style.space(210))
    height:labels.height+Style.space(12)
    x:Math.max(0,Math.min(root.width-width,root.width*root.fraction-width/2))
    y:-height-Style.space(5)
    radius:Style.space(7); color:"#ee101217"
    Column {
      id:labels
      anchors.centerIn:parent
      width:parent.width-Style.space(12)
      spacing:Style.space(4)
      Item {
        width:parent.width
        height:root.useSheet ? Math.min(Style.space(115),width*root.sheet.height/root.sheet.width) : width*9/16
        visible:!!root.wanted && tile.status===Image.Ready && tile.source.toString()===root.wanted
        clip:true
        Image {
          id:tile
          objectName:"finarchyTrickplaySheet"
          asynchronous:true
          cache:false
          width:parent.width*(root.useSheet ? root.sheet.cols : 1)
          height:parent.height*(root.useSheet ? root.sheet.rows : 1)
          x:root.useSheet ? -(root.frame%root.sheet.cols)*parent.width : 0
          y:root.useSheet ? -Math.floor((root.frame%root.cells)/root.sheet.cols)*parent.height : 0
          sourceSize.width:root.useSheet ? root.sheet.width*root.sheet.cols : 320
          sourceSize.height:root.useSheet ? root.sheet.height*root.sheet.rows : 180
        }
      }
      DetailText {
        width:parent.width; color:"white"; horizontalAlignment:Text.AlignHCenter
        maximumLineCount:1; elide:Text.ElideRight; wrapMode:Text.NoWrap
        text:root.stamp(root.ms)+(root.chapters[root.index]?.name ? "  ·  "+root.chapters[root.index].name : "")
      }
    }
  }
  Controls.Popup {
    id:browser
    objectName:"finarchyChapterBrowser"
    parent:Controls.Overlay.overlay
    anchors.centerIn:parent
    width:Math.min(Style.space(590),(parent?.width || 600)-24)
    height:Math.min(Style.space(490),(parent?.height || 500)-24)
    modal:true; focus:true; padding:Style.space(12)
    background:Rectangle { color:"#f4101217"; radius:Style.space(12) }
    onClosed:root.dismissed()
    contentItem:Column {
      spacing:Style.space(8)
      Row {
        width:parent.width
        DetailText { width:parent.width-closeButton.width; color:"white"; text:qsTr("Chapters"); font.bold:true; anchors.verticalCenter:parent.verticalCenter }
        Controls.Button { id:closeButton; text:qsTr("Close"); onClicked:browser.close() }
      }
      ListView {
        id:chapterList
        objectName:"finarchyChapterList"
        width:parent.width; height:parent.height-closeButton.height-parent.spacing
        clip:true; spacing:Style.space(4)
        model:browser.visible ? root.chapters : []
        Keys.onReturnPressed:root.select(currentIndex)
        Keys.onEnterPressed:root.select(currentIndex)
        Controls.ScrollBar.vertical:Controls.ScrollBar {}
        delegate:Controls.ItemDelegate {
          required property var modelData
          required property int index
          width:chapterList.width
          height:Style.space(76)
          highlighted:ListView.isCurrentItem
          Accessible.name:label.text
          background:Rectangle { radius:6; color:parent.highlighted || parent.hovered ? "#394456" : "#20242b" }
          contentItem:Row {
            spacing:Style.space(10)
            Image {
              visible:!!source.toString() && status!==Image.Error
              source:root.thumbnails ? modelData.image || "" : ""
              width:Style.space(100); height:parent.height; sourceSize.width:240
              asynchronous:true; fillMode:Image.PreserveAspectFit
            }
            DetailText {
              id:label
              anchors.verticalCenter:parent.verticalCenter
              width:parent.width-x; color:"white"; maximumLineCount:2; elide:Text.ElideRight
              text:root.stamp(modelData.ms)+"   "+(modelData.name || qsTr("Chapter %1").arg(index+1))
            }
          }
          onClicked:root.select(index)
        }
      }
    }
  }
}
