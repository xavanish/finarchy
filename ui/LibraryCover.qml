import QtQuick

Artwork {
  id: root
  required property var service
  property string libraryId: ""
  candidates: {
    var image=service && service.libraryCoverCache ? service.libraryCoverCache[libraryId] : ""
    return image ? [image] : []
  }
  function request() {
    if(libraryId && service && typeof service.requestLibraryCover==="function")
      service.requestLibraryCover(libraryId)
  }
  Component.onCompleted: request()
  onLibraryIdChanged: request()
}
