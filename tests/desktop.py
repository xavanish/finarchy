"""Exercise the actual QML bridge on tests/ui-check's isolated session bus."""
import os
import time
from gi.repository import Gio, GLib

if os.getenv("FINARCHY_ISOLATED_BUS") != "1":
    raise SystemExit("Run via FINARCHY_TEST_SCENARIO=desktop tests/ui-check only.")
bus = Gio.bus_get_sync(Gio.BusType.SESSION)
name = "org.mpris.MediaPlayer2.Finarchy"
player = "org.mpris.MediaPlayer2.Player"
path = "/org/mpris/MediaPlayer2"


def call(method, args=None, interface=player):
    return bus.call_sync(name, path, interface, method, args, None,
                         Gio.DBusCallFlags.NO_AUTO_START, 1000, None).unpack()


def state():
    return call("GetAll", GLib.Variant("(s)", (player,)), "org.freedesktop.DBus.Properties")[0]


def present():
    return bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                         "NameHasOwner", GLib.Variant("(s)", (name,)), None, 0, 1000, None).unpack()[0]


def expect(condition):
    until = time.monotonic() + 2.5
    while not condition():
        assert time.monotonic() < until, "desktop condition timed out"
        time.sleep(0.05)


expect(present)
data = state()
assert data["PlaybackStatus"] == "Paused" and data["CanSeek"]
metadata = data["Metadata"]
assert set(metadata) == {"mpris:trackid", "mpris:length", "xesam:title"}
assert metadata["xesam:title"] == "Finarchy" and "secret" not in repr(data)
start = data["Position"]
assert 900000 <= start <= 1300000
try:
    call("OpenUri", GLib.Variant("(s)", ("file:///never",)))
    raise AssertionError("OpenUri accepted")
except GLib.Error as error:
    assert "NotSupported" in str(error)
call("SetPosition", GLib.Variant("(ox)", ("/stale", 3200000)))
assert state()["Position"] == start
call("Seek", GLib.Variant("(x)", (1000000,)))
expect(lambda: abs(state()["Position"] - start - 1000000) < 75000)
call("SetPosition", GLib.Variant("(ox)", (metadata["mpris:trackid"], 2800000)))
expect(lambda: abs(state()["Position"] - 2800000) < 75000)
call("Play")
expect(lambda: state()["PlaybackStatus"] == "Playing")
expect(lambda: state()["Position"] > 3050000)
call("Pause")
expect(lambda: state()["PlaybackStatus"] == "Paused")
time.sleep(0.15)
call("Stop")
expect(lambda: not present())
