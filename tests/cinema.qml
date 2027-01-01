import QtQuick
import QtMultimedia
import Quickshell
import "ui" as Finarchy

ShellRoot {
  id: test
  property string dir:Quickshell.env("FINARCHY_TEST_DIR")
  property int step:0
  property int ticks:0
  property var pending:[]
  property var movie:({id:"abc",type:"Movie",name:"Northbound",title:"Northbound",year:2026,localTrailer:true,
    backdropImages:["file://"+dir+"/poster.png"],images:["file://"+dir+"/poster.png"],
    runtimeTicks:66000000000,genres:["Drama","Adventure"],communityRating:8.1,criticRating:90,
    ratings:[{name:"IMDb",value:8.2,max:10}], overview:"A journey across the mountains.",
    people:[{name:"Alex",id:"aaa",type:"Actor",role:"Lead"},{name:"Lee",id:"bbb",type:"Director"}],
    editionId:"abc",editions:[{id:"abc",label:"Original",primary:true},{id:"def",label:"Extended · 2160p"}]})
  function verify(ok,msg) {
    if(!ok){console.error("ERROR: "+msg);Qt.quit()}
    else console.log("PASS: "+msg)
  }
  function find(item,name) {
    if (item.objectName===name) return item
    for (var c of item.children || []) { var found=find(c,name); if(found)return found }
    return null
  }
  function last(method) {return pending.filter(x=>x.method===method).slice(-1)[0]}
  Finarchy.Service {
    id:fixture
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    server:"https://mock.invalid";userId:"aaa"
    detail:test.movie
    function call(method,params,callback) {test.pending.push({method:method,params:params,callback:callback})}
  }
  Window {
    id:window
    visible:true; width:880; height:960; color:"#131820"
    Finarchy.Details {id:page;anchors.fill:parent;service:fixture}
  }
  Timer {
    interval:100; running:true;repeat:true
    onTriggered:{
      if(++test.ticks>110){console.error("ERROR: cinema deadline at step "+test.step);Qt.quit();return}
      if(test.step===0){
        if(!test.last("relatedTitles"))return
        test.verify(test.find(page,"finarchyDetailBanner").width===window.width,"full-width detail backdrop")
        test.verify(!test.last("preview")&&!test.last("play"),"opening details does not start media")
        test.last("relatedTitles").callback({items:[{id:"fff",name:"South",type:"Movie"}]},"")
        test.verify(page.similar.length===1,"similar titles loaded")
        var person=test.find(page,"finarchyPerson")
        person.select()
        var old=test.last("relatedTitles")
        page.loadRelated(test.movie.people[1])
        test.last("relatedTitles").callback({items:[{id:"eee",type:"Movie",name:"East"}]},"")
        old.callback({items:[]},"")
        test.verify(page.credits.length===1 && page.personId==="bbb","late credits cannot overwrite a different person")
        var edition=test.find(page,"finarchyEdition")
        test.verify(edition.visible && edition.currentIndex===0,"original edition selected")
        edition.chosen(1)
        test.verify(test.last("details").params.editionId==="def","changing edition refreshes stream data")
        test.last("details").callback(Object.assign({},test.movie,{editionId:"def",selectedSubtitle:7}),"")
        test.verify(page.alternate && fixture.selectedSubtitle===7 && !test.find(page,"finarchyHostGroup").enabled,"alternate edition uses its own tracks")
        fixture.play(fixture.detail,false)
        test.verify(test.last("play").params.editionId==="def" && test.last("play").params.subtitleIndex===7,"Play forwards selected edition and subtitles")
        test.last("play").callback(null,"Cancelled fixture")
        test.find(page,"finarchyLocalTrailer").clicked()
        var late=test.last("preview")
        fixture.closePreview()
        late.callback({url:"http://127.0.0.1:42/play/"+"a".repeat(64)},"")
        test.verify(!fixture.previewUrl && !!test.last("closePreview"),"dismissed late trailer released")
        fixture.lastError=""
        page.grabToImage(result=>result.saveToFile(test.dir+"/details.png"))
        test.step++
      }else if(test.step===1){
        fixture.previewUrl="file://"+test.dir+"/sample.mp4"
        test.step++
      }else if(test.step===2){
        var popup=page.data.find(x=>x.objectName==="finarchyTrailer")
        var media=popup.contentItem.data.find(x=>x.objectName==="finarchyTrailerMedia")
        if(test.ticks===15)console.log("Preview visible, status, state, time:",popup.visible,media.mediaStatus,media.playbackState,media.position)
        if(!popup.visible || media.position<200)return
        test.verify(!fixture.playing && !test.last("playback"),"embedded trailer decodes without watch reports")
        popup.close()
        test.step++
      }else if(test.step===3){
        test.verify(!fixture.previewUrl,"closing the dialog releases the trailer")
        var rows=[]
        for(var i=1;i<=13;i++) rows.push({id:String(i),type:"Episode",name:"Journey "+i,progress:35})
        fixture.detail={id:"ddd",type:"Season",isFolder:true,children:rows}
        window.width=480
        test.step++
      }else if(test.step===4){
        var grid=test.find(page,"finarchyEpisodeGrid")
        test.verify(grid.visible && grid.entries.length===13 && grid.columns>=1,"narrow season grid")
        grid.pageIndex=1
        test.verify(test.find(grid,"finarchyMediaCard").entry.name==="Journey 13","last episode is reachable")
        window.width=880
        fixture.clientSettings={trailerAutoplay:true}
        fixture.inspect(test.movie)
        test.last("details").callback(test.movie,"")
        test.verify(fixture.trailerCandidate==="abc" && !fixture.automaticPreview,"opt-in waits for a fresh movie and dwell")
        test.step++
      }else if(test.step===5){
        if(!fixture.automaticPreview || !fixture.previewLoading)return
        test.verify(test.last("preview").params.itemId==="abc","automatic preview requests only the current local trailer")
        fixture.previewLoading=false
        fixture.previewUrl="file://"+test.dir+"/sample.mp4"
        test.step++
      }else{
        const view=test.find(page,"finarchyMutedTrailer")
        const player=view?.data.find(x=>x.objectName==="mutedTrailerMedia")
        if(!player || player.position<200)return
        test.verify(player.audioOutput.muted && player.audioOutput.volume===0 && !fixture.playing && !test.last("playback"),"automatic preview is silent and separate from watch history")
        test.find(page,"stopAutomaticTrailer").clicked()
        test.verify(!fixture.previewUrl && !fixture.automaticPreview && !fixture.trailerCandidate,"stopped preview does not restart")
        console.log("CINEMA_DONE")
        Qt.quit()
      }
    }
  }
}
