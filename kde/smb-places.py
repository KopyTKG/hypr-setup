#!/usr/bin/python3 -I
"""Put the saved SMB shares into Dolphin's Places panel (under Remote).

The shares are the ones yazi uses (g s): ~/.config/smb-shares.conf, one
"Name | smb://server/share" per line. Opening one from Places goes straight to
the server (0.2 s); the Network view waits about 10 s for WS-Discovery replies
every time, by design of Dolphin's SMB support.

Only adds: a share already in Places (same address) is left as it is, and one
you removed from the list stays in Places until you remove it there.
Run by install.sh; safe to repeat.
"""
import os
import re
import sys
from xml.sax.saxutils import escape, quoteattr

conf_home = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
data_home = os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share")
CONF = os.path.join(conf_home, "smb-shares.conf")
PLACES = os.path.join(data_home, "user-places.xbel")

EMPTY = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xbel>
<xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:kdepriv="http://www.kde.org/kdepriv" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
</xbel>
"""


def shares():
    try:
        with open(CONF, encoding="utf-8") as f:
            lines = f.read().splitlines()
    except FileNotFoundError:
        return []
    out = []
    for line in lines:
        name, sep, uri = (p.strip() for p in line.partition("|"))
        if sep and name and not name.startswith("#") and uri.startswith("smb://") and " " not in uri:
            out.append((name, uri))
    return out


def entry(name, uri):
    return (
        f" <bookmark href={quoteattr(uri)}>\n"
        f"  <title>{escape(name)}</title>\n"
        "  <info>\n"
        '   <metadata owner="http://freedesktop.org">\n'
        '    <bookmark:icon name="folder-network"/>\n'
        "   </metadata>\n"
        "  </info>\n"
        " </bookmark>\n"
    )


def main():
    wanted = shares()
    if not wanted:
        print(f"  no SMB shares in {CONF} (yazi: g s saves them)")
        return 0
    try:
        with open(PLACES, encoding="utf-8") as f:
            text = f.read()
    except FileNotFoundError:
        text = EMPTY
    if "</xbel>" not in text:
        print(f"  {PLACES} does not look like a places file: left alone", file=sys.stderr)
        return 1
    have = {m.group(1) for m in re.finditer(r'<bookmark\s+href="([^"]*)"', text)}
    have = {h.replace("&amp;", "&").rstrip("/").lower() for h in have}
    new = [(n, u) for n, u in wanted if u.rstrip("/").lower() not in have]
    if not new:
        print("  SMB shares already in Dolphin's Places")
        return 0
    i = text.rindex("</xbel>")
    text = text[:i] + "".join(entry(n, u) for n, u in new) + text[i:]
    os.makedirs(os.path.dirname(PLACES), exist_ok=True)
    tmp = PLACES + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, PLACES)
    print(f"  Dolphin Places: added {', '.join(n for n, _ in new)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
