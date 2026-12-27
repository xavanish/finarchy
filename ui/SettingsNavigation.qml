import QtQuick
import qs.Commons
import "theme" as Commons
import "settings" as Settings

Column {
  id: root
  required property var service
  property string selectedPage: ""
  property int selectedTab: 0
  property bool blocked: false
  signal requested(string page, int tab)
  readonly property bool administrator: !!service && service.account && service.account.administrator === true && !service.accountError
  spacing: Style.space(18)
  Settings.Button { width: parent.width; text: qsTr("←  Back to browsing"); leftAlign: true; bordered: true; enabled: !root.blocked; onClicked: root.requested("home",0) }
  NavigationGroup {
    title: qsTr("YOUR ACCOUNT")
    entries: [{tab:0,label:qsTr("Profile")},{tab:3,label:qsTr("Shared preferences")},{tab:1,label:qsTr("Password & security")},{tab:2,label:qsTr("Access & permissions")}]
  }
  NavigationGroup {
    title: qsTr("ON THIS DEVICE")
    entries: [{tab:4,label:qsTr("Display")},{tab:5,label:qsTr("Home")},{tab:6,label:qsTr("Playback")},{tab:7,label:qsTr("Subtitles")},{tab:8,label:qsTr("Controls")},{tab:9,label:qsTr("Performance")}]
  }
  NavigationGroup {
    title: qsTr("SERVER ADMINISTRATION")
    visible: root.administrator
    entries: visible ? [{page:"dashboard",label:qsTr("Dashboard")},{page:"users",label:qsTr("Users")},{page:"libraries",label:qsTr("Libraries")},{page:"plugins",label:qsTr("Plugins")},{page:"tasks",label:qsTr("Scheduled tasks")}] : []
  }
  component NavigationGroup: Column {
    id: group
    required property string title
    required property var entries
    width: root.width
    spacing: Style.space(3)
    Settings.DetailText {
      width: parent.width; leftPadding: Style.space(14); bottomPadding: Style.space(4)
      text: group.title; font.pixelSize: Style.space(11); font.letterSpacing: 1.2
      font.weight: Font.DemiBold; color: Commons.Color.settings.sidebarText
    }
    Repeater {
      model: group.entries
      Settings.Button {
        required property var modelData
        readonly property string page: modelData.page || "profile"
        readonly property int tab: modelData.tab || 0
        objectName: modelData.page ? "settingsAdmin_"+page : "settingsProfile_"+tab
        width: group.width; leftAlign: true
        text: modelData.label
        selected: root.selectedPage===page && (page!=="profile" || root.selectedTab===tab)
        enabled: !root.blocked
        onClicked: root.requested(page,tab)
      }
    }
  }
}
