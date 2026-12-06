import QtQuick
import QtQml.Models
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui as Ui

Controls.Menu {
  id: root
  objectName: "finarchyServerMenu"
  required property var service
  signal serverSelected(string id)
  readonly property var entries: service.connectionEntries || []
  readonly property var addressDialog: editor
  property var removal: null
  property var editing: null
  property var pendingHttp: null
  readonly property var editDialog: editEntry
  implicitWidth: Style.space(320)
  palette.window: Commons.Color.popups.background
  palette.text: Commons.Color.foreground
  background: Rectangle {color:Commons.Color.popups.background;border.color:Commons.Color.muted;radius:Style.cornerRadius}
  function dismiss(){close();editor.close();confirmRemoval.close();editEntry.close();httpPrompt.close();removal=null;editing=null;pendingHttp=null}
  function isHttpAddress(value){return String(value).trim().toLowerCase().startsWith("http://")}
  function edit(entry){editing=Object.assign({},entry);editName.text=entry.name;editUrl.text=entry.url;service.serverError="";editEntry.open()}
  function configure(){service.serverError="";editor.open();service.connectionRequest("list",{})}
  function addServer(){
    var address=urlInput.text.trim()
    if(!root.isHttpAddress(address)){
      root.service.connectionRequest("add",{name:nameInput.text,url:address,allowHttp:false},function(ok){if(ok){nameInput.clear();urlInput.clear()}})
      return
    }
    var comparable=address.toLowerCase().replace(/\/+$/,"")
    if(root.entries.some(function(entry){return String(entry.url).toLowerCase().replace(/\/+$/,"")===comparable})){
      root.service.serverError=qsTr("This server address is already saved.")
      return
    }
    root.pendingHttp={kind:"add",name:nameInput.text,address:address}
    httpPrompt.address=address
    httpPrompt.open()
  }
  function saveEdit(){
    if(!root.editing)return
    var address=editUrl.text.trim()
    if(address===root.editing.url){root.commitEdit(address,root.editing.allowHttp===true);return}
    if(!root.isHttpAddress(address)){root.commitEdit(address,false);return}
    root.pendingHttp={kind:"edit",address:address}
    httpPrompt.address=address
    httpPrompt.open()
  }
  function commitEdit(address,allowHttp){
    root.service.connectionRequest("edit",{id:root.editing.id,expectedName:root.editing.name,expectedUrl:root.editing.url,expectedAllowHttp:root.editing.allowHttp===true,name:editName.text,url:address,allowHttp:allowHttp},function(ok){if(ok){editEntry.close();root.editing=null}})
  }
  function confirmHttp(){
    var pending=root.pendingHttp
    root.pendingHttp=null
    if(!pending)return
    if(pending.kind==="add"){
      root.service.connectionRequest("add",{name:pending.name,url:pending.address,allowHttp:true},function(ok){if(ok){nameInput.clear();urlInput.clear()}})
    }else{
      root.commitEdit(pending.address,true)
    }
  }
  Instantiator {
    model: root.entries
    delegate: Controls.MenuItem {
      required property var modelData
      objectName: "finarchyConnection_"+modelData.id
      enabled: !root.service.serverBusy
      checkable:false
      indicator:null
      background:Rectangle{color:modelData.active?Qt.alpha(Commons.Color.accent,0.14):parent.highlighted?Qt.alpha(Commons.Color.foreground,0.08):"transparent";radius:Style.cornerRadius}
      contentItem: DetailText {text:modelData.name+(modelData.userName?" · "+modelData.userName:"")+(modelData.active?qsTr(" · current"):"");color:modelData.active?Commons.Color.accent:Commons.Color.foreground;font.bold:modelData.active===true;wrapMode:Text.NoWrap;elide:Text.ElideRight}
      onTriggered: root.serverSelected(modelData.id)
    }
    onObjectAdded:(index,object)=>root.insertItem(index,object)
    onObjectRemoved:(index,object)=>root.removeItem(object)
  }
  Controls.MenuSeparator {}
  Controls.MenuItem {
    objectName:"finarchyConfigureServers"
    enabled:!root.service.serverBusy
    contentItem:DetailText{text:qsTr("Manage servers…")}
    onTriggered:root.configure()
  }
  ServerDialog {
    id:editor
    objectName:"finarchyServerSettings"
    parent:Controls.Overlay.overlay;anchors.centerIn:parent
    width:Math.min(Style.space(620),parent?parent.width-Style.space(24):Style.space(620))
    height:Math.min(editorContent.implicitHeight+topPadding+bottomPadding,parent?parent.height-Style.space(24):Style.space(700))
    modal:true
    closePolicy:root.service.serverBusy?Controls.Popup.NoAutoClose:Controls.Popup.CloseOnEscape
    contentItem:Controls.ScrollView {
      clip:true
      contentWidth:availableWidth
      Column {
      id:editorContent
      width:editor.availableWidth
      spacing:Style.space(12)
      DetailText{text:qsTr("Your Jellyfin servers (%1/5)").arg(root.entries.length);font.pixelSize:Style.space(20);color:editor.textColor}
      DetailText{width:parent.width;text:qsTr("Each server remembers its own login. Removing an entry forgets only this device's connection and login, not anything on Jellyfin.");color:editor.mutedColor}
      Repeater {
        model:root.entries
        delegate:Row {
          required property var modelData
          width:parent.width;spacing:Style.space(8)
          Column {
            width:parent.width-removeButton.width-editButton.width-2*parent.spacing
            DetailText{width:parent.width;text:modelData.name+(modelData.active?qsTr(" · current"):"");color:editor.textColor;elide:Text.ElideRight;wrapMode:Text.NoWrap}
            DetailText{width:parent.width;text:modelData.url;color:editor.mutedColor;elide:Text.ElideMiddle;wrapMode:Text.NoWrap}
          }
          Controls.Button {
            id:editButton;objectName:"finarchyEditServer_"+modelData.id;text:qsTr("Edit");enabled:!root.service.serverBusy
            onClicked:root.edit(modelData)
          }
          Controls.Button {
            id:removeButton;text:qsTr("Remove");enabled:!root.service.serverBusy
            onClicked:{root.removal=modelData;confirmRemoval.open()}
          }
        }
      }
      DetailText{visible:root.entries.length>=5;text:qsTr("Five servers saved. Remove an entry to add another.");color:editor.mutedColor}
      Ui.TextField{id:nameInput;objectName:"finarchyConnectionName";width:parent.width;foreground:editor.textColor;placeholderTextColor:editor.mutedColor;placeholderText:qsTr("Server name");maximumLength:64;selectByMouse:true;enabled:root.entries.length<5&&!root.service.serverBusy}
      Ui.TextField{id:urlInput;objectName:"finarchyConnectionUrl";width:parent.width;foreground:editor.textColor;placeholderTextColor:editor.mutedColor;placeholderText:"https://jellyfin.example.com";maximumLength:2048;selectByMouse:true;enabled:root.entries.length<5&&!root.service.serverBusy}
      DetailText{width:parent.width;visible:!!(root.service.serverError || root.service.connectionError);text:root.service.serverError || root.service.connectionError || "";color:editor.warningColor}
      Flow {
        width:parent.width;spacing:Style.space(8)
        Controls.Button {
          objectName:"finarchyAddServer";text:root.service.serverBusy?qsTr("Saving…"):qsTr("Add server")
          enabled:root.entries.length<5&&!root.service.serverBusy&&nameInput.text.trim()!==""&&urlInput.text.trim()!==""
          onClicked:root.addServer()
        }
        Controls.Button{text:qsTr("Done");enabled:!root.service.serverBusy;onClicked:editor.close()}
      }
      }
    }
  }
  ServerDialog {
    id:editEntry;objectName:"finarchyEditServerDialog"
    parent:Controls.Overlay.overlay;anchors.centerIn:parent
    width:Math.min(Style.space(560),parent?parent.width-Style.space(24):Style.space(560));modal:true
    closePolicy:root.service.serverBusy?Controls.Popup.NoAutoClose:Controls.Popup.CloseOnEscape
    contentItem:Column {
      spacing:Style.space(12)
      DetailText{text:qsTr("Edit server");font.pixelSize:Style.space(20);color:editEntry.textColor}
      DetailText{width:parent.width;text:qsTr("Changing the address clears this entry’s saved login. Renaming alone keeps it.");color:editEntry.textColor}
      Ui.TextField{id:editName;objectName:"finarchyEditServerName";width:parent.width;foreground:editEntry.textColor;placeholderTextColor:editEntry.mutedColor;maximumLength:64;placeholderText:qsTr("Server name");enabled:!root.service.serverBusy}
      Ui.TextField{id:editUrl;objectName:"finarchyEditServerUrl";width:parent.width;foreground:editEntry.textColor;placeholderTextColor:editEntry.mutedColor;maximumLength:2048;placeholderText:qsTr("Server address");enabled:!root.service.serverBusy}
      DetailText{width:parent.width;visible:root.service.serverError!=="";text:root.service.serverError;color:editEntry.warningColor}
      Flow {
        width:parent.width;spacing:Style.space(8)
        Controls.Button {
          objectName:"finarchySaveServerEdit";text:qsTr("Save changes")
          enabled:!root.service.serverBusy&&editName.text.trim()!==""&&editUrl.text.trim()!==""&&!!root.editing&&(editName.text!==root.editing.name||editUrl.text!==root.editing.url)
          onClicked:root.saveEdit()
        }
        Controls.Button{text:qsTr("Cancel");enabled:!root.service.serverBusy;onClicked:editEntry.close()}
      }
    }
  }
  ServerDialog {
    id:confirmRemoval;objectName:"finarchyRemoveServerConfirmation"
    parent:Controls.Overlay.overlay;anchors.centerIn:parent
    width:Math.min(Style.space(460),parent?parent.width-Style.space(24):Style.space(460));modal:true
    title:qsTr("Remove saved server?")
    standardButtons:Controls.Dialog.Yes|Controls.Dialog.No
    contentItem:Column{DetailText{width:confirmRemoval.availableWidth;color:confirmRemoval.textColor;text:qsTr("Forget %1 and its saved login on this device? Nothing on the Jellyfin server will be deleted.").arg(root.removal?root.removal.name:"")}}
    onAccepted:if(root.removal)root.service.connectionRequest("remove",{id:root.removal.id,expectedName:root.removal.name},function(ok){if(ok)root.removal=null})
  }
  LocalHttpPrompt {
    id:httpPrompt
    objectName:"finarchyServerHttpPrompt"
    parent:Controls.Overlay.overlay;anchors.centerIn:parent
    onConfirmed:root.confirmHttp()
    onDeclined:root.pendingHttp=null
  }
}
