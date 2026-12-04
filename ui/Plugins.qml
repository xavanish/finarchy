import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Commons
import qs.Ui
import "settings"

Item {
  id: root
  objectName: "finarchyPlugins"
  required property var service
  property var selected: null
  property string pendingAction: ""
  property var pendingArgs: ({})
  property string confirmationText: ""
  property bool leaveApproved: false
  readonly property var overview: service.pluginsData || ({})
  readonly property bool catalog: service.pluginsTab === "catalog"
  readonly property var releases: catalog && selected ? selected.versions || [] : []
  readonly property var release: releases[versions.currentIndex] || ({})
  readonly property var rows: {
    var all = (catalog ? overview.catalog : overview.installed) || []
    var query = search.text.trim().toLowerCase()
    return query ? all.filter(p => String(p.name + " " + (p.owner || "") + " " + (p.category || "")).toLowerCase().indexOf(query) !== -1) : all
  }
  function requestLeave(callback) { if (!service.pluginsSaving) { confirmation.close(); pendingAction=""; pendingArgs={}; leaveApproved=true; callback() } }
  function requestBack() { if(service.pluginsSaving)return; if(selected){selected=null;return} service.closePlugins() }
  function load(tab) { if(service.pluginsBusy)return; selected=null; service.loadPlugins(tab) }
  function choose(row) { if(service.pluginsBusy)return; selected=row; versions.currentIndex=releases.length ? 0 : -1 }
  function confirm(action) {
    if(service.pluginsBusy || service.pluginsNeedsRefresh || !selected)return
    var v = action === "uninstall" ? selected : release
    if(action === "uninstall" && !selected.canUninstall)return
    if(action === "install" && !release.canInstall)return
    if(action === "update" && !release.canUpdate)return
    pendingAction=action
    pendingArgs={pluginId:selected.id,version:v.version,revision:v.revision}
    removeName.text=""
    confirmationText=action === "uninstall"
      ? qsTr("Uninstall %1, version %2? Its functionality will become unavailable. Plugin-specific configuration may be affected; have a server backup. No media deletion or server restart is requested. Type the exact plugin name to confirm.").arg(selected.name).arg(v.version)
      : qsTr("%1 %2, version %3?\nRepository: %4 (%5)\nDeclared minimum Jellyfin ABI: %6\n\nPlugins execute code on your Jellyfin server and can access its files and credentials. Only continue if you trust this configured repository and plugin. Meeting the declared minimum ABI does not guarantee compatibility. Jellyfin performs installation; Finarchy does not independently verify plugin authenticity. A restart may be required, but Finarchy will NEVER restart Jellyfin.").arg(action === "update" ? qsTr("Update") : qsTr("Install")).arg(selected.name).arg(v.version).arg(v.repository || qsTr("Unnamed repository")).arg(v.repositoryHost || "—").arg(v.targetAbi || "—")
    confirmation.open()
  }
  function submit() {
    var action=pendingAction,args=Object.assign({},pendingArgs)
    pendingAction="";pendingArgs={}
    if(action === "uninstall")args.confirmName=removeName.text
    removeName.text=""
    if(action)service.pluginsRequest(action,args)
  }
  Connections {
    target:root.service
    function onPluginsDataChanged(){root.selected=null}
  }
  SettingsHeading { id: heading; width: parent.width; title: qsTr("Plugins"); description: qsTr("Installed extensions and available releases. Nothing installs automatically.") }
  Flow {
    id:toolbar
    anchors.top: heading.bottom; anchors.topMargin: Style.space(16)
    width:parent.width
    spacing:Style.space(10)
    Button {objectName:"pluginsBack";text:qsTr("Back");bordered:true;enabled:!root.service.pluginsSaving;onClicked:root.requestBack()}
    Button {objectName:"pluginsInstalled";text:qsTr("Installed");bordered:true;selected:!root.catalog;enabled:!root.service.pluginsBusy;onClicked:root.load("list")}
    Button {objectName:"pluginsCatalog";text:qsTr("Catalog");bordered:true;selected:root.catalog;enabled:!root.service.pluginsBusy;onClicked:root.load("catalog")}
    Button {objectName:"pluginsRefresh";text:qsTr("Refresh");bordered:true;enabled:!root.service.pluginsBusy;onClicked:root.load(root.service.pluginsTab)}

  }
  Flickable {
    id:scroll
    anchors {left:parent.left;right:parent.right;top:toolbar.bottom;bottom:parent.bottom;topMargin:Style.space(16)}
    contentWidth:width
    contentHeight:layout.height+Style.space(16)
    clip:true
    boundsBehavior:Flickable.StopAtBounds
    FastScroll {flickable:scroll}
    Column {
      id:layout
      width:scroll.width
      spacing:Style.space(14)
      DetailText {width:parent.width;text:qsTr("Installed plugins and configured-repository catalog. Opening this page installs nothing. No plugin configuration, repository edits, downgrades or automatic Jellyfin restarts.");color:Commons.Color.muted}
      DetailText {visible:root.service.pluginsBusy;text:root.service.pluginsSaving?qsTr("Submitting plugin change… Do not retry until the result is known."):qsTr("Loading plugins…")}
      DetailText {objectName:"pluginsError";width:parent.width;visible:root.service.pluginsError!=="";text:root.service.pluginsError;color:Commons.Color.urgent}
      DetailText {width:parent.width;visible:root.service.pluginsNeedsRefresh;text:qsTr("Refresh before another change. The previous request may already have applied; do not blindly retry.");color:Commons.Color.urgent}
      DetailText {objectName:"pluginsNotice";width:parent.width;visible:root.service.pluginsNotice!=="";text:root.service.pluginsNotice}
      DetailText {objectName:"pluginsRestartPending";width:parent.width;visible:root.overview.restartPending===true;text:qsTr("Jellyfin reports a pending restart. Arrange it separately when safe; Finarchy will not restart your server.");color:Commons.Color.urgent}
      DetailText {visible:(root.overview.installingCount||0)>0;text:qsTr("Jellyfin reports %1 installation(s) in progress. Refresh to update.").arg(root.overview.installingCount||0)}
      DetailText {width:parent.width;visible:!!root.service.pluginsData;text:qsTr("Server version: %1 · Some changes take effect only after a separate Jellyfin restart.").arg(root.overview.serverVersion||"—");color:Commons.Color.muted}
       Card {
         width:parent.width
         visible:!root.selected
        spacing:Style.space(10)
        TextField {id:search;objectName:"pluginsSearch";width:Math.min(parent.width,Style.space(520));placeholderText:qsTr("Filter plugins by name, author or category")}
        DetailText {text:root.catalog?qsTr("Catalog · %1 matching plugins").arg(root.rows.length):qsTr("Installed · %1 matching versions").arg(root.rows.length);font.pixelSize:Style.space(18)}
        DetailText {visible:!root.service.pluginsBusy&&!root.service.pluginsError&&!root.rows.length;text:qsTr("No matching plugins returned.")}
        Repeater {
          model:root.rows
          Button {
            required property var modelData
            objectName:"pluginsEntry_"+modelData.id+(root.catalog?"":"_"+modelData.version)
             width:parent.width
            leftAlign:true
            bordered:true
            text:String(modelData.name||"—")+" · "+(root.catalog?String(modelData.owner||qsTr("Unknown author"))+" · "+String(modelData.category||"—"):String(modelData.version||"—")+" · "+String(modelData.status||qsTr("Unknown status")))
            enabled:!root.service.pluginsBusy
            onClicked:root.choose(modelData)
          }
        }
      }
       Card {
         width:parent.width
         visible:!!root.selected
        enabled:!root.service.pluginsBusy&&!root.service.pluginsNeedsRefresh&&!confirmation.visible
        spacing:Style.space(12)
        DetailText {objectName:"pluginsSelectedName";width:parent.width;text:root.selected?String(root.selected.name||""):"";font.pixelSize:Style.space(20)}
        DetailText {width:parent.width;text:root.selected?String(root.selected.description||root.selected.overview||""):""}
        DetailText {width:parent.width;visible:!root.catalog;text:root.selected?qsTr("Version: %1 · Status: %2\nPlugin ID: %3").arg(root.selected.version||"—").arg(root.selected.status||"—").arg(root.selected.id||"—"):""}
        Button {objectName:"pluginsUninstall";visible:!root.catalog;text:qsTr("Uninstall this version…");bordered:true;enabled:!!root.selected&&root.selected.canUninstall===true;onClicked:root.confirm("uninstall")}
        DetailText {width:parent.width;visible:!root.catalog&&!!root.selected&&root.selected.canUninstall!==true;text:qsTr("This version is bundled, protected, already deleted, or has an unsupported version format. Jellyfin does not allow uninstalling it here.");color:Commons.Color.muted}
        Button {objectName:"pluginsFindReleases";visible:!root.catalog;text:qsTr("Find releases in catalog");bordered:true;onClicked:{search.text=root.selected.name;root.load("catalog")}}
        Column {
          width:parent.width
          visible:root.catalog
          spacing:Style.space(12)
          DetailText {width:parent.width;text:root.selected?qsTr("Author: %1 · Category: %2\nPlugin ID: %3").arg(root.selected.owner||"—").arg(root.selected.category||"—").arg(root.selected.id||"—"):""}
          Controls.ComboBox {
            id:versions
            objectName:"pluginsVersions"
            width:Math.min(parent.width,Style.space(650))
            model:root.releases.map(v=>String(v.version||"—")+" · "+String(v.repository||qsTr("Unnamed repository")))
            contentItem:DetailText {text:versions.currentText;verticalAlignment:Text.AlignVCenter;elide:Text.ElideRight}
            delegate:Controls.ItemDelegate {
              required property var modelData
              required property int index
              width:versions.width
              contentItem:DetailText {text:String(modelData);elide:Text.ElideRight}
              highlighted:versions.highlightedIndex===index
            }
          }
          DetailText {objectName:"pluginsReleaseDetails";width:parent.width;text:qsTr("Repository: %1 (%2)\nDeclared minimum ABI: %3 · %4\nPublished: %5").arg(root.release.repository||"—").arg(root.release.repositoryHost||"—").arg(root.release.targetAbi||"—").arg(root.release.minimumAbiMet?qsTr("minimum met; compatibility is not guaranteed"):qsTr("minimum not met or unknown")).arg(root.release.timestamp||"—")}
          DetailText {width:parent.width;text:String(root.release.changelog||qsTr("No changelog provided."))}
          Flow {
            width:parent.width
            spacing:Style.space(10)
            Button {objectName:"pluginsInstall";text:qsTr("Install selected version…");bordered:true;enabled:root.release.canInstall===true;onClicked:root.confirm("install")}
            Button {objectName:"pluginsUpdate";text:qsTr("Update to selected version…");bordered:true;enabled:root.release.canUpdate===true;onClicked:root.confirm("update")}
          }
          DetailText {width:parent.width;visible:root.release.canInstall!==true&&root.release.canUpdate!==true;text:qsTr("Unavailable: already installed/not newer, a change is awaiting restart, minimum ABI is unmet/unknown, or sources are not HTTPS in an enabled configured repository. Reinstalling/downgrading is not supported.");color:Commons.Color.muted}
        }
      }
    }
  }
  Controls.Dialog {
    id:confirmation
    objectName:"pluginsConfirmation"
    parent:Controls.Overlay.overlay
    anchors.centerIn:parent
    width:Math.max(1,Math.min(root.width-Style.space(24),Style.space(620)))
    modal:true
    title:qsTr("Confirm plugin action")
    standardButtons:Controls.Dialog.Yes|Controls.Dialog.No
    closePolicy:Controls.Popup.CloseOnEscape
    contentItem:Column {
      spacing:Style.space(12)
      DetailText {width:parent.width;text:root.confirmationText}
      TextField {id:removeName;objectName:"pluginsRemoveName";width:parent.width;visible:root.pendingAction==="uninstall";placeholderText:qsTr("Exact plugin name")}
    }
    onOpened:if(root.pendingAction==="uninstall")standardButton(Controls.Dialog.Yes).enabled=Qt.binding(function(){return !!root.selected&&removeName.text===root.selected.name})
    onClosed:standardButton(Controls.Dialog.Yes).enabled=true
    onAccepted:root.submit()
    onRejected:{root.pendingAction="";root.pendingArgs={};removeName.text=""}
  }
}
