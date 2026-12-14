import QtQuick
import qs.Commons
import qs.Ui

TextField {
  password: true
  // Reading font.pixelSize while setting another member of font loops in Qt.
  font.letterSpacing: !revealed && text.length > 0 ? Math.round(Style.font.body * 0.25) : 0
}
