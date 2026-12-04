import QtQuick

// Bundled app identity, independent of server branding and network availability.
Image {
  source: Qt.resolvedUrl("assets/finarchy-logo.png")
  sourceSize.width: 128
  sourceSize.height: 128
  fillMode: Image.PreserveAspectFit
  smooth: true
  mipmap: true
}
