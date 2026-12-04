"""Serve the three notification preference defaults on the isolated benchmark bus."""

import json
import sys
from pathlib import Path

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


class Preferences(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(dbus.service.BusName("top.remya.Core1", bus), "/top/remya/Core1")
        path = Path(__file__).resolve().parents[1] / "linux/packaging/remya-bar.json"
        settings = json.loads(path.read_text())["settings"]
        self.values = {
            "remya-bar." + key: settings[key]["default"]
            for key in ("notifications", "quiet-schedule", "priority-notifications")
        }

    @dbus.service.method("top.remya.Core1", in_signature="s", out_signature="s")
    def Get(self, key):
        if key not in self.values:
            raise dbus.exceptions.DBusException("Unknown setting", name="top.remya.Core1.NotFound")
        return json.dumps({"value": self.values[key], "revision": "0" * 64})


if __name__ == "__main__":
    bus = dbus.bus.BusConnection(sys.argv[1], mainloop=DBusGMainLoop())
    prefs = Preferences(bus)
    print("ready", flush=True)
    GLib.MainLoop().run()
