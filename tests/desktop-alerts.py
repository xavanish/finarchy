"""Exercise real notify-send and its default action on a disposable session bus."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

if len(sys.argv) == 1:
    # Keep unrelated desktop services (portals, keyring) off this bus.
    with tempfile.TemporaryDirectory() as work:
        config = Path(work) / "bus.conf"
        config.write_text("""<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen>
          <policy context="default"><allow send_destination="*"/><allow receive_sender="*"/>
          <allow own="*"/></policy></busconfig>""")
        sys.exit(subprocess.call(["dbus-run-session", "--config-file="+str(config),
                                  "--", sys.executable, __file__, "private"]))

from gi.repository import Gio, GLib

name = "org.freedesktop.Notifications"
path = "/org/freedesktop/Notifications"
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
loop = GLib.MainLoop()
calls = []
interface = Gio.DBusNodeInfo.new_for_xml("""
<node><interface name="org.freedesktop.Notifications">
<method name="GetCapabilities"><arg type="as" direction="out"/></method>
<method name="GetServerInformation"><arg type="s" direction="out"/><arg type="s" direction="out"/>
<arg type="s" direction="out"/><arg type="s" direction="out"/></method>
<method name="Notify"><arg type="s"/><arg type="u"/><arg type="s"/><arg type="s"/>
<arg type="s"/><arg type="as"/><arg type="a{sv}"/><arg type="i"/><arg type="u" direction="out"/></method>
</interface></node>""")


def click():
    bus.emit_signal(None, path, name, "ActionInvoked", GLib.Variant("(us)", (1, "default")))
    bus.emit_signal(None, path, name, "NotificationClosed", GLib.Variant("(uu)", (1, 2)))
    return False


def handle(conn, sender, obj, iface, method, params, invocation):
    if method == "GetCapabilities":
        invocation.return_value(GLib.Variant("(as)", (["actions"],)))
    elif method == "GetServerInformation":
        invocation.return_value(GLib.Variant("(ssss)", ("Fixture", "Fixture", "1", "1.2")))
    else:
        calls.append(params.unpack())
        invocation.return_value(GLib.Variant("(u)", (len(calls),)))
        if len(calls) == 1:
            GLib.timeout_add(75, click)


bus.register_object(path, interface.interfaces[0], handle)
result = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                       "RequestName", GLib.Variant("(su)", (name, 4)), None, 0, 2000, None)
assert result.unpack() == (1,)
proc = subprocess.Popen([Path(__file__).with_name("ui-check").resolve()],
                        env=dict(os.environ, FINARCHY_TEST_SCENARIO="requests",
                                 FINARCHY_TEST_DESKTOP=bus.get_unique_name(), QT_QPA_PLATFORM="offscreen",
                                 FINARCHY_TEST_PLATFORM="offscreen", LC_ALL="C.UTF-8"))
GLib.child_watch_add(proc.pid, lambda pid, status: (setattr(proc, "returncode", os.waitstatus_to_exitcode(status)), loop.quit()))
loop.run()
assert proc.returncode == 0
assert len(calls) == 2, len(calls)
for call, body in zip(calls, ["A request has an update.", "Request status: Available"]):
    assert call[0] == call[3] == "Finarchy" and call[4] == body
    assert call[5][0] == "default" and call[6]["transient"] and call[7] == 9000
    assert "Echo Ridge" not in repr(call)
print("Private desktop notification delivery, privacy and default action passed.")
