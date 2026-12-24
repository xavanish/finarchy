import QtQuick
import Quickshell.Io

// Only fixed status text leaves Finarchy. The request identity stays here.
QtObject {
  id: desktop
  required property var tracker
  readonly property var panel: tracker.panel
  property bool enabled: false
  property bool background: false
  property bool availableOnly: false
  property bool privateMode: true
  property string error: ""
  property var sender: null
  signal activated(var entry)

  readonly property bool allowed: enabled && tracker.running
  onAllowedChanged: if (!allowed) cancel()
  onPrivateModeChanged: cancel()
  onAvailableOnlyChanged: cancel()
  onEnabledChanged: if (!enabled) {
    background = false
    privateMode = true
    availableOnly = false
    error = ""
  }
  function cancel() {
    if (!sender) return
    var old = sender
    sender = null
    old.running = false
    old.destroy()
  }
  function reset() {
    cancel()
    enabled = false
  }
  function deliver(changes) {
    if (!allowed) return
    var updates = changes.filter(item => !availableOnly || item.status === "Available")
    if (!updates.length) return
    cancel()
    var entry = updates.find(item => item.status === "Available") || updates[0]
    var body = qsTr("A request has an update.")
    if (!privateMode) {
      body = updates.length > 1 ? qsTr("%1 request updates").arg(updates.length)
                               : qsTr("Request status: %1").arg(entry.status)
    }
    error = ""
    sender = process.createObject(desktop, {
      owner:panel.account, entry:entry,
      command:["/usr/bin/notify-send","--app-name=Finarchy","--transient","--expire-time=9000",
               "--action=default=Open request","--","Finarchy",body]
    })
    sender.running = true
    deadline.restart()
  }
  function activate(worker) {
    if (worker !== sender || !allowed || worker.owner !== panel.account) return
    var entry = worker.entry
    var current = tracker.unread.find(i => i.rid === entry.rid && i.kind === entry.kind && i.mid === entry.mid)
    if (current) activated(current)
  }
  readonly property Timer deadline: Timer {
    interval: 15000
    onTriggered: {
      if (desktop.sender && !desktop.sender.running)
        desktop.error = qsTr("Desktop notifications unavailable. Check that notify-send is installed.")
      desktop.cancel()
    }
  }
  readonly property Component process: Component {
    Process {
      id: worker
      required property string owner
      required property var entry
      stdout: SplitParser {
        onRead: line => { if (line.trim() === "default") desktop.activate(worker) }
      }
      onExited: (code, status) => {
        if (desktop.sender !== worker) return
        if (code !== 0) desktop.error = qsTr("Desktop notifications unavailable. Check notify-send and your notification service.")
        desktop.sender = null
        worker.destroy()
      }
    }
  }
}
