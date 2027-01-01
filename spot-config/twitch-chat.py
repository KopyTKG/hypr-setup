#!/usr/bin/env python3
"""Backend of twitch-chat.toml: your channel's chat, newest message on top.

It only reads, over Twitch's IRC with an anonymous name, so it needs no
permission of its own. Which channel is yours comes from `twitch.py login`.
Messages a moderator removes, and those of someone timed out, leave the list.
"""

import json
import random
import socket
import ssl
import sys
import textwrap
import threading
import time

import twitch

KEEP = 60  # messages
WIDTH = 36  # characters to a row of the 320 px column


def send(message):
    print(json.dumps(message), flush=True)


def publish(rows):
    send({"publish": "lines", "data": rows})


def note(text):
    publish([{"label": text, "key": "note"}])


def rows(messages):
    out = []
    for message in reversed(messages):
        parts = textwrap.wrap(f"{message['name']}: {message['text']}", WIDTH, subsequent_indent="  ")
        out += [{"label": part, "key": f"{message['id']}.{n}"} for n, part in enumerate(parts)]
    return out


def channel():
    account = twitch.load()
    if not account:
        raise RuntimeError("not logged in: twitch.py login")
    return twitch.get(account, "users")["data"][0]["login"]


def parse(line):
    """`@tags :user!user@host COMMAND #channel :text`, every part but COMMAND optional."""
    tags, user = {}, ""
    if line.startswith("@"):
        head, line = line[1:].split(" ", 1)
        tags = dict(tag.partition("=")[::2] for tag in head.split(";"))
    if line.startswith(":"):
        prefix, line = line[1:].split(" ", 1)
        user = prefix.partition("!")[0]
    head, _, text = line.partition(" :")
    return tags, user, head.split(" ")[0], text


def listen(name):
    messages = []
    context = ssl.create_default_context()
    with socket.create_connection(("irc.chat.twitch.tv", 6697), timeout=10) as plain:
        with context.wrap_socket(plain, server_hostname="irc.chat.twitch.tv") as irc:
            def say(line):
                irc.sendall((line + "\r\n").encode())

            say("CAP REQ :twitch.tv/tags twitch.tv/commands")
            say(f"NICK justinfan{random.randrange(10000, 99999)}")
            say(f"JOIN #{name}")
            irc.settimeout(360)  # Twitch pings about every five minutes
            note(f"#{name}: no messages yet")
            for raw in irc.makefile(encoding="utf-8", errors="replace", newline="\r\n"):
                tags, user, command, text = parse(raw.rstrip("\r\n"))
                if command == "PING":
                    say(f"PONG :{text}")
                    continue
                if command == "PRIVMSG":
                    if text.startswith("\x01ACTION "):
                        text = text[8:].rstrip("\x01")
                    messages = (messages + [{"id": tags.get("id", str(time.monotonic())), "user": user,
                                             "name": tags.get("display-name") or user, "text": text}])[-KEEP:]
                elif command == "CLEARMSG":
                    messages = [m for m in messages if m["id"] != tags.get("target-msg-id")]
                elif command == "CLEARCHAT":  # with a name: that user; without: the whole chat
                    messages = [m for m in messages if text and m["user"] != text]
                elif command == "RECONNECT":
                    return
                else:
                    continue
                publish(rows(messages))


def run():
    while True:
        try:
            listen(channel())
        except (OSError, RuntimeError) as error:
            note(str(error)[:WIDTH])
        time.sleep(10)


def main():
    send({"protocol": 1})
    publish([])
    threading.Thread(target=run, daemon=True).start()
    for _ in sys.stdin:  # spot asks nothing; its end means the widget is gone
        pass


if __name__ == "__main__":
    main()
