import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"

Item {
  id: root
  objectName: "finarchyLibraries"
  required property var service
  property bool creating: false
  property string selectedId: ""
  onSelectedIdChanged: scroll.contentY=0
  onCreatingChanged: scroll.contentY=0
  property string pendingAction: ""
  property var pendingArgs: ({})
  property string confirmationText: ""
  property var leaveCallback: null
  property bool leaveApproved: false
  property int revision: 0
  readonly property var detail: service.libraryAdminData || ({})
  readonly property var library: detail.library || ({})
  readonly property var original: detail.options || ({})
  readonly property bool optionsDirty: {
    var changed=revision
    for(var i=0;i<fields.count;i++){var field=fields.itemAt(i);if(field&&field.changed)return true}
    return false
  }
  readonly property bool dirty: creating ? nameField.text!=="" || createPaths.text!=="" : !!service.libraryAdminData && (nameField.text!==String(library.name||"") || addPath.text!=="" || optionsDirty)
  function resetDraft(){nameField.text=creating?"":String(library.name||"");addPath.text="";createPaths.text=""}
  function confirm(action,message,args){
    if(service.librariesBusy)return
    pendingAction=action;pendingArgs=args||{};confirmationText=message;removeName.text="";confirmation.open()
  }
  function requestLeave(callback){
    if(service.librariesSaving)return
    if(dirty){leaveCallback=callback;confirm("leave",qsTr("Discard unsaved library changes?"))}
    else{leaveApproved=true;callback()}
  }
  function requestBack(){
    requestLeave(function(){
      root.leaveApproved=false
      if(root.creating||root.selectedId){root.creating=false;root.selectedId="";root.resetDraft();root.service.loadLibraries("")}
      else root.service.closeLibraries()
    })
  }
  function select(id){requestLeave(function(){root.leaveApproved=false;root.creating=false;root.selectedId=id;root.resetDraft();root.service.loadLibraries(id)})}
  function refresh(){
    // An uncertain rename can leave the old ID unresolved. Explicit Refresh must
    // reconcile the list, never guess an identity or replay the submitted change.
    var id=root.service.librariesNeedsRefresh?"":root.selectedId
    requestLeave(function(){root.leaveApproved=false;root.creating=false;root.selectedId=id;root.resetDraft();root.service.loadLibraries(id)})
  }
  function create(){requestLeave(function(){root.leaveApproved=false;root.creating=true;root.selectedId="";root.service.librariesError="";root.resetDraft()})}
  function changes(){
    var patch={}
    try{
      for(var i=0;i<fields.count;i++){
        var field=fields.itemAt(i)
        if(field&&field.changed){var key=field.descriptor.key,value=field.collect();if(JSON.stringify(value)!==JSON.stringify(original[key]===undefined?null:original[key]))patch[key]=value}
      }
    }catch(error){service.librariesError=qsTr("Invalid library option: %1").arg(error.message);return null}
    if(!Object.keys(patch).length){service.librariesError=qsTr("No library option changes to save.");return null}
    return patch
  }
  function requestOptions(){
    if(nameField.text!==String(library.name||"")||addPath.text){service.librariesError=qsTr("Save or discard name/folder edits before saving options.");return}
    var patch=changes()
    if(patch)confirm("options.save",qsTr("Save settings for %1? Monitoring and extraction settings may increase server load. Saving metadata, subtitles, lyrics or trickplay alongside media permits future writes to those folders. Provider settings not edited here are preserved.").arg(library.name),{changes:patch,expectedOptions:original})
  }
  function requestRename(){
    if(optionsDirty||addPath.text){service.librariesError=qsTr("Save or discard option/folder edits before renaming.");return}
    confirm("name.save",qsTr("Rename %1 to %2? No full-server scan will be requested.").arg(library.name).arg(nameField.text),{name:nameField.text})
  }
  function requestPath(action,path){
    if(optionsDirty||nameField.text!==String(library.name||"")||(action==="path.remove"&&addPath.text)){service.librariesError=qsTr("Save or discard other edits before changing folders.");return}
    confirm(action,action==="path.add"?qsTr("Add this SERVER folder to %1?\n%2\nThis is a Jellyfin server/container path, not a folder on your desktop. Scan explicitly afterward.").arg(library.name).arg(path):qsTr("Remove this folder from %1?\n%2\nIts media may disappear from this library after refresh. The files themselves are not deleted.").arg(library.name).arg(path),{path:path})
  }
  function requestScan(){
    if(dirty){service.librariesError=qsTr("Save or discard edits before requesting a library refresh.");return}
    confirm("scan",qsTr("Request a refresh of %1 only? This may discover media and fetch missing metadata/images. Existing metadata and artwork are not force-replaced. It can add server load; completion is asynchronous.").arg(library.name))
  }
  function requestCreate(){
    var paths=createPaths.text.split(/\r?\n/).map(p=>p.trim()).filter(p=>p!=="")
    if(!nameField.text.trim()||!paths.length){service.librariesError=qsTr("Enter a name and at least one absolute server folder.");return}
    confirm("create",qsTr("Create %1 with %2 server folder(s)? Jellyfin defaults apply. Review settings and request a scan afterward. Users with access to all libraries may immediately gain access.").arg(nameField.text).arg(paths.length),{name:nameField.text,collectionType:contentType.currentText,paths:paths})
  }
  function submit(){
    var action=pendingAction,args=pendingArgs
    pendingAction="";pendingArgs={}
    if(action==="leave"){var callback=leaveCallback;leaveCallback=null;leaveApproved=true;if(callback)callback();return}
    if(action!=="create")args=Object.assign({},args,{libraryId:library.id,expected:detail.expected})
    if(action==="remove")args.confirmName=removeName.text
    removeName.text=""
    service.librariesRequest(action,args)
  }
  Connections {
    target:root.service
    function onLibraryAdminDataChanged(){if(root.service.libraryAdminData){root.selectedId=root.service.libraryAdminData.library.id;root.creating=false}root.resetDraft()}
    function onLibrariesNoticeChanged(){if(root.service.librariesNotice){root.creating=false;root.selectedId="";root.resetDraft()}}
  }
  SettingsHeading { id: heading; width: parent.width; title: qsTr("Libraries"); description: qsTr("Organize your media. Server folders and scans remain explicit actions.") }
  Flow {
    id:toolbar
    anchors.top: heading.bottom; anchors.topMargin: Style.space(16)
    width:parent.width
    spacing:Style.space(10)
    Button {objectName:"librariesBack";text:qsTr("Back");bordered:true;enabled:!root.service.librariesSaving;onClicked:root.requestBack()}
    Button {objectName:"librariesRefresh";text:qsTr("Refresh");bordered:true;enabled:!root.service.librariesBusy;onClicked:root.refresh()}
    Button {objectName:"librariesCreate";text:qsTr("New library");primary:true;enabled:!root.service.librariesBusy&&!root.creating&&!root.service.librariesNeedsRefresh;onClicked:root.create()}

  }
  Flickable {
    id:scroll
    anchors{left:parent.left;right:parent.right;top:toolbar.bottom;bottom:parent.bottom;topMargin:Style.space(16)}
    contentWidth:width
    contentHeight:layout.height+Style.space(16)
    clip:true
    boundsBehavior:Flickable.StopAtBounds
    FastScroll {flickable:scroll}
    Controls.ScrollBar.vertical: Controls.ScrollBar {}
    Column {
      id:layout
      width:Math.max(1,scroll.width-Style.space(8))
      spacing:Style.space(14)
      DetailText {width:parent.width;text:qsTr("Administrator library management. Opening libraries changes nothing. Paths refer to the Jellyfin SERVER/container, not your desktop. No automatic full-server scan or media-file deletion is performed.");color:Commons.Color.muted}
      DetailText {visible:root.service.librariesBusy;text:root.service.librariesSaving?qsTr("Submitting library change…"):qsTr("Loading libraries…")}
      DetailText {objectName:"librariesError";width:parent.width;visible:root.service.librariesError!=="";text:root.service.librariesError;color:Commons.Color.urgent}
      DetailText {width:parent.width;visible:root.service.librariesNeedsRefresh;text:qsTr("Refresh before submitting another change. The previous request may already have applied; do not blindly retry.");color:Commons.Color.urgent}
      DetailText {objectName:"librariesNotice";width:parent.width;visible:root.service.librariesNotice!=="";text:root.service.librariesNotice}
      Column {
        width:parent.width
        visible:!root.creating&&!root.service.libraryAdminData&&!root.selectedId
        spacing:Style.space(12)
        DetailText {visible:!root.service.librariesBusy&&!(root.service.librariesList||[]).length&&!root.service.librariesError;text:qsTr("No libraries returned.")}
        DetailText {
          objectName:"librariesPendingIdentityNotice"
          width:parent.width
          visible:(root.service.librariesList||[]).some(row=>row.identityPending===true)
          text:qsTr("Jellyfin has not supplied an ID for one or more libraries. These entries are read-only; other libraries remain available. Refresh this list after the server resolves their IDs. Finarchy will not start a scan automatically.")
          color:Commons.Color.muted
        }
        Grid {
          id:tiles
          objectName:"finarchyAdminLibraryTiles"
          width:parent.width
          spacing:Style.space(12)
          columns:Math.max(1,Math.min(5,Math.floor((width+spacing)/(Style.space(238)+spacing))))
          Repeater {
            model:root.service.librariesList||[]
            LibraryTile {
              required property var modelData
              library:modelData
              width:(tiles.width-(tiles.columns-1)*tiles.spacing)/tiles.columns
              enabled:!root.service.librariesBusy&&modelData.identityPending!==true&&!!modelData.id
              onClicked:root.select(modelData.id)
            }
          }
        }
      }
      Card {
        width:parent.width
        visible:root.creating||!!root.service.libraryAdminData
        enabled:!root.service.librariesBusy&&!root.service.librariesNeedsRefresh&&!confirmation.visible
        spacing:Style.space(12)
        DetailText {objectName:"librariesSelectedName";width:parent.width;text:root.creating?qsTr("Create library"):String(root.library.name||"");font.pixelSize:Style.space(20)}
        LibraryCover {
          objectName:"librariesSelectedImage"
          visible:!root.creating
          width:Math.min(parent.width,Style.space(360));height:Style.space(180)
          service:root.service
          libraryId:root.library.id || ""
          fillMode:Image.PreserveAspectFit
        }
        Button {
          objectName:"librariesEditImages"
          visible:!root.creating
          text:qsTr("Edit images…");bordered:true
          enabled:!root.dirty&&!root.service.librariesNeedsRefresh&&!!root.library.id
          onClicked:root.service.editLibraryImages(root.library,root.detail.expected)
        }
        DetailText {
          visible:!root.creating&&root.dirty
          text:qsTr("Save or discard library edits before changing images.")
          color:Commons.Color.muted
        }
        DetailText {visible:!root.creating;width:parent.width;text:qsTr("ID: %1\nContent type: %2\nReported refresh status: %3").arg(root.library.id||"—").arg(root.library.type||qsTr("Mixed")).arg(root.library.status||qsTr("Not reported"))+(root.library.progress!==null&&root.library.progress!==undefined?" · "+String(root.library.progress)+"%":"")}
        DetailText {text:qsTr("Library name")}
        TextField {id:nameField;objectName:"librariesName";width:Math.min(parent.width,Style.space(520));placeholderText:qsTr("Library name")}
        Button {objectName:"librariesRename";visible:!root.creating;text:qsTr("Save name…");bordered:true;enabled:nameField.text.trim()!==""&&nameField.text!==String(root.library.name||"");onClicked:root.requestRename()}
        Column {
          width:parent.width
          visible:root.creating
          spacing:Style.space(10)
          DetailText {text:qsTr("Content type")}
          Controls.ComboBox {id:contentType;objectName:"librariesContentType";model:["movies","tvshows","music","musicvideos","homevideos","books","mixed","boxsets"];contentItem:DetailText {text:contentType.displayText;leftPadding:contentType.leftPadding;rightPadding:contentType.indicator.width+contentType.spacing;verticalAlignment:Text.AlignVCenter}}
          DetailText {text:qsTr("Server folders, one absolute path per line")}
          Controls.TextArea {id:createPaths;objectName:"librariesCreatePaths";width:parent.width;implicitHeight:Style.space(120);textFormat:TextEdit.PlainText;wrapMode:TextEdit.Wrap;selectByMouse:true;placeholderText:"/data/movies\n/data2/movies"}
          Button {objectName:"librariesSubmitCreate";text:qsTr("Create library…");bordered:true;onClicked:root.requestCreate()}
        }
        Column {
          width:parent.width
          visible:!root.creating
          spacing:Style.space(12)
          DetailText {text:qsTr("Server folders");font.pixelSize:Style.space(18)}
          Repeater {
            model:root.library.paths||[]
            Column {
              required property var modelData
               width:parent.width
              spacing:Style.space(5)
              DetailText {width:parent.width;text:String(modelData)}
              Button {text:qsTr("Remove folder…");bordered:true;onClicked:root.requestPath("path.remove",String(modelData))}
            }
          }
          TextField {id:addPath;objectName:"librariesAddPath";width:Math.min(parent.width,Style.space(600));placeholderText:qsTr("Absolute server/container folder")}
          Button {objectName:"librariesSubmitPath";text:qsTr("Add folder…");bordered:true;enabled:addPath.text!=="";onClicked:root.requestPath("path.add",addPath.text)}
          Flow {
            width:parent.width
            spacing:Style.space(10)
            Button {objectName:"librariesScan";text:qsTr("Scan / refresh library…");bordered:true;onClicked:root.requestScan()}
            Button {objectName:"librariesRemove";text:qsTr("Remove library…");bordered:true;onClicked:root.confirm("remove",qsTr("Remove %1 from Jellyfin? Its indexed entries and library configuration will be removed, and users will lose access through this library. Media files are NOT deleted. Type the exact library name to confirm.").arg(root.library.name))}
            Button {objectName:"librariesDiscard";text:qsTr("Discard edits");bordered:true;onClicked:root.refresh()}
          }
          DetailText {text:qsTr("Common library settings");font.pixelSize:Style.space(18)}
          DetailText {width:parent.width;text:qsTr("Unedited settings, path details and provider configuration are preserved. Content type is read-only for existing libraries here. Provider selection/ordering and server-directory browsing are not implemented yet.");color:Commons.Color.muted}
          Button {objectName:"librariesSaveOptions";text:qsTr("Save settings…");bordered:true;onClicked:root.requestOptions()}
            SettingsFieldGrid {
              id:fields; width:parent.width
              descriptors:root.service.libraryAdminData?root.detail.optionFields||[]:[]
              values:root.original
              onFieldChanged:root.revision++
            }
        }
      }
    }
  }
  component LibraryTile: Controls.ItemDelegate {
    id:tile
    required property var library
    readonly property var typeNames: ({
      movies:qsTr("Movies"),tvshows:qsTr("Shows"),music:qsTr("Music"),
      musicvideos:qsTr("Music videos"),homevideos:qsTr("Home videos"),
      books:qsTr("Books"),boxsets:qsTr("Collections"),mixed:qsTr("Mixed")
    })
    readonly property string typeLabel: typeNames[String(library.type||"").toLowerCase()] || String(library.type||qsTr("Mixed"))
    readonly property int folderCount: (library.paths||[]).length
    readonly property string detailsLabel: (folderCount===1?qsTr("1 folder"):qsTr("%n folders","library folder count",folderCount))
      +(library.identityPending===true?" · "+qsTr("Waiting for server ID"):library.status?" · "+String(library.status):"")
    objectName:"librariesEntry_"+String(library.id||"")
    text:String(library.name||qsTr("Unnamed library"))
    Accessible.name:[text,typeLabel,detailsLabel].join(" · ")
    padding:0
    hoverEnabled:true
    focusPolicy:Qt.StrongFocus
    clip:true
    implicitHeight:contentItem.implicitHeight
    background:Rectangle {
      color:tile.hovered||tile.activeFocus?Commons.Color.settings.selected:Commons.Color.settings.surface
    }
    contentItem:Column {
      LibraryCover {
        objectName:"librariesImage_"+String(tile.library.id||"")
        width:parent.width;height:Math.round(width*0.43)
        service:root.service
        libraryId:tile.library.id||""
        requestedWidth:640
        clip:true
      }
      Item {
        width:parent.width;height:Math.max(Style.space(84),caption.implicitHeight+Style.space(20))
        Column {
          id:caption
          anchors {left:parent.left;right:parent.right;verticalCenter:parent.verticalCenter;leftMargin:Style.space(10);rightMargin:Style.space(10)}
          spacing:Style.space(4)
          DetailText {
            objectName:"librariesTileName"
            width:parent.width;text:tile.text;horizontalAlignment:Text.AlignHCenter
            wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight
            font.weight:Font.DemiBold
            color:tile.hovered||tile.activeFocus?Commons.Color.settings.selectedText:Commons.Color.settings.text
          }
          DetailText {
            objectName:"librariesTileType"
            width:parent.width;text:tile.typeLabel;horizontalAlignment:Text.AlignHCenter
            wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;font.pixelSize:Style.space(12)
            color:tile.hovered||tile.activeFocus?Commons.Color.settings.selectedText:Commons.Color.settings.subtle
          }
          DetailText {
            width:parent.width;text:tile.detailsLabel;horizontalAlignment:Text.AlignHCenter
            wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;font.pixelSize:Style.space(12)
            color:tile.hovered||tile.activeFocus?Commons.Color.settings.selectedText:Commons.Color.settings.subtle
          }
        }
      }
    }
    Rectangle {
      anchors.fill:parent;color:"transparent"
      border.color:tile.activeFocus?Commons.Color.settings.highlight:Commons.Color.settings.border
    }
    HoverHandler { cursorShape: tile.enabled?Qt.PointingHandCursor:Qt.ArrowCursor }
  }
  Controls.Dialog {
    id:confirmation
    objectName:"librariesConfirmation"
    parent:Controls.Overlay.overlay
    anchors.centerIn:parent
    width:Math.max(1,Math.min(root.width-Style.space(24),Style.space(560)))
    modal:true
    title:qsTr("Confirm library action")
    standardButtons:Controls.Dialog.Yes|Controls.Dialog.No
    closePolicy:Controls.Popup.CloseOnEscape
    contentItem:Column {
      spacing:Style.space(12)
      DetailText {width:parent.width;text:root.confirmationText}
      TextField {id:removeName;objectName:"librariesRemoveName";width:parent.width;visible:root.pendingAction==="remove";placeholderText:qsTr("Exact library name")}
    }
    onOpened:if(root.pendingAction==="remove")standardButton(Controls.Dialog.Yes).enabled=Qt.binding(function(){return removeName.text===root.library.name})
    onClosed:standardButton(Controls.Dialog.Yes).enabled=true
    onAccepted:root.submit()
    onRejected:{root.pendingAction="";root.pendingArgs={};root.leaveCallback=null;removeName.text=""}
  }
}
