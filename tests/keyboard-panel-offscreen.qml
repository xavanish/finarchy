import QtQuick
import qs.Ui

// Offscreen Qt has no layer-shell PanelWindow backend. Test the same tray
// contents/actions on a PopupCard; native Wayland tests use real KeyboardPanel.
PopupCard {
  property Item focusTarget: null
  grabFocus: true
  onOpenChanged: if(open)Qt.callLater(function(){if(open && focusTarget)focusTarget.forceActiveFocus()})
}
