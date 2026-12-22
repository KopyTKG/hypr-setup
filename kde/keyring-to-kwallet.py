#!/usr/bin/python3 -I
"""Move every secret from gnome-keyring into KWallet, once.

KWallet (ksecretd) then answers the Secret Service: Chromium, IntelliJ, the SSH
agent (gcr-ssh-agent) and arch-askpass, SMB, Nextcloud and the Flatpak portal
all use it without a change of their own. At each login pam_kwallet5 unlocks it
with your password (systemd/user/arch-kwallet-pam.service runs pam_kwallet_init).

What it does, in order:
  1. reads every item of gnome-keyring (label, attributes, secret, type) into
     memory; nothing is written to a file
  2. asks for your login password (twice) - the wallet's key is made from it
     exactly as pam_kwallet5 makes it at login, so later logins unlock it
  3. stops gnome-keyring and the KWallet daemons that run now
  4. starts ksecretd the way the login does: it creates "kdewallet" if there is
     none, unlocked, and takes the Secret Service name
  5. writes every item into it (an item already there with the same label,
     attributes and secret is skipped, so running it again is harmless)
  6. reads every one back and compares the bytes
  7. waits for KWallet to save its file, starts it again from that file (as the
     next login will) and compares every item once more

gnome-keyring's files (~/.local/share/keyrings) are not touched: if anything
fails, log out and in again and gnome-keyring is back as it was.

Not copied: the Flatpak portal secrets. ksecretd keeps those in a part of the
wallet that cannot be written from outside, so the apps get new ones and
ask you to sign in again. A Flatpak app's own keyring file is copied aside first
(~/.var/app/<app>/data/keyrings/*.gnome-keyring-backup).

Close Chromium, IntelliJ and other apps that keep passwords before running it.
"""
import getpass
import hashlib
import os
import shutil
import signal
import socket
import subprocess
import sys
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

SS = "org.freedesktop.secrets"
SS_PATH = "/org/freedesktop/secrets"
SS_IF = "org.freedesktop.Secret.Service"
ITEM_IF = "org.freedesktop.Secret.Item"
COLL_IF = "org.freedesktop.Secret.Collection"
PORTAL_SCHEMA = "org.freedesktop.portal.Secret"
DATA = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
CONF = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"

bus = Gio.bus_get_sync(Gio.BusType.SESSION)


def say(msg):
    print(msg, flush=True)


def die(msg, code=1):
    print(f"\n✗ {msg}", file=sys.stderr, flush=True)
    sys.exit(code)


def call(name, path, iface, method, args=None, rtype=None, timeout=30000):
    return bus.call_sync(name, path, iface, method, args, rtype and GLib.VariantType(rtype),
                         Gio.DBusCallFlags.NONE, timeout, None).unpack()


def prop(name, path, iface, key):
    return call(name, path, "org.freedesktop.DBus.Properties", "Get",
                GLib.Variant("(ss)", (iface, key)), "(v)")[0]


