#!/usr/bin/python3 -I
"""The phone menu's backend (spot-config/phone.toml, spot's [backend], JSON lines).

Publishes, while the menu is open:
  rows     the main page: the phone with its battery and what it can do, pairing
  unpair   the Unpair page: the paired phones

and publishes them again the moment KDE Connect says something changed (a phone came
or went, its battery, a pairing, its plugins), instead of the menu asking every 5 s.
Picking a row is still phone.sh pick KEY; the keys are ACTION:DEVICE as before.

Talks to kdeconnectd on your session bus, which starts it when it is not running.
A program of the config and not a spot mod on purpose: a mod given that bus could do
anything you can. A device's name comes from the network, so it is only ever shown.
"""

import json
import os
import re
import shutil
import sys

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS = "org.kde.kdeconnect"
ROOT = "/modules/kdeconnect"
DEV = BUS + ".device"
SETTLE = 150  # ms: a phone that connects sends a burst of signals, one reading for all
SAFETY = 30000  # ms: read again now and then, should a change come without a signal

bus = Gio.bus_get_sync(Gio.BusType.SESSION)
loop = GLib.MainLoop()
published = {}
pending = {"timer": 0}


def say(line):
    sys.stdout.write(json.dumps(line, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def publish(name, data):
    if published.get(name) != data:
        published[name] = data
        say({"publish": name, "data": data})


def call(path, iface, method, args=None):
    reply = bus.call_sync(BUS, path, iface, method, args, None, Gio.DBusCallFlags.NONE, 5000)
    return reply.unpack() if reply else ()


def props(path, iface):
    try:
        return call(path, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", (iface,)))[0]
    except GLib.Error:
        return {}


def clean(name):
    name = "".join(" " if not c.isprintable() else c for c in str(name))
    return " ".join(name.split())[:60]


def devices():
    """[(id, state, name, props)]: on (paired, connected), off (paired, away),
    asks (wants to pair), asked (we asked), new (could pair)."""
    try:
        ids = call(ROOT, BUS + ".daemon", "devices")[0]
    except GLib.Error:
        return []
    found = []
    for id in ids:
        if not re.fullmatch(r"[A-Za-z0-9_-]+", id):
            continue
        p = props(f"{ROOT}/devices/{id}", DEV)
        if not p:
            continue
        if p.get("isPaired"):
            state = "on" if p.get("isReachable") else "off"
        elif p.get("isPairRequestedByPeer"):
            state = "asks"
        elif p.get("isPairRequested"):
            state = "asked"
        elif p.get("isReachable"):
            state = "new"
        else:
            continue
        found.append((id, state, clean(p.get("name", id)), p))
    return found


def battery(id):
    b = props(f"{ROOT}/devices/{id}/battery", DEV + ".battery")
    charge = b.get("charge", -1)
    if charge is None or charge < 0:
        return ""
    return f"   {charge}%" + (" ↑" if b.get("isCharging") else "")


def plugins(id):
    try:
        return set(call(f"{ROOT}/devices/{id}", DEV, "loadedPlugins")[0])
    except GLib.Error:
        return set()


def firewall_shut():
    """ufw is on and has no rule for KDE Connect's ports (1714-1764)."""
    try:
        with open("/etc/ufw/ufw.conf") as f:
            on = any(line.strip().lower() == "enabled=yes" for line in f)
        with open("/etc/ufw/user.rules") as f:
            return on and "1714:1764" not in f.read()
    except OSError:
        return False


def row(label, key="none"):
    return {"label": label, "key": key}


def rows(found):
    if not shutil.which("kdeconnectd"):
        return [row("KDE Connect is not installed")]
    out = []
    on = sum(1 for d in found if d[1] == "on")
    for id, state, name, p in found:
        if state == "on":
            suffix = f"  ·  {name}" if on > 1 else ""
            has = plugins(id)
            out.append(row(f"󰄜  {name}{battery(id)}", f"ping:{id}"))
            for plugin, label, action in (
                ("findmyphone", "󰂞  Ring it", "ring"),
                ("clipboard", "󰆒  Send the clipboard", "clip"),
                ("share", "󰈪  Send files…", "file"),
                ("share", "󰍩  Send a link or text…", "text"),
                ("sms", "󰊌  Messages…", "sms"),
                ("sms", "󰙓  New SMS…", "newsms"),
            ):
                if "kdeconnect_" + plugin in has:
                    out.append(row(label + suffix, f"{action}:{id}"))
            if {"kdeconnect_telephony", "kdeconnect_share"} <= has:
                out.append(row("󰏲  Call…" + suffix, f"call:{id}"))
            if "kdeconnect_sftp" in has:
                out.append(row("󰉋  Browse its files" + suffix, f"browse:{id}"))
            if "kdeconnect_lockdevice" in has:
                out.append(row("󰌾  Lock it" + suffix, f"lock:{id}"))
        elif state == "asks":
            code = clean(p.get("verificationKey", ""))
            out.append(row(f"󰄬  Accept {name}, if it shows {code}", f"accept:{id}"))
            out.append(row(f"󰅖  Refuse {name}", f"refuse:{id}"))
        elif state == "asked":
            out.append(row(f"…  Waiting for {name} to accept {clean(p.get('verificationKey', ''))}"))
        elif state == "new":
            out.append(row(f"󰌹  Pair with {name}", f"pair:{id}"))
        elif state == "off":
            out.append(row(f"○  {name}   not connected"))
    if not found:
        out.append(row("No phone found: open KDE Connect on it, same Wi-Fi"))
    if not on and firewall_shut():
        out.append(row("󰻌  The firewall has no KDE Connect rule: open it", "firewall"))
    return out


def unpair(found):
    paired = [row(f"󰌸  Unpair {name}", f"unpair:{id}") for id, state, name, _ in found if state in ("on", "off")]
    return paired or [row("No paired phone")]


def read():
    pending["timer"] = 0
    found = devices()
    publish("rows", rows(found))
    publish("unpair", unpair(found))
    return False


WATCHED = {BUS + ".daemon", DEV, DEV + ".battery"}
DEVICE_PATH = re.compile(re.escape(ROOT) + r"/devices/[A-Za-z0-9_-]+(/battery)?")


def signal(_bus, _sender, path, iface, _name, _args):
    """Devices, pairing, plugins, battery; not SMS, media or notifications."""
    if iface in WATCHED or (iface == "org.freedesktop.DBus.Properties" and DEVICE_PATH.fullmatch(path)):
        soon()


def soon(*_):
    if not pending["timer"]:
        pending["timer"] = GLib.timeout_add(SETTLE, read)


def safety():
    soon()
    return True


def request(_fd, _cond):
    line = sys.stdin.readline()
    if not line:  # the menu was closed
        loop.quit()
        return False
    try:
        asked = json.loads(line)
    except ValueError:
        return True
    if isinstance(asked, dict) and "request" in asked:
        say({"reply": asked["request"], "error": "the phone menu takes no requests"})
    return True


def main():
    say({"protocol": 1})
    found = devices()
    if not any(d[1] in ("on", "asks", "asked", "new") for d in found):
        # Nothing connected: ask phones on the network to answer; their signals do the rest.
        try:
            call(ROOT, BUS + ".daemon", "forceOnNetworkChange")
        except GLib.Error:
            pass
    publish("rows", rows(found))
    publish("unpair", unpair(found))
    # KDE Connect's signals about devices, battery, pairing and plugins, and kdeconnectd
    # coming or going: read again, once the burst has settled.
    bus.signal_subscribe(BUS, None, None, None, None, Gio.DBusSignalFlags.NONE, signal)
    Gio.bus_watch_name_on_connection(bus, BUS, Gio.BusNameWatcherFlags.NONE, soon, soon)
    GLib.timeout_add(SAFETY, safety)
    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, request)
    loop.run()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
