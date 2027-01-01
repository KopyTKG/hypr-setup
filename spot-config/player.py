#!/usr/bin/python3
"""Backend of player.toml: pushes Spotify's song and a sound wave to the widget.

The song follows `playerctl --follow`; the wave is cava's raw output drawn with
block characters. It hears only the apps in APPS: a capture stream that connects
to nothing by itself (pw-record) has their outputs linked to it, which leaves
where they play as it is, and cava reads what it records.
"""

import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time

PLAYER = "spotify"
APPS = ("spotify", "zen", "chromium")   # PipeWire node names the wave hears
CAPTURE = f"spot-wave-{os.getpid()}"
RATE = 44100
BARS = 16
BLOCKS = "▁▂▃▄▅▆▇█"
RANGE = 100
LOG = 10        # steepness of the log curve: higher lifts the quiet bars more
FITS = 26       # characters of a line: a longer one stretches the widget past its width
STEP = 0.25     # seconds between two moves of a long title
REST = 8        # moves it waits at its start
CAVA = f"""
[general]
bars = {BARS}
framerate = 30

[input]
method = fifo
source = /dev/stdin
sample_rate = {RATE}
sample_bits = 16

[output]
method = raw
raw_target = /dev/stdout
data_format = ascii
ascii_max_range = {RANGE}
channels = mono
"""

lock = threading.Lock()
title = "Nothing playing"
children = []


def send(message):
    with lock:
        print(json.dumps(message), flush=True)


def publish(name, data):
    send({"publish": name, "data": data})


def start(command, stdin=subprocess.DEVNULL):
    child = subprocess.Popen(command, stdin=stdin, stdout=subprocess.PIPE, text=True)
    children.append(child)
    return child


def cut(text):
    return text if len(text) <= FITS else text[:FITS - 1].rstrip() + "…"


def scroll():
    """Show the title; one too long for its line goes round, after a rest at its start."""
    shown, step = None, 0
    while True:
        text = title
        if text != shown:
            shown, step = text, 0
            publish("title", cut(text))
        elif len(text) > FITS:
            step += 1
            # no-break spaces: a space at either end of the line would be dropped
            loop = (text + "   ·   ").replace(" ", "\u00a0")
            at = max(0, step - REST) % len(loop)
            if at == 0 and step > REST:
                step = 0
            publish("title", (loop + loop)[at:at + FITS])
        time.sleep(STEP)


def song():
    global title
    child = start(["playerctl", "-p", PLAYER, "metadata", "--follow", "--format", "{{title}}\t{{artist}}"])
    for line in child.stdout:
        name, _, artist = line.rstrip("\n").partition("\t")
        title = name or "Nothing playing"
        publish("artist", cut(artist))


def block(level):
    height = math.log1p(LOG * min(level, RANGE) / RANGE) / math.log1p(LOG)
    return BLOCKS[round(height * (len(BLOCKS) - 1))]


def ports(side):
    """(id, node, port) of every output (-o) or input (-i) port."""
    listing = subprocess.run(["pw-link", side, "-I"], capture_output=True, text=True).stdout
    for line in listing.splitlines():
        number, _, name = line.strip().partition(" ")
        node, _, port = name.strip().rpartition(":")
        yield number, node, port


def listen():
    """Keep the apps' outputs linked to the capture, streams come and go."""
    while True:
        inputs = {port: number for number, node, port in ports("-i") if node == CAPTURE}
        for number, node, port in ports("-o"):
            into = inputs.get(port.replace("output_", "input_"))
            if into and node.lower() in APPS:
                # Fails when they are linked already, which is fine.
                subprocess.run(["pw-link", number, into], capture_output=True)
        time.sleep(1)


def wave():
    if not shutil.which("cava"):
        publish("wave", "cava is not installed")
        return
    with tempfile.NamedTemporaryFile("w", suffix=".cava", delete=False) as config:
        config.write(CAVA)
    capture = start([
        "pw-record", "--raw", "--target", "0", "--rate", str(RATE), "--channels", "2", "--format", "s16",
        "-P", f"{{ node.name = {CAPTURE} node.autoconnect = false }}", "-",
    ])
    child = start(["cava", "-p", config.name], stdin=capture.stdout)
    threading.Thread(target=listen, daemon=True).start()
    shown = None
    try:
        for line in child.stdout:
            text = "".join(block(int(n)) for n in line.split(";") if n.isdigit())
            if text and text != shown:
                shown = text
                publish("wave", text)
    finally:
        os.unlink(config.name)


def main():
    send({"protocol": 1})
    publish("artist", "")
    publish("wave", BLOCKS[0] * BARS)
    for job in (song, scroll, wave):
        threading.Thread(target=job, daemon=True).start()
    try:
        for _ in sys.stdin:  # spot asks nothing; its end means the widget is gone
            pass
    finally:
        for child in children:
            child.terminate()


if __name__ == "__main__":
    main()
