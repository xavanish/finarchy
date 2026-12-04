import QtQuick
import qs.Commons
import "theme" as Commons

Column {
  property string title: ""
  property string description: ""
  property string category: qsTr("DASHBOARD")
  spacing: Style.space(10)
  DetailText { text: parent.category; color: Commons.Color.settings.action; font.pixelSize: Style.space(11); font.letterSpacing: 1.5; font.weight: Font.DemiBold }
  DetailText { width: parent.width; text: parent.title; font.pixelSize: Style.space(30); font.weight: Font.DemiBold }
  DetailText { width: parent.width; text: parent.description; color: Commons.Color.muted; visible: text !== "" }
}
