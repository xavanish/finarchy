import QtQuick
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property int checks:0
  property int failures:0
  function verify(ok,label) { checks++;if(!ok)failures++;console.log((ok?"SUBTITLE_OK: ":"SUBTITLE_FAIL: ")+label) }
  Finarchy.Service {
    id: state
    backendEnabled:false
    configured:true
    server:"https://server.example.invalid"
    userId:"viewer"
    property var calls:[]
    function call(method,params,callback) { calls=calls.concat([{method:method,params:params,callback:callback}]) }
  }
  Timer {
    interval:100;running:true
    onTriggered: {
      var movie={id:"abc",type:"Movie"}
      state.inspect(movie)
      state.calls.slice(-1)[0].callback({id:"abc",type:"Movie",selectedSubtitle:2,subtitles:[{index:2}]},"")
      test.verify(state.selectedSubtitle===2,"details restore the account's server-selected track")
      state.play(state.detail,false)
      test.verify(state.calls.slice(-1)[0].params.subtitleIndex===2,"details playback preserves the selected track")
      state.chooseSubtitle(2)
      var choice=state.calls.slice(-1)[0]
      test.verify(choice.method==="rememberSubtitle" && choice.params.track.index===2 && choice.params.itemId==="abc","Details saves only an explicit track choice")
      state.chooseSubtitle(-1)
      test.verify(state.calls.slice(-1)[0].params.index===-1 && state.detail.selectedSubtitle===-1,"Off updates saved and cached choice")
      state.play(state.detail,false)
      test.verify(state.calls.slice(-1)[0].params.subtitleIndex===-1,"explicit Off is not replaced by a remembered subtitle")
      state.homeView()
      state.play(movie,false)
      test.verify(state.calls.slice(-1)[0].params.subtitleIndex===undefined,"Home playback lets the backend resolve the current server preference")
      state.playing={itemId:"abc",playSessionId:"active"}
      state.chooseSubtitle(7)
      choice=state.calls.slice(-1)[0]
      test.verify(choice.method==="rememberSubtitle" && choice.params.playSessionId==="active" && choice.params.index===7,"Home player saves manual choice against the active session")
      state.playing=null
      state.play(movie,false,{subtitleIndex:3})
      test.verify(state.calls.slice(-1)[0].params.subtitleIndex===3,"quality/recovery explicit selection still wins")
      state.inspect(movie)
      var old=state.calls.slice(-1)[0]
      state.inspect({id:"def",type:"Movie"})
      var current=state.calls.slice(-1)[0]
      old.callback({id:"abc",selectedSubtitle:2},"")
      test.verify(state.detail.id==="def"&&state.selectedSubtitle===-1,"late details cannot restore subtitles onto a different item")
      current.callback({id:"def",selectedSubtitle:-1},"")
      test.verify(state.selectedSubtitle===-1,"server Off preference remains Off")
      state.detailHistory=[{id:"abc",type:"Movie",selectedSubtitle:2}]
      state.backDetails()
      test.verify(state.selectedSubtitle===2,"Back restores the previous details selection")
      for (var type of ["Series","Season"]) {
        state.detail={id:"aaa",type:type,isFolder:true}
        state.selectedSubtitle=-1
        state.play(state.detail,false)
        var call=state.calls.slice(-1)[0]
        test.verify(call.method==="play" && call.params.subtitleIndex===undefined,type+" uses resolved episode preferences")
      }
      console.log("SUBTITLE_RESULT: "+JSON.stringify({checks:checks,failures:failures}))
      Qt.exit(failures?1:0)
    }
  }
}
