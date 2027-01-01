"""One opt-in MPRIS endpoint per solo player. Only numeric timing leaves Qt."""
import json
import os
import sys
import time
import uuid

from gi.repository import Gio, GLib

ROOT = "org.mpris.MediaPlayer2"
PLAYER = ROOT + ".Player"
NAME = ROOT + ".Finarchy"
PATH = "/org/mpris/MediaPlayer2"
TRACK = PATH + "/track/t" + uuid.uuid4().hex
V = GLib.Variant

XML = f"""<node>
<interface name="{ROOT}">
  <method name="Raise"/><method name="Quit"/>
  <property name="CanQuit" type="b" access="read"/>
  <property name="CanRaise" type="b" access="read"/>
  <property name="HasTrackList" type="b" access="read"/>
  <property name="Identity" type="s" access="read"/>
  <property name="SupportedUriSchemes" type="as" access="read"/>
  <property name="SupportedMimeTypes" type="as" access="read"/>
</interface>
<interface name="{PLAYER}">
  <method name="Play"/><method name="Pause"/><method name="PlayPause"/>
  <method name="Stop"/><method name="Next"/><method name="Previous"/>
  <method name="Seek"><arg type="x" direction="in"/></method>
  <method name="SetPosition"><arg type="o" direction="in"/><arg type="x" direction="in"/></method>
  <method name="OpenUri"><arg type="s" direction="in"/></method>
  <signal name="Seeked"><arg type="x"/></signal>
  <property name="PlaybackStatus" type="s" access="read"/>
  <property name="Rate" type="d" access="read"/>
  <property name="MinimumRate" type="d" access="read"/>
  <property name="MaximumRate" type="d" access="read"/>
  <property name="Metadata" type="a{{sv}}" access="read"/>
  <property name="Position" type="x" access="read"/>
  <property name="Volume" type="d" access="read"/>
  <property name="CanGoNext" type="b" access="read"/>
  <property name="CanGoPrevious" type="b" access="read"/>
  <property name="CanPlay" type="b" access="read"/>
  <property name="CanPause" type="b" access="read"/>
  <property name="CanSeek" type="b" access="read"/>
  <property name="CanControl" type="b" access="read"/>
</interface></node>"""


class Player:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        self.props = {
            ROOT: dict(CanQuit=V("b", False), CanRaise=V("b", False),
                       HasTrackList=V("b", False), Identity=V("s", "Finarchy"),
                       SupportedUriSchemes=V("as", []), SupportedMimeTypes=V("as", [])),
            PLAYER: dict(CanGoNext=V("b", False), CanGoPrevious=V("b", False),
                         CanControl=V("b", True), CanPlay=V("b", True), CanPause=V("b", True))
        }
        self.stamp = self.last_command = 0
        self.buffer = b""
        self.loop = GLib.MainLoop()
        for interface in Gio.DBusNodeInfo.new_for_xml(XML).interfaces:
            self.bus.register_object(PATH, interface, self.handle, self.get, None)

    def position(self):
        delta = 0 if self.paused else (time.monotonic() - self.stamp) * self.rate * 1e6
        return min(self.duration or 31536000000000, self.start + int(delta))

    def get(self, bus, sender, path, interface, key):
        if key == "Position":
            return V("x", self.position())
        return self.props[interface][key]

    def handle(self, bus, sender, path, interface, method, params, reply):
        if interface != PLAYER or method not in ("Play", "Pause", "PlayPause", "Stop", "Seek", "SetPosition"):
            reply.return_dbus_error("org.freedesktop.DBus.Error.NotSupported", "Unsupported control")
            return
        args = params.unpack()
        if method in ("Seek", "SetPosition"):
            if not self.seekable or (method == "SetPosition" and args[0] != TRACK):
                reply.return_value(None)
                return
            target = self.position() + args[0] if method == "Seek" else args[1]
            if method == "SetPosition" and not 0 <= target < self.duration:
                reply.return_value(None)
                return
            target = max(0, min(self.duration - 1000, target))
            command = {"action": "Seek", "ms": target // 1000}
        else:
            command = {"action": method}
        # Bound local IPC even if a desktop widget floods the bus.
        now = time.monotonic()
        if now - self.last_command >= 0.04:
            self.last_command = now
            print(json.dumps(command), flush=True)
        reply.return_value(None)

    def update(self, sample):
        previous = self.position() if self.stamp else None
        self.start = int(sample["position"]) * 1000
        self.duration = int(sample["duration"]) * 1000
        self.paused = sample["paused"]
        self.rate = float(sample["speed"])
        self.seekable = bool(sample["seekable"] and self.duration > 0)
        self.stamp = time.monotonic()
        metadata = {"mpris:trackid": V("o", TRACK), "xesam:title": V("s", "Finarchy")}
        if self.duration:
            metadata["mpris:length"] = V("x", self.duration)
        rate = V("d", self.rate)
        values = dict(PlaybackStatus=V("s", "Paused" if self.paused else "Playing"),
                      Rate=rate, MinimumRate=rate, MaximumRate=rate,
                      Volume=V("d", sample["volume"]), CanSeek=V("b", self.seekable),
                      Metadata=V("a{sv}", metadata))
        changed = {k:v for k,v in values.items() if self.props[PLAYER].get(k) != v}
        self.props[PLAYER].update(values)
        if previous is None:
            # Never queue behind another session or replace another owner.
            self.owner = Gio.bus_own_name_on_connection(
                self.bus, NAME, Gio.BusNameOwnerFlags.DO_NOT_QUEUE, None, lambda *_: self.loop.quit())
        elif changed:
            self.bus.emit_signal(None, PATH, "org.freedesktop.DBus.Properties",
                                 "PropertiesChanged", V("(sa{sv}as)", (PLAYER, changed, [])))
        if previous is not None and abs(previous - self.start) > 500000:
            self.bus.emit_signal(None, PATH, PLAYER, "Seeked", V("(x)", (self.start,)))

    def read(self, fd, condition):
        try:
            chunk = os.read(fd, 4096)
            if chunk:
                self.buffer += chunk
                while b"\n" in self.buffer:
                    line, self.buffer = self.buffer.split(b"\n", 1)
                    self.update(json.loads(line))
                if len(self.buffer) < 4096:
                    return True
        except (ValueError, KeyError, TypeError, OverflowError, OSError):
            pass
        self.loop.quit()
        return False

    def run(self):
        GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT,
                          GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self.read)
        self.loop.run()


if __name__ == "__main__":
    Player().run()
