import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"

Item {
  id: root
  objectName: "finarchyUsers"
  required property var service
  property bool creating: false
  property string selectedId: ""
  property string pendingAction: ""
  property var pendingArgs: ({})
  property string confirmationText: ""
  property var leaveCallback: null
  property bool leaveApproved: false
  property int revision: 0
  property string searchText: ""
  property int accountFilter: 0
  readonly property bool listMode: !creating && !service.usersData && !selectedId
  readonly property var filteredUsers: {
    var query=searchText.trim().toLocaleLowerCase()
    return (service.usersList||[]).filter(function(entry){
      return (!query || String(entry.name||"").toLocaleLowerCase().indexOf(query)>=0)
        && (accountFilter===0 || (accountFilter===1 && entry.administrator) || (accountFilter===2 && !entry.disabled) || (accountFilter===3 && entry.disabled))
    }).slice().sort(function(a,b){return String(a.name||"").localeCompare(String(b.name||"")) || String(a.id).localeCompare(String(b.id))})
  }
  function ownAccount(id) { return !!id && !!service.userId && String(id).replace(/-/g,"").toLowerCase()===String(service.userId).replace(/-/g,"").toLowerCase() }
  function dateLabel(value) {
    var date=new Date(value||"")
    return isNaN(date.getTime()) ? qsTr("Not recorded") : Qt.formatDateTime(date,"dd MMM yyyy, HH:mm")
  }
  readonly property var detail: service.usersData || ({})
  readonly property var user: detail.user || ({})
  readonly property var original: detail.policy || ({})
  readonly property bool policyDirty: {
    var changed = revision
    for (var i=0;i<fields.count;i++) { var field=fields.itemAt(i); if(field && field.changed)return true }
    return false
  }
  readonly property bool dirty: {
    var changed = revision
    if (password.text || passwordAgain.text) return true
    if (creating) return nameField.text !== ""
    if (!service.usersData) return false
    if (nameField.text !== String(user.name || "")) return true
    for (var i=0;i<fields.count;i++) { var field=fields.itemAt(i); if(field && field.changed)return true }
    return false
  }
  function clearPasswords() { password.text="";passwordAgain.text="" }
  function resetDraft() { clearPasswords();nameField.text=creating ? "" : String(user.name || "") }
  function confirm(action,message,args) {
    if(service.usersBusy) return
    if(action==="name.save" && (policyDirty || password.text || passwordAgain.text)) {service.usersError=qsTr("Save or discard permission/password edits before renaming.");return}
    if(action==="password.remove" && (policyDirty || nameField.text!==String(user.name||"") || password.text || passwordAgain.text)) {service.usersError=qsTr("Save or discard other edits before removing a password.");return}
    pendingAction=action;pendingArgs=args||{};confirmationText=message;deleteName.text="";confirmation.open()
  }
  function requestLeave(callback) {
    if(service.usersSaving) return
    if(dirty) { leaveCallback=callback;confirm("leave",qsTr("Discard unsaved user changes?")) }
    else { clearPasswords();leaveApproved=true;callback() }
  }
  function requestBack() {
    requestLeave(function(){
      root.leaveApproved=false
      if(root.creating || root.selectedId) {root.creating=false;root.selectedId="";root.resetDraft();root.service.loadUsers("")}
      else root.service.closeUsers()
    })
  }
  function select(id) {
    requestLeave(function(){root.leaveApproved=false;root.creating=false;root.selectedId=id;root.resetDraft();root.service.loadUsers(id)})
  }
  function refresh() {
    requestLeave(function(){root.leaveApproved=false;root.creating=false;root.resetDraft();root.service.loadUsers(root.selectedId)})
  }
  function create() {
    requestLeave(function(){root.leaveApproved=false;root.selectedId="";root.creating=true;root.service.usersError="";root.resetDraft()})
  }
  function policyChanges() {
    var patch={}
    try {
      for(var i=0;i<fields.count;i++) {
        var field=fields.itemAt(i)
        if(field&&field.changed) {
          var value=field.collect(),key=field.descriptor.key
          if(JSON.stringify(value)!==JSON.stringify(original[key]===undefined?null:original[key]))patch[key]=value
        }
      }
    } catch(error) {service.usersError=qsTr("Invalid permission value: %1").arg(error.message);return null}
    if(!Object.keys(patch).length){service.usersError=qsTr("No permission changes to save.");return null}
    return patch
  }
  function requestPolicySave() {
    if(nameField.text!==String(user.name||"") || password.text || passwordAgain.text) {service.usersError=qsTr("Save or discard name/password edits before saving permissions.");return}
    var patch=policyChanges()
    if(patch)confirm("policy.save",qsTr("Save permissions for %1? Administrator privileges and access restrictions affect what this account can do.").arg(user.name),{changes:patch,expected:original})
  }
  function requestPassword() {
    if(!creating && (policyDirty || nameField.text!==String(user.name||""))) {service.usersError=qsTr("Save or discard name/permission edits before setting a password.");return}
    if(!password.text || password.text!==passwordAgain.text) {service.usersError=qsTr("Enter matching non-empty passwords.");return}
    confirm(creating?"create":"password.set",creating?qsTr("Create the account %1 with the entered password? Jellyfin's default permissions apply; review them afterward.").arg(nameField.text):qsTr("Replace the password for %1? This changes its login credentials; it is not a reset email.").arg(user.name))
  }
  function submit() {
    var action=pendingAction,args=pendingArgs
    pendingAction="";pendingArgs={}
    if(action==="leave") {var callback=leaveCallback;leaveCallback=null;clearPasswords();leaveApproved=true;if(callback)callback();return}
    if(action==="create")args={name:nameField.text,password:password.text,confirmPassword:passwordAgain.text}
    else {
      args=Object.assign({},args,{userId:user.id,expectedName:user.name})
      if(action==="name.save")args.name=nameField.text
      if(action==="password.set"){args.password=password.text;args.confirmPassword=passwordAgain.text}
      if(action==="password.remove")args.removePassword=true
      if(action==="delete")args.confirmName=deleteName.text
    }
    clearPasswords();deleteName.text=""
    service.usersRequest(action,args)
  }
  Connections {
    target: root.service
    function onUsersDataChanged(){if(root.service.usersData){root.selectedId=root.service.usersData.user.id;root.creating=false}root.resetDraft()}
    function onUsersNoticeChanged(){if(root.service.usersNotice){root.creating=false;root.selectedId="";root.resetDraft()}}
  }
  SettingsHeading { id: heading; width: parent.width; title: qsTr("Users"); description: qsTr("Manage the people who can access your server.") }
  Flow {
    id: toolbar
    anchors.top: heading.bottom; anchors.topMargin: Style.space(16)
    width: parent.width; spacing: Style.space(10)
    Button {objectName:"usersBack";text:root.listMode?qsTr("Dashboard"):qsTr("All users");bordered:true;enabled:!root.service.usersSaving;onClicked:root.requestBack()}
    Button {objectName:"usersRefresh";text:qsTr("Refresh");bordered:true;enabled:!root.service.usersBusy;onClicked:root.refresh()}
    Button {objectName:"usersCreate";text:qsTr("New user");bordered:true;enabled:!root.service.usersBusy&&!root.creating&&!root.service.usersNeedsRefresh;onClicked:root.create()}
  }
  Column {
    id: feedback
    anchors.top: toolbar.bottom; anchors.topMargin: Style.space(16)
    width: parent.width; spacing: Style.space(10)
    DetailText {visible:root.service.usersBusy;text:root.service.usersSaving?qsTr("Saving user change…"):qsTr("Loading users…")}
    DetailText {objectName:"usersError";width:parent.width;visible:root.service.usersError!=="";text:root.service.usersError;color:Commons.Color.urgent}
    DetailText {width:parent.width;visible:root.service.usersNeedsRefresh;text:qsTr("Refresh before submitting another change. Do not blindly retry: the previous request may already have applied.");color:Commons.Color.urgent}
    DetailText {width:parent.width;visible:root.service.usersNotice!=="";text:root.service.usersNotice}
  }
  Column {
    id: filters
    anchors.top: feedback.bottom; anchors.topMargin: root.listMode?Style.space(8):0
    width: parent.width; visible: root.listMode; spacing: Style.space(12)
    Flow {
      width: parent.width; spacing: Style.space(10)
      Controls.TextField {
        objectName:"usersSearch";width:Math.max(1,Math.min(filters.width,Style.space(360)));implicitHeight:Style.space(40)
        placeholderText:qsTr("Search users…");Accessible.name:qsTr("Search users")
        font.family:Style.fontFamily;font.pixelSize:Style.space(14);color:Commons.Color.foreground
        placeholderTextColor:Commons.Color.muted;padding:Style.space(10);selectByMouse:true;maximumLength:512
        background:Rectangle {radius:Style.space(7);color:Qt.alpha(Commons.Color.foreground,0.04);border.color:parent.activeFocus?Commons.Color.accent:Qt.alpha(Commons.Color.foreground,0.14)}
        onTextChanged:root.searchText=text
      }
      Controls.ComboBox {
        id:statusFilter
        objectName:"usersFilter";width:Math.min(filters.width,Style.space(210));implicitHeight:Style.space(40)
        Accessible.name:qsTr("Filter accounts")
        model:[qsTr("All accounts"),qsTr("Administrators"),qsTr("Enabled accounts"),qsTr("Disabled accounts")]
        palette.window:Commons.Color.background;palette.base:Commons.Color.background;palette.text:Commons.Color.foreground;palette.button:Commons.Color.background;palette.buttonText:Commons.Color.foreground;palette.highlight:Commons.Color.accent
        background:Rectangle {radius:Style.space(7);color:Qt.alpha(Commons.Color.foreground,0.04);border.color:statusFilter.activeFocus?Commons.Color.accent:Qt.alpha(Commons.Color.foreground,0.14)}
        contentItem:DetailText {text:statusFilter.displayText;leftPadding:Style.space(10);rightPadding:statusFilter.indicator.width+statusFilter.spacing;verticalAlignment:Text.AlignVCenter;elide:Text.ElideRight;wrapMode:Text.NoWrap}
        delegate:Controls.ItemDelegate {required property var modelData;width:statusFilter.width;contentItem:DetailText {text:String(modelData)}}
        onCurrentIndexChanged:root.accountFilter=currentIndex
      }
    }
    DetailText {width:parent.width;text:qsTr("%1 of %2 accounts · Select a person to manage their account.").arg(root.filteredUsers.length).arg((root.service.usersList||[]).length);color:Commons.Color.muted}
  }
  GridView {
    id: accounts
    objectName: "usersGrid"
    anchors {left:parent.left;right:parent.right;top:filters.bottom;bottom:parent.bottom;topMargin:Style.space(16)}
    visible: root.listMode
    model: root.filteredUsers
    readonly property int columns: Math.max(1,Math.floor(width/Style.space(300)))
    cellWidth: width/columns
    cellHeight: Style.space(164)
    cacheBuffer: 0
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    FastScroll {flickable:accounts}
    delegate: Controls.AbstractButton {
      id: accountCard
      required property var modelData
      objectName: "usersAccount_"+modelData.id
      width: accounts.cellWidth-Style.space(10)
      height: accounts.cellHeight-Style.space(12)
      enabled: !root.service.usersBusy
      hoverEnabled: true
      focusPolicy: Qt.StrongFocus
      Accessible.name: String(modelData.name||qsTr("Unnamed account"))+", "+(modelData.administrator?qsTr("Administrator"):qsTr("User"))+", "+(modelData.disabled?qsTr("Disabled"):qsTr("Enabled"))
      background: Rectangle {radius:Style.space(12);color:accountCard.hovered?Commons.Color.settings.selected:Commons.Color.settings.surface;border.color:accountCard.activeFocus?Commons.Color.accent:Commons.Color.settings.border}
      contentItem: Item {
        UserAvatar {id:listAvatar;objectName:"usersAvatar_"+accountCard.modelData.id;x:Style.space(18);y:Style.space(18);width:Style.space(60);height:width;service:root.service;userId:accountCard.modelData.id;name:String(accountCard.modelData.name||"");imageTag:String(accountCard.modelData.imageTag||"");active:root.listMode}
        Column {
          x:listAvatar.x+listAvatar.width+Style.space(14);y:Style.space(19)
          width:Math.max(1,parent.width-x-Style.space(18));spacing:Style.space(5)
          DetailText {objectName:"usersCardName_"+accountCard.modelData.id;width:parent.width;text:String(accountCard.modelData.name||"—");font.pixelSize:Style.space(16);font.bold:true;maximumLineCount:1;elide:Text.ElideRight}
          DetailText {width:parent.width;text:(accountCard.modelData.administrator?qsTr("Administrator"):qsTr("User"))+(root.ownAccount(accountCard.modelData.id)?qsTr(" · You"):"");color:Commons.Color.muted;maximumLineCount:1;elide:Text.ElideRight}
          DetailText {text:accountCard.modelData.disabled?qsTr("● Disabled"):qsTr("● Enabled");color:accountCard.modelData.disabled?Commons.Color.urgent:Commons.Color.foreground;font.pixelSize:Style.space(12)}
        }
        DetailText {x:Style.space(18);y:parent.height-height-Style.space(16);width:parent.width-Style.space(36);text:accountCard.modelData.lastActivity||accountCard.modelData.lastLogin?qsTr("Last active %1").arg(root.dateLabel(accountCard.modelData.lastActivity||accountCard.modelData.lastLogin)):qsTr("No sign-in activity recorded");color:Commons.Color.muted;font.pixelSize:Style.space(12);maximumLineCount:1;elide:Text.ElideRight}
      }
      onClicked: root.select(modelData.id)
    }
    DetailText {anchors.centerIn:parent;width:parent.width;text:root.service.usersError?"":(root.searchText||root.accountFilter?qsTr("No accounts match your search or filter."):qsTr("No users returned."));horizontalAlignment:Text.AlignHCenter;color:Commons.Color.muted;visible:!root.service.usersBusy&&!root.filteredUsers.length}
  }
  Flickable {
    id: scroll
    anchors {left:parent.left;right:parent.right;top:feedback.bottom;bottom:draftFooter.top;topMargin:Style.space(8)}
    visible: !root.listMode
    contentWidth: width; contentHeight: layout.height+Style.space(16)
    clip:true; boundsBehavior:Flickable.StopAtBounds
    FastScroll {flickable:scroll}
    Column {
      id:layout
      width:scroll.width;spacing:Style.space(16)
      enabled:!root.service.usersBusy&&!root.service.usersNeedsRefresh&&!confirmation.visible
      visible:root.creating||!!root.service.usersData
      Card {
        width:parent.width
        Row {
          width:parent.width;spacing:Style.space(18)
          UserAvatar {id:selectedAvatar;objectName:"usersSelectedAvatar";width:Style.space(80);height:width;service:root.service;userId:String(root.user.id||"");imageTag:String(root.user.imageTag||"");name:root.creating?nameField.text:String(root.user.name||"");active:!root.creating&&!!root.service.usersData}
          Column {
            width:Math.max(1,parent.width-selectedAvatar.width-parent.spacing);spacing:Style.space(6)
            DetailText {objectName:"usersSelectedName";width:parent.width;text:root.creating?qsTr("Create user"):String(root.user.name||"");font.pixelSize:Style.space(22);font.bold:true}
            DetailText {width:parent.width;text:root.creating?qsTr("Give someone their own account, library access and watch history."):(root.user.administrator?qsTr("Administrator"):qsTr("User"))+" · "+(root.user.disabled?qsTr("Disabled"):qsTr("Enabled"))+(root.detail.own?qsTr(" · Your account"):"");color:Commons.Color.muted}
          }
        }
        DetailText {visible:!root.creating;width:parent.width;text:qsTr("Last login: %1\nLast activity: %2").arg(root.dateLabel(root.user.lastLogin)).arg(root.dateLabel(root.user.lastActivity));color:Commons.Color.muted}
        DetailText {visible:!root.creating;width:parent.width;text:qsTr("Account ID: %1").arg(root.user.id||"—");color:Commons.Color.muted;font.pixelSize:Style.space(12)}
        DetailText {visible:root.detail.own===true;width:parent.width;text:qsTr("Your administrator access is protected. Self-deletion, disabling and demotion are blocked. Change your own password from My profile.");color:Commons.Color.muted}
      }
      Card {
        width:parent.width
        DetailText {text:qsTr("Account details");font.pixelSize:Style.space(18);font.bold:true}
        DetailText {width:parent.width;text:qsTr("The name this person uses to sign in to Jellyfin.");color:Commons.Color.muted}
        TextField {id:nameField;objectName:"usersName";width:Math.min(parent.width,Style.space(500));placeholderText:qsTr("Account name")}
        Button {objectName:"usersRename";visible:!root.creating;text:qsTr("Save account name");bordered:true;enabled:nameField.text.trim()!==""&&nameField.text!==String(root.user.name||"");onClicked:root.confirm("name.save",qsTr("Rename %1 to %2?").arg(root.user.name).arg(nameField.text))}
      }
      Card {
        width:parent.width;visible:root.creating||root.detail.own!==true
        DetailText {text:root.creating?qsTr("Initial password"):qsTr("Password & security");font.pixelSize:Style.space(18);font.bold:true}
        DetailText {width:parent.width;text:root.creating?qsTr("Choose an initial password, then review the new account’s permissions."):qsTr("Replace this account’s login password. No reset email is sent.");color:Commons.Color.muted}
        TextField {id:password;objectName:"usersPassword";width:Math.min(parent.width,Style.space(500));password:true;placeholderText:qsTr("New password")}
        TextField {id:passwordAgain;objectName:"usersPasswordAgain";width:password.width;password:true;placeholderText:qsTr("Confirm password")}
        Flow {
          width:parent.width;spacing:Style.space(10)
          Button {objectName:"usersSavePassword";text:root.creating?qsTr("Create account…"):qsTr("Set password…");bordered:true;enabled:!root.creating||nameField.text.trim()!=="";onClicked:root.requestPassword()}
          Button {objectName:"usersRemovePassword";visible:!root.creating;text:qsTr("Remove password…");bordered:true;onClicked:root.confirm("password.remove",qsTr("Remove the password for %1? This may permit passwordless login. This does not send an email or reset link.").arg(root.user.name))}
        }
      }
      Card {
        width:parent.width;visible:!root.creating
        DetailText {text:qsTr("Permissions & library access");font.pixelSize:Style.space(18);font.bold:true}
        DetailText {width:parent.width;text:qsTr("Control what this account can do. Enable All Folders grants every library; turn it off to restrict access using Enabled Folders. Advanced lists and schedules use validated JSON arrays.");color:Commons.Color.muted}
        Button {objectName:"usersSavePolicy";text:qsTr("Save permissions…");bordered:true;enabled:root.policyDirty;onClicked:root.requestPolicySave()}
        Column {
          id: libraryReferences
          property bool expanded: false
          width:parent.width;spacing:Style.space(8)
          Button {text:(libraryReferences.expanded?"▾ ":"▸ ")+qsTr("Library ID reference");bordered:true;onClicked:libraryReferences.expanded=!libraryReferences.expanded}
          Column {
            width:parent.width;visible:libraryReferences.expanded;spacing:Style.space(8)
            Repeater {model:root.detail.libraries||[];DetailText {required property var modelData;width:parent.width;text:String(modelData.name||"—")+" · "+String(modelData.id||"");color:Commons.Color.muted}}
          }
        }
         SettingsFieldGrid {
           id:fields
           width:parent.width
           descriptors:root.service.usersData?root.detail.policyFields||[]:[]
           values:root.original
           onFieldChanged:root.revision++
        }
      }
      Card {
        width:parent.width;visible:!root.creating&&root.detail.own!==true
        border.color:Qt.alpha(Commons.Color.urgent,0.3)
        DetailText {text:qsTr("Delete account");font.pixelSize:Style.space(18);font.bold:true;color:Commons.Color.urgent}
        DetailText {width:parent.width;text:qsTr("Permanently remove this account, its watch history and preferences. Media files are not deleted. This cannot be undone.");color:Commons.Color.muted}
        Button {objectName:"usersDelete";text:qsTr("Delete user…");bordered:true;onClicked:root.confirm("delete",qsTr("Permanently delete %1 and its account data, including watched history and preferences? Media files are not deleted. Type the exact account name below to confirm.").arg(root.user.name))}
      }
    }
  }
  Card {
    id:draftFooter
    anchors {left:parent.left;right:parent.right;bottom:parent.bottom}
    visible:!root.listMode&&root.dirty
    height:visible?implicitHeight:0
    padding:Style.space(14)
    Flow {
      width:parent.width;spacing:Style.space(12)
      DetailText {text:qsTr("Unsaved changes · Save in the relevant section, or discard.");color:Commons.Color.muted}
      Button {objectName:"usersDiscard";text:qsTr("Discard edits");bordered:true;enabled:!root.service.usersBusy;onClicked:root.refresh()}
    }
  }
  Controls.Dialog {
    id:confirmation
    objectName:"usersConfirmation"
    parent:Controls.Overlay.overlay
    anchors.centerIn:parent
    width:Math.max(1,Math.min(root.width-Style.space(24),Style.space(560)))
    modal:true
    title:qsTr("Confirm user action")
    standardButtons:Controls.Dialog.Yes|Controls.Dialog.No
    closePolicy:Controls.Popup.CloseOnEscape
    contentItem:Column {
      spacing:Style.space(12)
      DetailText {width:parent.width;text:root.confirmationText}
      TextField {id:deleteName;objectName:"usersDeleteName";width:parent.width;visible:root.pendingAction==="delete";placeholderText:qsTr("Exact account name")}
    }
    onOpened:if(pendingAction==="delete")standardButton(Controls.Dialog.Yes).enabled=Qt.binding(function(){return deleteName.text===root.user.name})
    onClosed:standardButton(Controls.Dialog.Yes).enabled=true
    onAccepted:root.submit()
    onRejected:{if(root.pendingAction!=="leave")root.clearPasswords();root.pendingAction="";root.pendingArgs={};root.leaveCallback=null;deleteName.text=""}
  }
}
