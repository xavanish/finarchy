import QtQuick
import Quickshell
import Quickshell.Hyprland
import QtTest as Testing
import "ui" as Finarchy

// Local silent clip only. Native mode manipulates this fixture's window.
ShellRoot {
  id: test
  readonly property bool nativeWindow: Quickshell.env("QT_QPA_PLATFORM")==="wayland" && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
  readonly property bool mpv: Quickshell.env("FINARCHY_TEST_PIP_MPV")==="1"
  property int step: 0
  property int stops: 0
  property var original: null
  property var session: null
  property real position: 0
  property bool captured:false
  // The compositor may transfer keyboard focus when the pinned window moves.
  // Only reactivate this disposable fixture for synthetic key events.
  function focusFixture(p) {
    if (p.Window.active) return true
    const w=Hyprland.toplevels.values.find(t=>t.lastIpcObject?.pid===Quickshell.processId)?.lastIpcObject
    if (w && /^0x[0-9a-f]+$/i.test(w.address))
      Hyprland.dispatch(`function()
        local w=hl.get_window("address:${w.address}")
        if w and w.pid==${Quickshell.processId} and w.class=="org.quickshell" then
          hl.dispatch(hl.dsp.focus({window=w}))
        end
      end`)
    return false
  }
  function find(item,name) {
    if (!item || item.objectName===name) return item
    for (const child of item.children || []) {
      const result=find(child,name)
      if (result) return result
    }
    return null
  }
  function check(condition,label) {
    if (!condition) { console.error("ERROR: "+label); Qt.quit() }
    else console.log("PASS: "+label)
  }
  Finarchy.Service {
    id: service
    backendEnabled:false; configured:true; ready:true; windowOpen:true
    clientSettings:({defaultVolume:0,ambientLight:true})
    detail:({id:"abc",type:"Movie",title:"Local fixture"})
    playing:({url:"file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/sample.mp4",
              itemId:"abc",title:"Finarchy local fixture",playSessionId:"pip-test",type:"Movie",
              playMethod:"DirectPlay",advanced:test.mpv,positionMs:1000,startPaused:true,
              startVolume:0,startMuted:true,reportProgress:false,selectedSubtitle:2,
              timeline:{chapters:[{ms:0,name:"Intro"},{ms:2500,name:"Second",image:"file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/poster.png"}],
                trickplay:{width:160,height:90,rows:2,cols:3,count:6,interval:1000,urls:["file://"+Quickshell.env("FINARCHY_TEST_DIR")+"/poster.png"]}},
              subtitles:[{index:2,external:true,text:true,label:"Local captions"}]})
    function call(method,args,callback) {
      if (method==="play") test.check(false,"unexpected second playback")
      if (method==="stop") { test.stops++; callback({},"") }
      if (method==="subtitle") callback({cues:[{start:0,end:5800,text:"Example"}]},"")
    }
  }
  readonly property var fixture:service
  Finarchy.App { id:app; service:test.fixture; opened:true }
  Testing.TestEvent { id:input }
  Timer {
    interval: 180; repeat:true; running:true
    onTriggered:{
      const content=app.data[0].contentItem
      const p=test.find(content,test.mpv?"finarchyAdvancedPlayer":"finarchyPlayer")
      const timeline=test.find(content,"finarchyTimeline")
      const timing=p?.sessionControls
      if (test.step===0) {
        if (!p || !(test.mpv ? p.ready && p.state.sid>0 : p.restorePauseSettled && p.captionText)) return
        test.original=p
        test.session=service.playing
        test.position=test.mpv?p.position:p.playbackMedia.position
        test.check(p.paused && p.muted,"starts paused and muted")
        test.check(timing.parseTime("0:04")===4000 && timing.parseTime("0:00:02")===2000 &&
          timing.parseTime("0:61")===-1 && timing.parseTime("1:00")===-1,"timestamp bounds")
        if(test.nativeWindow && !test.focusFixture(p))return
        p.forceActiveFocus()
        input.keyClick(Qt.Key_L,Qt.NoModifier,0)
        timing.endSection()
        test.check(timing.markA>=0 && !timing.looping,"rejects short loop")
        input.keyClick(Qt.Key_BracketRight,Qt.NoModifier,0)
        timing.setRate(4)
        test.check(test.find(content,"finarchyAmbient").active===(Quickshell.env("QT_QPA_PLATFORM")==="wayland"),"ambient frame respects graphics backend")
        if (test.nativeWindow) test.find(content,"finarchyAmbient").grabToImage(result=>{
          test.captured=result.saveToFile(Quickshell.env("FINARCHY_TEST_DIR")+"/ambient.png")
        })
        input.mouseMove(timeline,timeline.width*0.75,timeline.height/2,0,Qt.NoButton,Qt.NoModifier)
        test.step=-3
      } else if (test.step===-3) {
        const tile=test.find(content,"finarchyTrickplaySheet")
        if (tile.status!==Image.Ready) {
          if (!test.nativeWindow || test.focusFixture(p))
            input.mouseMove(timeline,timeline.width*0.75,timeline.height/2,0,Qt.NoButton,Qt.NoModifier)
          return
        }
        test.check(timeline.index===1 && timeline.frame===4 && tile.y<0 && tile.x<0,"hover selects the correct sheet cell and chapter")
        test.find(content,"finarchyChapters").clicked()
        test.step=-2
      } else if (test.step===-2) {
        test.check(timeline.browsing,"chapter browser opens")
        timeline.select(1)
        test.step=-1
      } else if (test.step===-1) {
        test.position=test.mpv?p.position:p.playbackMedia.position
        if (Math.abs(test.position-2500)>150) return
        test.check(!timeline.browsing && p.paused && p===test.original,"chapter selection seeks without changing playback state")
        test.check(p.sample().playbackRate===1.25,"engine applies speed while paused")
        timing.endSection()
        test.check(timing.looping,"sets section end")
        test.step=-4
      } else if (test.step===-4) {
        if(Math.abs(timing.positionMs-timing.markA)>200)return
        test.check(p.paused,"section return preserves pause")
        p.togglePause()
        test.step=-5
      } else if (test.step===-5) {
        if(timing.positionMs<1800)return
        test.step=-6
      } else if (test.step===-6) {
        if(timing.positionMs>1600)return
        test.check(timing.looping && !p.paused,"engine repeats section while advancing")
        timing.manualSeek()
        timing.arm(5)
        test.check(!timing.looping && timing.remaining===300,"manual seek clears loop and timer is armed")
        timing.tick(timing.deadline)
        test.step=-7
      } else if (test.step===-7) {
        if(!p.paused)return
        if(test.nativeWindow && !test.focusFixture(p))return
        test.check(!timing.deadline && p===test.original && test.stops===0,"timer pauses without ending session")
        p.forceActiveFocus()
        input.keyClick(Qt.Key_Backslash,Qt.NoModifier,0)
        test.step=-8
      } else if (test.step===-8) {
        if(p.sample().playbackRate!==1)return
        test.position=timing.positionMs
        service.desktopControl("mute")
        test.step=1
      } else if (test.step===1) {
        if (p.muted) return
        service.desktopControl("mute")
        service.desktopControl("pause")
        test.step++
      } else if (test.step===2) {
        if (p.paused || (test.mpv?p.position:p.playbackMedia.position)<test.position+200) return
        service.desktopControl("pause")
        test.step++
      } else if (test.step===3) {
        if (!p.paused) return
        test.position=test.mpv?p.position:p.playbackMedia.position
        test.check(p.muted && p===test.original,"bar controls preserve player identity")
        test.check(p.sample().playbackRate===1,"normal speed shortcut resets engine")
        service.desktopControl("pip")
        if (!test.nativeWindow) {
          test.check(!app.pictureInPicture && !app.canPin,"unsupported desktop leaves normal window intact")
          console.log("PIP_DONE")
          Qt.quit()
          return
        }
        test.step++
      } else if (test.step===4) {
        if (!app.pinned || p.width>645 || Math.abs(p.width/p.height-16/9)>0.03) return
        if (!test.focusFixture(p)) return
        test.check(test.captured,"ambient sample captured")
        test.check(p===test.original && service.playing===test.session && test.stops===0,"pin keeps original playback and session")
        test.check(!test.find(content,"finarchyAmbient").active,"PiP suspends ambient rendering")
        test.check(Math.abs((test.mpv?p.position:p.playbackMedia.position)-test.position)<150 && (test.mpv?p.subtitle===2:!!p.captionText),"position and subtitles survive pinning")
        test.check(test.find(content,"pipRestore").visible && !test.find(content,"finarchyHeader").visible,"compact controls replace header")
        input.mouseMove(p,p.width/2,p.height/2,0,Qt.NoButton,Qt.NoModifier)
        p.forceActiveFocus()
        input.keyClick(Qt.Key_Escape,Qt.NoModifier,0)
        test.step++
      } else if (test.step===5) {
        if (app.pictureInPicture || !test.find(content,"finarchyHeader").visible) return
        if (!test.focusFixture(p)) return
        test.check(p===test.original && p.paused && test.stops===0,"restore keeps paused state")
        p.forceActiveFocus()
        input.keyClick(Qt.Key_P,Qt.ControlModifier,0)
        test.step++
      } else if (test.step===6) {
        if (!app.pinned || Math.abs(p.width/p.height-16/9)>0.03) return
        test.check(true,"Ctrl+P pins again after Escape")
        test.find(content,"pipStop").clicked()
        test.step++
      } else {
        test.check(!service.playing && !app.pictureInPicture && test.stops===1,"stop restores browsing exactly once")
        console.log("PIP_DONE")
        Qt.quit()
      }
    }
  }
  Timer { interval:12000; running:true; onTriggered:test.check(false,"timeout step "+test.step) }
}
