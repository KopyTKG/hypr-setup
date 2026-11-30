#!/usr/bin/python3 -I
"""SMB shares in yazi (keys: g s connect, g u disconnect).

  smb.py connect     pick a saved share, mount it (gvfs) and go there
  smb.py disconnect  unmount one

The shares are listed in ~/.config/smb-shares.conf, "Name | smb://server/share",
a private file that is not part of this repository. Passwords are asked here and
kept by gvfs in the login keyring; none is ever written to a file or put on a
command line.
"""

import getpass
import os
import re
import subprocess
import sys
from urllib.parse import quote, unquote, urlsplit

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

CONF = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "smb-shares.conf")
NEW, SEARCH, REMOVE = "+ New share…", "+ Search the network…", "- Remove a share…"
GOOD_SERVER = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,252}\Z")


class Quit(Exception):
    """Left with Esc, or nothing to do."""


def clean(text):
    return "".join(c for c in text if c.isprintable()).strip()


def ask(question, default=""):
    shown = f" [{default}]" if default else ""
    return clean(input(f"{question}{shown}: ")) or default


def choose(title, lines):
    """One of lines, picked in fzf."""
    done = subprocess.run(
        ["fzf", "--prompt", f"{title}> ", "--height", "~60%", "--reverse", "--no-multi"],
        input="\n".join(lines), stdout=subprocess.PIPE, text=True, check=False)
    picked = done.stdout.rstrip("\n")
    if done.returncode != 0 or picked not in lines:
        raise Quit
    return picked


def uri_for(server, share):
    if not GOOD_SERVER.match(server):
        raise ValueError(f"not a server name or address: {server!r}")
    if not share or any(c in share for c in "/\\") or not share.isprintable():
        raise ValueError(f"not a share name: {share!r}")
    return f"smb://{server}/{quote(share, safe='$')}"


def load():
    """name -> uri, of the lines that make sense."""
    shares = {}
    try:
        with open(CONF, encoding="utf-8") as f:
            for line in f:
                name, sep, uri = line.partition("|")
                name, uri = clean(name), uri.strip()
                if sep and name and not name.startswith("#") and uri.startswith("smb://") and " " not in uri:
                    shares[name] = uri
    except FileNotFoundError:
        pass
    return shares


