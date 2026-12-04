import QtQuick
import QtTest as Testing
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int checks: 0
  property int failures: 0
  function verify(ok,label) { checks++; if(!ok)failures++; console.log((ok?"LIBRARY_IMAGE_OK: ":"LIBRARY_IMAGE_FAIL: ")+label) }
  function find(item,name) { if(!item)return null; if(item.objectName===name)return item; for(var child of item.children||[]){var found=find(child,name);if(found)return found} return null }
  Finarchy.Service {
    id: state
    backendEnabled:false
    configured:true
    server:"https://one.example.invalid"
    userId:"viewer"
    account:({administrator:true})
    librariesOpen:true
    property var calls:[]
    function call(method,params,callback) { calls=calls.concat([{method:method,params:params,callback:callback}]) }
  }
  Testing.TestEvent {id:pointer}
  FloatingWindow {
    visible:true
    implicitWidth:800;implicitHeight:700
    Finarchy.Libraries {id:page;anchors.fill:parent;service:state}
  }
  Timer {
    interval:200;running:true
    onTriggered: {
      var library={id:"dddddddddddddddddddddddddddddddd",name:"Test library",type:"movies",paths:["/sample"],images:[]}
      var expected={name:library.name,type:library.type,paths:library.paths}
      state.librariesList=[library]
      test.verify(test.find(page,"librariesImage_"+library.id)!==null,"library list includes a cover preview")
      state.libraryAdminData={library:library,expected:expected,options:{},optionFields:[]}
      var button=test.find(page,"librariesEditImages")
      test.verify(button.visible&&button.enabled,"selected library offers Edit images")
      button.clicked()
      var read=state.calls.slice(-1)[0]
      test.verify(read.method==="libraries"&&read.params.action==="images.get"
        && read.params.libraryId===library.id&&read.params.expected.name===library.name
        && state.actionMode==="images","existing editor reads images through the guarded library route")
      read.callback({images:[]},"")
      var count=state.calls.length
      state.closeItemAction()
      test.verify(state.calls.length===count&&!state.actionLibraryContext,"closing editor sends no mutation")
      test.find(page,"librariesName").text="Unsaved name"
      test.verify(!button.enabled,"unsaved library draft prevents opening image editor")
      test.find(page,"librariesName").text=library.name
      state.editLibraryImages(library,expected)
      state.calls.slice(-1)[0].callback({images:[]},"")
      state.actionRequest("images.upload",{confirmed:true,path:"/synthetic.png",imageType:"Primary"})
      var write=state.calls.slice(-1)[0]
      test.verify(write.method==="libraries"&&write.params.action==="images.upload"
        && write.params.libraryId===library.id&&write.params.confirmed,"upload targets only selected library")
      write.callback(null,"Uncertain write")
      test.verify(state.librariesNeedsRefresh&&state.actionError==="Uncertain write","uncertain image save requires explicit refresh")
      count=state.calls.length
      state.actionRequest("images.upload",{confirmed:true,path:"/synthetic.png",imageType:"Primary"})
      test.verify(state.calls.length===count,"uncertain image save cannot be blindly retried")
      state.closeItemAction();state.librariesNeedsRefresh=false
      state.editLibraryImages(library,expected)
      state.calls.slice(-1)[0].callback({images:[]},"")
      state.requestLibraryCover("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee")
      var cover=state.calls.slice(-1)[0]
      state.server="https://two.example.invalid"
      cover.callback({image:"data:image/png;base64,AAAA"},"")
      test.verify(state.libraryCoverCache["eeeeeeeeeeeeeeeeeeeeeeeeeeee"]===undefined,"late cover response cannot populate another server's cache")
      count=state.calls.length
      state.actionRequest("images.delete",{confirmed:true,imageType:"Primary",index:0})
      test.verify(state.calls.length===count,"old-server image intent never reaches another server")
      console.log("LIBRARY_IMAGE_RESULT: "+JSON.stringify({checks:checks,failures:failures}))
      Qt.exit(failures?1:0)
    }
  }
}
