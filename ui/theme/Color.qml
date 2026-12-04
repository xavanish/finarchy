pragma Singleton
import QtQuick
import qs.Commons as Shell
import "Contrast.js" as Contrast

// App-local bridge: never alter the shared shell palette or the installed theme.
// Direct bindings retain live theme changes. Only illegible secondary text is lifted.
QtObject {
    id: root
    readonly property color background: Shell.Color.background
    readonly property color foreground: Shell.Color.foreground
    readonly property color accent: Shell.Color.accent
    readonly property color urgent: Shell.Color.urgent
    // A little headroom above 4.5:1 for the app's subtly tinted cards/sidebars.
    readonly property color muted: Contrast.readable(Shell.Color.muted,foreground,background,5)
    readonly property QtObject popups: QtObject {
        readonly property color background: Shell.Color.popups.background
        readonly property color text: Shell.Color.popups.text
        readonly property color border: Shell.Color.popups.border
    }
    readonly property color onAccent: Contrast.readable(background,foreground,accent,4.5)
    readonly property QtObject settings: QtObject {
        readonly property color sidebar: Qt.tint(root.background, Qt.alpha(root.foreground, 0.055))
        readonly property color surface: Qt.tint(root.background, Qt.alpha(root.foreground, 0.075))
        readonly property color inset: Qt.tint(root.background, Qt.alpha(root.foreground, 0.025))
        readonly property color selected: Qt.tint(sidebar, Qt.alpha(root.accent, 0.20))
        readonly property color border: Qt.alpha(root.foreground, 0.17)
        readonly property color text: Contrast.readable(root.foreground, root.foreground, surface, 4.5)
        readonly property color subtle: Contrast.readable(root.muted, root.foreground, surface, 4.5)
        readonly property color sidebarText: Contrast.readable(root.muted, root.foreground, sidebar, 4.5)
        readonly property color selectedText: Contrast.readable(root.foreground, root.foreground, selected, 4.5)
        readonly property color highlight: Contrast.readable(root.accent, root.foreground, surface, 4.5)
        readonly property color action: Contrast.readable(root.accent, root.foreground, root.background, 4.5)
        readonly property color actionText: Contrast.ratio(Qt.rgba(1,1,1,1),root.accent) >= Contrast.ratio(Qt.rgba(0,0,0,1),root.accent) ? "white" : "black"
    }
}
