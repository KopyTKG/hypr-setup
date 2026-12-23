#!/usr/bin/python3 -I
"""SMS and calls for the phone menu (spot-config/phone.sh), through KDE Connect.

  phone-sms.py threads DEVICE            the conversations, as menu rows
  phone-sms.py open DEVICE KEY           one of them: read it and reply, in a window
  phone-sms.py live DEVICE THREAD        that window's backend: its messages, as they come
  phone-sms.py people DEVICE             contacts matching $SPOT_QUERY, as menu rows
  phone-sms.py to DEVICE call|sms KEY    call or write to one of them

Messages come over the session bus from kdeconnectd and are only shown: nothing is
written to a file, and no text or number is put on a command line.
Contacts are the vCards KDE Connect copies from the phone.
A call is only prepared: the phone opens its dialer with the number, you press call.
"""

import glob
import json
import os
import quopri
import re
import subprocess
import sys
import textwrap
import time
import unicodedata

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

BUS = "org.kde.kdeconnect"
CONV = BUS + ".device.conversations"
HERE = os.path.dirname(os.path.realpath(__file__))
SHOWN = 30  # messages of a conversation
NUMBER = re.compile(r"\+?[0-9]{3,20}\Z")


class Fail(Exception):
    pass


def clean(text, limit=0):
    """One line without control or direction-changing characters: it comes from anyone."""
    text = "".join(" " if c in "\n\r\t" else c for c in text if c in "\n\r\t\u200d" or unicodedata.category(c)[0] != "C")
    text = " ".join(text.split())
    return text[: limit - 1] + "…" if limit and len(text) > limit else text


def bare(number):
    return re.sub(r"[\s().\-/]", "", number)


def same(number):
    """What two spellings of a number share (+420 777 123 456, 777123456)."""
    digits = re.sub(r"\D", "", number)
    return digits[-9:] if len(digits) >= 9 else bare(number).casefold()


def plain(text):
    return "".join(c for c in unicodedata.normalize("NFD", text.casefold()) if not unicodedata.combining(c))


class Phone:
    def __init__(self, device):
        if not re.fullmatch(r"[A-Za-z0-9_-]+", device):
            raise Fail("unknown device")
        self.device = device
        self.path = "/modules/kdeconnect/devices/" + device
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)

    def call(self, iface, method, args=None, sub=""):
        reply = self.bus.call_sync(BUS, self.path + sub, iface, method, args, None, 0, 10000)
        return reply.unpack() if reply else ()

    def latest(self):
        """The newest message of every conversation the daemon knows."""
        return [message(m) for m in self.call(CONV, "activeConversations")[0]]

    def listen(self, start, done, limit):
        """Collect messages signalled after start(), until done(list, idle, loaded) or limit seconds."""
        got, seen = [], {"at": time.monotonic(), "loaded": False}
        loop = GLib.MainLoop()

        def signal(_bus, _from, _path, _iface, name, args):
            seen["at"] = time.monotonic()
            if name in ("conversationCreated", "conversationUpdated"):
                got.append(message(args.unpack()[0]))
            elif name == "conversationLoaded":
                seen["loaded"] = True

        begin = time.monotonic()

        def tick():
            now = time.monotonic()
            if now - begin > limit or done(got, now - seen["at"], seen["loaded"]):
                loop.quit()
                return False
            return True

        sub = self.bus.signal_subscribe(BUS, CONV, None, self.path, None, 0, signal)
        try:
            start()
            GLib.timeout_add(50, tick)
            loop.run()
        finally:
            self.bus.signal_unsubscribe(sub)
        return got

    def threads(self):
        ask = lambda: self.call(CONV, "requestAllConversationThreads")  # noqa: E731
        found = self.latest()
        if found:
            ask()  # for the next look; what the daemon has is shown now
        else:
            self.listen(ask, lambda got, idle, _: got and idle > 0.4, 6)
            found = self.latest()
        return sorted(found, key=lambda m: m["date"], reverse=True)

    def thread(self, number):
        def done(got, idle, loaded):
            return len({m["id"] for m in got}) >= SHOWN or (got and idle > (0.4 if loaded else 3))

        ask = lambda: self.call(CONV, "requestConversation", GLib.Variant("(xii)", (number, 0, SHOWN)))  # noqa: E731
        got = {m["id"]: m for m in self.listen(ask, done, 7) if m["thread"] == number}
        return sorted(got.values(), key=lambda m: m["date"], reverse=True)

    def contacts(self):
        """[(name, number)] from the vCards KDE Connect keeps for this phone."""
        base = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
        people = set()
        for card in glob.glob(os.path.join(glob.escape(os.path.join(base, "kpeoplevcard", "kdeconnect-" + self.device)), "*.vcf")):
            try:
                with open(card, encoding="utf-8", errors="replace") as f:
                    people.update(vcard(f.read()))
            except OSError:
                continue
        return sorted(people, key=lambda p: plain(p[0]))