def owner_comm(name):
    try:
        pid = call("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                   "GetConnectionUnixProcessID", GLib.Variant("(s)", (name,)), "(u)", timeout=2000)[0]
    except GLib.Error:
        return None, None
    try:
        with open(f"/proc/{pid}/comm") as f:
            return pid, f.read().strip()
    except OSError:
        return pid, "?"


def run_prompt(prompt_path):
    """Show a Secret Service prompt (an unlock dialog) and wait for it."""
    if prompt_path == "/":
        return True
    loop = GLib.MainLoop()
    result = {}

    def on_signal(_c, _s, _p, _i, _sig, params):
        result["dismissed"] = params.unpack()[0]
        loop.quit()

    sub = bus.signal_subscribe(None, "org.freedesktop.Secret.Prompt", "Completed", prompt_path,
                               None, Gio.DBusSignalFlags.NONE, on_signal)
    call(SS, prompt_path, "org.freedesktop.Secret.Prompt", "Prompt", GLib.Variant("(s)", ("",)))
    GLib.timeout_add_seconds(300, loop.quit)
    loop.run()
    bus.signal_unsubscribe(sub)
    return result.get("dismissed") is False


def open_session():
    return call(SS, SS_PATH, SS_IF, "OpenSession",
                GLib.Variant("(sv)", ("plain", GLib.Variant("s", ""))), "(vo)")[1]


def unlock(paths):
    if not paths:
        return
    _done, prompt = call(SS, SS_PATH, SS_IF, "Unlock", GLib.Variant("(ao)", (paths,)), "(aoo)")
    if not run_prompt(prompt):
        die("unlocking was cancelled; nothing was changed")


def read_all():
    session = open_session()
    colls = prop(SS, SS_PATH, SS_IF, "Collections")
    items = []
    for c in colls:
        if c.endswith("/session"):
            continue                      # in-memory only, gone at logout anyway
        if prop(SS, c, COLL_IF, "Locked"):
            unlock([c])
        for path in prop(SS, c, COLL_IF, "Items"):
            items.append(path)
    if not items:
        return []
    locked = [p for p in items if prop(SS, p, ITEM_IF, "Locked")]
    unlock(locked)
    secrets = call(SS, SS_PATH, SS_IF, "GetSecrets", GLib.Variant("(aoo)", (items, session)),
                   "(a{o(oayays)})", timeout=120000)[0]
    out = []
    for path in items:
        if path not in secrets:
            die(f"gnome-keyring did not hand out {path}; nothing was changed")
        _s, params, value, ctype = secrets[path]
        out.append({
            "label": prop(SS, path, ITEM_IF, "Label"),
            "attrs": dict(prop(SS, path, ITEM_IF, "Attributes")),
            "value": bytes(value),
            "type": ctype or "text/plain",
        })
    return out


def kind(it):
    s = it["attrs"].get("xdg:schema", "")
    if s == PORTAL_SCHEMA:
        return "Flatpak portal"
    if it["attrs"].get("unique", "").startswith("ssh-store:") or "ssh" in it["label"].lower():
        return "SSH"
    if s.startswith("chrome_libsecret"):
        return "Chromium"
    if s.startswith("com.intellij"):
        return "IntelliJ"
    return "other"


def summary(items):
    counts = {}
    for it in items:
        counts[kind(it)] = counts.get(kind(it), 0) + 1
    return ", ".join(f"{v} {k}" for k, v in sorted(counts.items(), key=lambda x: -x[1]))


def stop(name, comm_prefix):
    """Stop whatever owns a bus name now (only if it is the expected program)."""
    pid, comm = owner_comm(name)
    if pid and comm and comm.startswith(comm_prefix):
        os.kill(pid, signal.SIGTERM)
        for _ in range(50):
            if owner_comm(name)[0] is None:
                return True
            time.sleep(0.1)
        os.kill(pid, signal.SIGKILL)
        time.sleep(0.5)
    return owner_comm(name)[0] is None


def start_ksecretd(password):
    """Start ksecretd the way pam_kwallet5 + pam_kwallet_init do at login."""
    d = os.path.join(DATA, "kwalletd")
    os.makedirs(d, exist_ok=True)
    saltf = os.path.join(d, "kdewallet.salt")
    if not os.path.exists(saltf):
        with open(saltf, "wb") as f:
            f.write(os.urandom(56))
    with open(saltf, "rb") as f:
        salt = f.read()
    key = hashlib.pbkdf2_hmac("sha512", password.encode(), salt, 50000, 56)
    r, w = os.pipe()
    path = os.path.join(RUNTIME, f"kwallet5-migrate-{os.getpid()}.socket")
    if os.path.exists(path):
        os.unlink(path)
    srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    srv.bind(path)
    srv.listen(1)
    env = dict(os.environ, PAM_KWALLET5_LOGIN=path)
    subprocess.Popen(["/usr/bin/ksecretd", "--pam-login", str(r), str(srv.fileno())],
                     pass_fds=(r, srv.fileno()), env=env, start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    os.close(r)
    os.write(w, key)
    os.close(w)
    time.sleep(1)
    c = socket.socket(socket.AF_UNIX)
    c.connect(path)
    c.sendall("".join(f"{k}={v}\n" for k, v in env.items()).encode())
    c.close()
    srv.close()
    for _ in range(100):
        pid, comm = owner_comm(SS)
        if comm == "ksecretd":
            break
        time.sleep(0.1)
    else:
        die("ksecretd did not take the Secret Service name. Log out and in: gnome-keyring comes back as it was.")
    # it opens the wallet with the key a moment later
    for _ in range(150):
        try:
            coll = call(SS, SS_PATH, SS_IF, "ReadAlias", GLib.Variant("(s)", ("default",)), "(o)", timeout=2000)[0]
            if coll != "/" and not prop(SS, coll, COLL_IF, "Locked"):
                break
        except GLib.Error:
            pass
        time.sleep(0.1)
    else:
        die("KWallet did not open the wallet with that password (a kdewallet made with another password?). "
            "Log out and in: gnome-keyring comes back as it was.")
    try:
        os.unlink(path)
    except OSError:
        pass


def write_all(items):
    session = open_session()
    coll = call(SS, SS_PATH, SS_IF, "ReadAlias", GLib.Variant("(s)", ("default",)), "(o)")[0]
    if coll == "/":
        die("KWallet has no default wallet after starting. Log out and in: gnome-keyring comes back as it was.")
    if prop(SS, coll, COLL_IF, "Locked"):
        unlock([coll])
    written = skipped = 0
    for it in items:
        same = call(SS, coll, COLL_IF, "SearchItems",
                    GLib.Variant("(a{ss})", (it["attrs"],)), "(ao)")[0]
        if same:
            got = call(SS, SS_PATH, SS_IF, "GetSecrets", GLib.Variant("(aoo)", (same, session)),
                       "(a{o(oayays)})")[0]
            if any(prop(SS, p, ITEM_IF, "Label") == it["label"] and bytes(got[p][2]) == it["value"]
                   for p in same if p in got):
                skipped += 1
                continue
        ctype = it["type"]
        if ctype.startswith("text/"):
            try:
                it["value"].decode("utf-8")
            except UnicodeDecodeError:
                ctype = "application/octet-stream"   # ksecretd refuses non-UTF-8 "text"; same bytes
        props = {
            "org.freedesktop.Secret.Item.Label": GLib.Variant("s", it["label"]),
            "org.freedesktop.Secret.Item.Attributes": GLib.Variant("a{ss}", it["attrs"]),
        }
        try:
            _item, prompt = call(SS, coll, COLL_IF, "CreateItem",
                                 GLib.Variant("(a{sv}(oayays)b)", (props, (session, b"", it["value"], ctype), False)),
                                 "(oo)")
        except GLib.Error as e:
            say(f"  ✗ KWallet refused {it['label']!r} ({kind(it)}): {e.message}")
            continue                          # verify() reports it and stops
        if prompt != "/" and not run_prompt(prompt):
            die("KWallet asked for confirmation and it was cancelled; gnome-keyring's files are untouched (log out and in to go back)")
        written += 1
    return coll, written, skipped


def verify(items):
    session = open_session()
    bad = 0
    for it in items:
        found = call(SS, SS_PATH, SS_IF, "SearchItems", GLib.Variant("(a{ss})", (it["attrs"],)), "(aoao)")
        paths = found[0] + found[1]
        got = call(SS, SS_PATH, SS_IF, "GetSecrets", GLib.Variant("(aoo)", (paths, session)),
                   "(a{o(oayays)})")[0] if paths else {}
        if not any(p in got and bytes(got[p][2]) == it["value"]
                   and prop(SS, p, ITEM_IF, "Label") == it["label"] for p in paths):
            bad += 1
            say(f"  ✗ not found back: {it['label']!r} ({kind(it)})")
    return bad


def backup_flatpak_keyrings(apps):
    for app in sorted(apps):
        d = os.path.expanduser(f"~/.var/app/{app}/data/keyrings")
        if not os.path.isdir(d):
            continue
        for f in os.listdir(d):
            if f.endswith(".keyring"):
                src = os.path.join(d, f)
                dst = src + ".gnome-keyring-backup"
                if not os.path.exists(dst):
                    shutil.copy2(src, dst)
                    say(f"  backup: {dst}")


def set_kwalletrc():
    """ksecretd keeps the wallet; a run of install.sh before this one told it not to."""
    subprocess.run(["kwriteconfig6", "--file", "kwalletrc", "--group", "KSecretD", "--key", "Enabled", "true"],
                   check=False)
    subprocess.run(["kwriteconfig6", "--file", "kwalletrc", "--group", "Wallet", "--key", "First Use", "false"],
                   check=False)
    for key in ("Default Wallet", "Local Wallet"):
        subprocess.run(["kwriteconfig6", "--file", "kwalletrc", "--group", "Wallet", "--key", key, "--delete"],
                       check=False)


def main():
    if not os.path.exists("/usr/bin/ksecretd"):
        die("ksecretd is missing (package kwallet)")
    pid, comm = owner_comm(SS)
    if comm == "ksecretd":
        die("KWallet already answers the Secret Service: nothing to move (gnome-keyring is not running).", 0)
    if not comm or not comm.startswith("gnome-keyring"):
        die(f"the Secret Service is answered by {comm or 'nobody'}, not gnome-keyring: stopping")

    say("1/7  reading gnome-keyring…")
    items = read_all()
    portal = [it for it in items if it["attrs"].get("xdg:schema") == PORTAL_SCHEMA]
    move = [it for it in items if it not in portal]
    say(f"     {len(items)} items: {summary(items)}")
    if not move:
        die("nothing to move")

    say("2/7  your login password (the wallet's key is made from it, like at login)")
    while True:
        pw = getpass.getpass("     password: ")
        if pw and pw == getpass.getpass("     again:    "):
            break
        say("     they differ (or are empty), once more")

    say("3/7  stopping gnome-keyring and KWallet's daemons…")
    if not stop(SS, "gnome-keyring"):
        die("could not stop gnome-keyring; nothing was changed")
    for name in ("org.kde.ksecretd", "org.kde.kwalletd6"):
        stop(name, "k")
    set_kwalletrc()

    say("4/7  starting KWallet (as the login does)…")
    start_ksecretd(pw)
    wallet = os.path.join(DATA, "kwalletd", "kdewallet.kwl")
    before = os.stat(wallet).st_mtime_ns if os.path.exists(wallet) else 0

    say("5/7  writing…")
    coll, written, skipped = write_all(move)
    say(f"     {written} written, {skipped} already there")

    say("6/7  checking every item…")
    bad = verify(move)
    if bad:
        die(f"{bad} item(s) did not come back. gnome-keyring's files are untouched: log out and in to go back.")
    say(f"     all {len(move)} items read back byte for byte")

    # ksecretd writes the wallet file a few seconds after the last change: wait for
    # it, then start it again from the file, as the next login will, and check again.
    say("7/7  waiting for KWallet to save, then checking again from the saved file…")
    if written:
        for _ in range(120):
            if os.path.exists(wallet) and os.stat(wallet).st_mtime_ns != before:
                break
            time.sleep(0.5)
        else:
            die("KWallet did not save its file within a minute; do not log out, run this again")
        time.sleep(2)                         # let it finish writing
    stop(SS, "ksecretd")
    start_ksecretd(pw)
    pw = None
    bad = verify(move)
    if bad:
        die(f"{bad} item(s) were not in the saved wallet. gnome-keyring's files are untouched: log out and in to go back.")
    say(f"     all {len(move)} items there after a restart")

    apps = {it["attrs"].get("app_id") for it in portal if it["attrs"].get("app_id")}
    if apps:
        say(f"\nFlatpak apps that will ask you to sign in again: {', '.join(sorted(apps))}")
        backup_flatpak_keyrings(apps)
    say("\n✓ done. KWallet holds your secrets now.")
    say("  Next: remove gnome-keyring (shelly remove standard gnome-keyring) and log out and in:")
    say("  the wallet then unlocks with your login, and nothing starts gnome-keyring again.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        die("stopped; if it got past step 3, log out and in to get gnome-keyring back", 130)
