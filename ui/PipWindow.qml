import QtQuick
import Quickshell
import Quickshell.Hyprland

// Keep the same native window and scene graph. No player or stream migration.
Item {
  id: root
  readonly property bool supported: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
                                    && Quickshell.env("QT_QPA_PLATFORM") !== "offscreen"
  readonly property string caption: "Finarchy · Picture-in-Picture"
  property bool engaged: false
  property bool active: false
  property var previous: null
  property int attempts: 0
  signal failed()

  function enter() {
    if (engaged || !supported) return
    attempts = 0
    engaged = true
    Hyprland.refreshToplevels()
    settle.start()
  }
  function leave() {
    settle.stop()
    if (previous) dispatch(previous, true)
    previous = null
    active = false
    engaged = false
  }
  function geometry(w, monitor) {
    // Quickshell exposes IPC arrays as Qt sequences on some builds.
    if (w.at?.length!==2 || w.size?.length!==2 || w.size[0]<=0 || w.size[1]<=0 ||
        typeof w.floating!=="boolean" || typeof w.pinned!=="boolean" || !(monitor.scale>0)) return null
    const r = monitor.lastIpcObject?.reserved || [0,0,0,0]
    const rotated = [1,3,5,7].includes(monitor.lastIpcObject?.transform)
    const width = Math.floor((rotated ? monitor.height : monitor.width) / monitor.scale)
    const height = Math.floor((rotated ? monitor.width : monitor.height) / monitor.scale)
    const size = Math.min(640, Math.max(360, Math.round(width * 0.28)), width-r[0]-r[2]-32,
                          Math.floor((height-r[1]-r[3]-32)*16/9))
    const tall = Math.round(size*9/16)
    const frame = [monitor.x+width-r[2]-size-16,monitor.y+height-r[3]-tall-16,size,tall]
    const original = [w.at[0],w.at[1],w.size[0],w.size[1]]
    if (size<320 || !frame.concat(original).every(n=>Number.isSafeInteger(n) && Math.abs(n)<100000)) return null
    return {address:w.address, floating:w.floating, pinned:w.pinned, original, frame}
  }
  function dispatch(snapshot, restore) {
    // Interpolate only a validated compositor address and integer geometry.
    // Never use a media title, server name or the currently focused window.
    if (typeof snapshot.address!=="string" || !/^0x[0-9a-f]+$/i.test(snapshot.address) ||
        typeof snapshot.pinned!=="boolean" || typeof snapshot.floating!=="boolean") return
    const box = Array.from((restore ? snapshot.original : snapshot.frame) || [])
    if (box.length!==4 || box[2]<=0 || box[3]<=0 ||
        !box.every(n=>Number.isSafeInteger(n) && Math.abs(n)<100000)) return
    const pin = !restore || snapshot.pinned
    const floating = !restore || snapshot.floating
    Hyprland.dispatch(`function()
      local w = hl.get_window("address:${snapshot.address}")
      if not w or w.pid ~= ${Quickshell.processId} or w.class ~= "org.quickshell" then return end
      if ${!restore} and w.title ~= "Finarchy · Picture-in-Picture" then return end
      if not w.floating and ${floating} then hl.dispatch(hl.dsp.window.float({action="on",window=w})) end
      if w.pinned ~= ${pin} then hl.dispatch(hl.dsp.window.pin({window=w})) end
      if ${floating} then
        hl.dispatch(hl.dsp.window.resize({x=${box[2]},y=${box[3]},relative=false,window=w}))
        hl.dispatch(hl.dsp.window.move({x=${box[0]},y=${box[1]},relative=false,window=w}))
      elseif w.floating then
        hl.dispatch(hl.dsp.window.float({action="off",window=w}))
      end
    end`)
  }
  function check() {
    if (!engaged) return
    const matches = Hyprland.toplevels.values.filter(t=>{
      const w = t.lastIpcObject
      return w && w.pid===Quickshell.processId && w.class==="org.quickshell" && w.title===caption
             && w.mapped && !w.hidden && !w.fullscreen && /^0x[0-9a-f]+$/i.test(w.address)
    })
    if (matches.length===1 && matches[0].monitor) {
      const w = matches[0].lastIpcObject
      if (!previous) {
        previous = geometry(w,matches[0].monitor)
        if (previous) dispatch(previous,false)
      } else if (w.address===previous.address && w.pinned && w.floating &&
                 Math.abs(w.size[0]-previous.frame[2])<4 && Math.abs(w.size[1]-previous.frame[3])<4) {
        active = true
        settle.stop()
        return
      }
    }
    if (++attempts>=16) { leave(); failed(); return }
    Hyprland.refreshToplevels()
  }
  Timer { id:settle; interval:100; repeat:true; onTriggered:root.check() }
  Component.onDestruction: if (engaged) leave()
}