def message(value):
    event, body, addresses, date, kind, read, thread, uid, sim, attachments = value
    return {"body": body, "from": [a[0] for a in addresses], "date": date / 1000, "sent": kind in (2, 4, 5, 6),
            "failed": kind == 5, "unread": kind == 1 and not read, "thread": thread, "id": uid, "files": len(attachments)}


def vcard(text):
    text = re.sub(r"=\r?\n", "", text)           # quoted-printable soft breaks (vCard 2.1)
    text = re.sub(r"\r?\n[ \t]", "", text)       # folded lines
    name, numbers = "", []
    for line in text.splitlines():
        key, colon, value = line.partition(":")
        if not colon:
            continue
        key = key.upper()
        if "QUOTED-PRINTABLE" in key:
            value = quopri.decodestring(value.encode()).decode("utf-8", "replace")
        what = key.split(";")[0].split(".")[-1]
        if what == "FN":
            name = clean(re.sub(r"\\(.)", r"\1", value), 60)
        elif what == "TEL":
            number = bare(value.removeprefix("tel:"))
            if NUMBER.match(number):
                numbers.append(number)
    return [(name or n, n) for n in numbers]


def who(addresses, names):
    shown = [names.get(same(a)) or clean(a, 40) for a in addresses]
    return ", ".join(shown[:3]) + (f" +{len(shown) - 3}" if len(shown) > 3 else "") or "unknown"


def when(stamp):
    then, now = time.localtime(stamp), time.localtime()
    if then[:3] == now[:3]:
        return time.strftime("%H:%M", then)
    return time.strftime("%-d.%-m. %H:%M" if then[0] == now[0] else "%-d.%-m.%Y", then)


def body(m):
    files = "[attachment]" if m["files"] == 1 else f"[{m['files']} attachments]" if m["files"] else ""
    return " ".join(filter(None, (clean(m["body"]), files))) or "[empty]"


def names_of(phone):
    return {same(number): name for name, number in phone.contacts()}


def threads(phone):
    found = phone.threads()
    if not found:
        print("No messages came: allow SMS in KDE Connect on the phone\tnone")
        return
    names = names_of(phone)
    for m in found[:200]:
        mark = "●" if m["unread"] else "→" if m["sent"] else " "
        print(f"{mark} {who(m['from'], names)}   {when(m['date'])}   {clean(body(m), 60)}\tt:{m['thread']}")


