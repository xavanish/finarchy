import QtQuick
import QtQuick.Controls as Controls
import qs.Commons
import "theme" as Theme
import "theme/Contrast.js" as Contrast

Controls.Dialog {
  id: root
  readonly property color surfaceColor: Contrast.over(Theme.Color.popups.background, Theme.Color.background)
  readonly property color textColor: Contrast.readable(Theme.Color.popups.text, Theme.Color.foreground, surfaceColor, 4.5)
  readonly property color mutedColor: Contrast.readable(Theme.Color.muted, textColor, surfaceColor, 4.5)
  readonly property color warningColor: Contrast.readable(Theme.Color.urgent, textColor, surfaceColor, 4.5)
  readonly property color buttonColor: Contrast.mix(surfaceColor, textColor, 0.08)

  palette.window: surfaceColor
  palette.windowText: textColor
  palette.text: textColor
  palette.base: surfaceColor
  palette.button: buttonColor
  palette.buttonText: Contrast.readable(textColor, textColor, buttonColor, 4.5)
  palette.highlight: Theme.Color.accent
  palette.dark: Theme.Color.popups.border

  background: Rectangle {
    color: root.surfaceColor
    border.color: Theme.Color.popups.border
    radius: Style.cornerRadius
  }
}