def save(shares):
    os.makedirs(os.path.dirname(CONF), exist_ok=True)
    temp = CONF + ".tmp"
    with os.fdopen(os.open(temp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
        f.write("# SMB shares for yazi (smb.py): Name | smb://server/share\n")
        for name, uri in shares.items():
            f.write(f"{name} | {uri}\n")
    os.replace(temp, CONF)


def operation():
    """Answers what a server asks while mounting; the keyring keeps the password."""
    op = Gio.MountOperation()
    tries = {"n": 0}

    def password(op, message, user, domain, flags):
        tries["n"] += 1
        if tries["n"] > 3:
            op.reply(Gio.MountOperationResult.ABORTED)
            return
        print(message)
        try:
            if flags & Gio.AskPasswordFlags.NEED_USERNAME:
                op.set_username(ask("User", user or getpass.getuser()))
            if flags & Gio.AskPasswordFlags.NEED_DOMAIN:
                op.set_domain(ask("Domain", domain or "WORKGROUP"))
            if flags & Gio.AskPasswordFlags.NEED_PASSWORD:
                op.set_password(getpass.getpass("Password: "))
        except (KeyboardInterrupt, EOFError):
            op.reply(Gio.MountOperationResult.ABORTED)
            return
        if flags & Gio.AskPasswordFlags.SAVING_SUPPORTED:
            op.set_password_save(Gio.PasswordSave.PERMANENTLY)
        op.reply(Gio.MountOperationResult.HANDLED)

    def question(op, message, choices):
        print(message)
        for i, c in enumerate(choices, 1):
            print(f"  {i}) {c}")
        answer = ask("Which", "1")
        if answer.isdigit() and 0 < int(answer) <= len(choices):
            op.set_choice(int(answer) - 1)
            op.reply(Gio.MountOperationResult.HANDLED)
        else:
            op.reply(Gio.MountOperationResult.ABORTED)

    op.connect("ask-password", password)
    op.connect("ask-question", question)
    return op


def wait(start, finish):
    loop, failed = GLib.MainLoop(), []

    def done(source, result, _):
        try:
            finish(source, result)
        except GLib.Error as e:
            failed.append(e)
        loop.quit()

    start(done)
    loop.run()
    if failed:
        raise failed[0]


def mount(uri):
    """Mount what uri is on, unless it already is."""
    f = Gio.File.new_for_uri(uri)
    try:
        wait(lambda done: f.mount_enclosing_volume(Gio.MountMountFlags.NONE, operation(), None, done, None),
             lambda source, result: source.mount_enclosing_volume_finish(result))
    except GLib.Error as e:
        if e.matches(Gio.io_error_quark(), Gio.IOErrorEnum.ALREADY_MOUNTED):
            return f
        # A server asks for a password again both for a wrong one and for a
        # share it does not have, and then calls the dialog "cancelled".
        if "cancel" in e.message.lower():
            raise ValueError(f"could not mount {unquote(uri)}: wrong user or password, or no such share") from e
        raise
    return f


def shares_on(server):
    """The shares a server tells of; hidden ones (name$) are left out."""
    if not GOOD_SERVER.match(server):
        raise ValueError(f"not a server name or address: {server!r}")
    root = mount(f"smb://{server}/")
    names = []
    for info in root.enumerate_children("standard::name,standard::display-name", Gio.FileQueryInfoFlags.NONE, None):
        name = clean(info.get_display_name())
        if name and not name.endswith("$"):
            names.append(name)
    return sorted(names, key=str.lower)


def found_on_network():
    """"name  (host)" -> host, of the SMB servers that announce themselves."""
    done = subprocess.run(["avahi-browse", "-rtp", "_smb._tcp"], stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True, timeout=20, check=False)
    hosts = {}
    for line in done.stdout.splitlines():
        part = line.split(";")
        if len(part) > 7 and part[0] == "=":
            name = clean(re.sub(r"\\(\d{3})", lambda m: chr(int(m.group(1))), part[3]))
            host = part[6]
            if GOOD_SERVER.match(host):
                hosts[f"{name}  ({host})"] = host
    return hosts


def go(uri):
    f = mount(uri)
    path = f.get_path()  # through gvfs's FUSE folder
    if not path:
        raise ValueError("mounted, but there is no folder for it (is gvfsd-fuse running?)")
    subprocess.run(["ya", "emit", "cd", path], check=False)


def new(server=""):
    server = server or ask("Server (name or address)")
    if not server:
        raise Quit
    try:
        names = shares_on(server)
    except GLib.Error as e:
        print(f"Cannot list its shares: {e.message}")
        names = []
    other = "(type the share's name)"
    share = choose("Share", names + [other]) if names else other
    if share == other:
        share = ask("Share")
    uri = uri_for(server, share)
    shares = load()
    name = ask("Save as", f"{share} on {server.split('.')[0]}").replace("|", "/")
    go(uri)  # only what could be mounted is saved
    shares[name] = uri
    save(shares)


def forget(server):
    """The keyring's passwords for a server."""
    subprocess.run(["secret-tool", "clear", "protocol", "smb", "server", server], check=False)


def connect():
    shares = load()
    lines = list(shares) + [NEW, SEARCH] + ([REMOVE] if shares else [])
    picked = choose("Share", lines)
    if picked == NEW:
        new()
    elif picked == SEARCH:
        print("Searching the network…")
        hosts = found_on_network()
        if not hosts:
            raise ValueError("no SMB server announced itself; use \"New share…\" with its address")
        new(hosts[choose("Server", list(hosts))])
    elif picked == REMOVE:
        name = choose("Remove", list(shares))
        server = urlsplit(shares.pop(name)).hostname or ""
        save(shares)
        others = [u for u in shares.values() if urlsplit(u).hostname == server]
        if not others and ask(f"Forget the password for {server} too? [y/N]").lower() == "y":
            forget(server)
    else:
        go(shares[picked])


def disconnect():
    mounts = {}
    for m in Gio.VolumeMonitor.get().get_mounts():
        uri = m.get_root().get_uri()
        if uri.startswith("smb://"):
            mounts[f"{clean(m.get_name())}  {unquote(uri)}"] = m
    if not mounts:
        raise ValueError("no SMB share is mounted")
    m = mounts[choose("Disconnect", list(mounts))]
    inside = m.get_root().get_path()
    if inside and os.getcwd().startswith(inside):  # yazi must not keep it busy
        os.chdir(os.path.expanduser("~"))
        subprocess.run(["ya", "emit", "cd", os.path.expanduser("~")], check=False)
    wait(lambda done: m.unmount_with_operation(Gio.MountUnmountFlags.NONE, operation(), None, done, None),
         lambda source, result: source.unmount_with_operation_finish(result))


def main():
    what = {"connect": connect, "disconnect": disconnect}.get(sys.argv[1] if len(sys.argv) > 1 else "")
    if not what:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    try:
        what()
    except (Quit, KeyboardInterrupt, EOFError):
        return 0
    except (GLib.Error, ValueError, OSError, subprocess.SubprocessError) as e:
        print(getattr(e, "message", None) or e, file=sys.stderr)
        try:
            input("[Enter]")
        except (KeyboardInterrupt, EOFError):
            pass
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