def ask(title, phone=None, thread=None):
    """The reply dialog (a conversation's window when thread is given): what was typed, or None."""
    env = dict(os.environ, SPOT_TITLE=title)
    for name in ("SPOT_BACK", "SPOT_QUERY", "SPOT_DEFAULT", "SPOT_PLACEHOLDER"):
        env.pop(name, None)
    if thread is None:
        config = "phone-sms-new.toml"
    else:
        config = "phone-sms.toml"
        env.update(PHONE_ID=phone.device, PHONE_THREAD=str(thread))
    done = subprocess.run(["spot", os.path.join(HERE, config)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, text=True, env=env)
    return done.stdout.strip() or None if done.returncode == 0 else None


def notify(title, text=""):
    text = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    subprocess.run(["notify-send", "-a", "spot", "--", title, text])


def lines(messages):
    """A conversation's rows, newest first (next to the reply), long ones wrapped."""
    rows = []
    for m in messages:
        mark = "✗" if m["failed"] else "→" if m["sent"] else "←"
        first, *rest = textwrap.wrap(body(m), 58) or [""]
        rows += [f"{mark} {when(m['date'])}  {first}"] + ["      " + line for line in rest]
    return rows


def open_thread(phone, key):
    if key == "none":
        return
    if not re.fullmatch(r"t:-?[0-9]+", key):
        raise Fail("unknown conversation")
    number = int(key[2:])
    # Not known: the daemon restarted since the menu was drawn.
    known = any(m["thread"] == number for m in phone.latest()) or any(m["thread"] == number for m in phone.threads())
    messages = phone.thread(number) if known else []
    if not messages:
        raise Fail("the phone did not send that conversation")
    name = who(messages[0]["from"], names_of(phone))
    # The window closes when a reply is sent: hand it to the phone and open it again,
    # until Esc. What was sent shows up in it once the phone has sent it.
    while True:
        reply = ask(name, phone, number)
        if not reply:
            return
        phone.call(CONV, "replyToConversation", GLib.Variant("(xsav)", (number, reply, [])))


def live(phone, thread):
    """Backend of a conversation's window (spot's [backend], JSON lines): publish its
    rows now and whenever a message of it comes, until spot closes stdin."""
    if not re.fullmatch(r"-?[0-9]+", thread):
        raise Fail("unknown conversation")
    number, loop = int(thread), GLib.MainLoop()

    def say(line):
        sys.stdout.write(json.dumps(line, ensure_ascii=False) + "\n")
        sys.stdout.flush()

    say({"protocol": 1})
    try:
        shown = {m["id"]: m for m in phone.thread(number)}
    except GLib.Error:
        shown = None
    if shown:
        say({"publish": "thread", "data": lines(sorted(shown.values(), key=lambda m: m["date"], reverse=True))})
    else:
        say({"publish": "thread", "error": "the phone did not send this conversation"})
        shown = {}

    def signal(_bus, _from, _path, _iface, name, args):
        if name not in ("conversationCreated", "conversationUpdated"):
            return
        m = message(args.unpack()[0])
        if m["thread"] != number or shown.get(m["id"]) == m:
            return
        shown[m["id"]] = m
        newest = sorted(shown.values(), key=lambda m: m["date"], reverse=True)[:SHOWN]
        say({"publish": "thread", "data": lines(newest)})

    def request(_fd, _cond):
        line = sys.stdin.readline()
        if not line:  # the window was closed
            loop.quit()
            return False
        try:
            asked = json.loads(line)
        except ValueError:
            return True
        if isinstance(asked, dict) and "request" in asked:
            say({"reply": asked["request"], "error": "this window takes no requests"})
        return True

    phone.bus.signal_subscribe(BUS, CONV, None, phone.path, None, 0, signal)
    GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, request)
    loop.run()


def people(phone):
    query = os.environ.get("SPOT_QUERY", "").strip()
    number, everyone = bare(query), phone.contacts()
    if NUMBER.match(number):
        print(f"{number}\tn:{number}")
    words, digits = plain(query).split(), number if re.fullmatch(r"\+?[0-9]{3,}", number) else ""
    for name, tel in everyone:
        if all(w in plain(name) for w in words) or (digits and digits in tel):
            if tel != number:
                print(f"{name}   {tel}\tn:{tel}")
    if not everyone:
        try:
            phone.call(BUS + ".device.contacts", "synchronizeRemoteWithLocal", sub="/contacts")
        except GLib.Error:
            pass
        print("No contacts yet: allow Contacts in KDE Connect on the phone, or type a number\tnone")


def to(phone, do, key):
    if key == "none":
        return
    number = key.removeprefix("n:")
    if not NUMBER.match(number):
        raise Fail("not a phone number")
    name = names_of(phone).get(same(number))
    name = f"{name} ({number})" if name else number
    if do == "call":
        phone.call(BUS + ".device.share", "shareUrl", GLib.Variant("(s)", ("tel:" + number,)), "/share")
        notify("Call " + name, "Open it on the phone (tap the notification), then press call")
    elif do == "sms":
        text = ask("SMS to " + name)
        if text:
            to_whom = [GLib.Variant("(s)", (number,))]
            phone.call(CONV, "sendWithoutConversation", GLib.Variant("(avsav)", (to_whom, text, [])))
            notify("SMS handed to the phone", "to " + name)
    else:
        raise Fail("unknown action")


def main():
    commands = {"threads": (threads, 1), "open": (open_thread, 2), "live": (live, 2), "people": (people, 1), "to": (to, 3)}
    run, count = commands.get(sys.argv[1] if len(sys.argv) > 1 else "", (None, 0))
    if not run or len(sys.argv) != 2 + count:
        sys.exit(__doc__)
    try:
        run(Phone(sys.argv[2]), *sys.argv[3:])
    except (Fail, GLib.Error) as e:
        why = str(e) if isinstance(e, Fail) else "KDE Connect did not answer, or SMS is off for this phone"
        if sys.argv[1] == "live":
            print(why, file=sys.stderr)  # the window says it (stderr's last line)
            sys.exit(1)
        if sys.argv[1] in ("threads", "people"):
            sys.exit(why)  # the menu says it
        subprocess.run(["notify-send", "-u", "critical", "-a", "spot", "--", "Phone: not done", why])
        sys.exit(1)


main()
