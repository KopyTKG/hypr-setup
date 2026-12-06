#!/usr/bin/env python3
"""keybind-legend: draws every active keybind onto a keyboard diagram.

Reads a Hyprland (hyprland.lua or hyprland.conf), Sway or Niri config, works
out a label for each bind, and writes one self-contained HTML page with a
keyboard view and a list view. Stdlib only."""

import argparse
import bisect
import glob
import hashlib
import html
import json
import os
import re
import subprocess
import sys
from pathlib import Path

HOME = Path.home()
XDG_CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or HOME / ".config")
XDG_CACHE = Path(os.environ.get("XDG_CACHE_HOME") or HOME / ".cache")
DEFAULT_OUTPUT = XDG_CACHE / "hypr/keybind-legend.html"
CONFIG_DIR = XDG_CONFIG / "keybind-legend"  # theme (one-line name) + theme.css live here

# wallust palette files, tried in order; falls back to the Everforest set below
PALETTE_CANDIDATES = [
    XDG_CACHE / "wallust/quickshell-colors.json",
    XDG_CACHE / "wallust/colors.json",
]

# Everforest Dark, used when no wallust palette is present
FALLBACK = {
    "bg": "#2D353B", "fg": "#D3C6AA",
    "c0": "#343F44", "c1": "#E67E80", "c2": "#A7C080", "c3": "#DBBC7F",
    "c4": "#7FBBB3", "c5": "#D699B6", "c6": "#83C092", "c7": "#D3C6AA",
    "c8": "#5C6A72", "c9": "#F85552", "c10": "#8DA101", "c11": "#DFA000",
    "c12": "#3A94C5", "c13": "#DF69BA", "c14": "#35A77C", "c15": "#DFDDC8",
}

# built-in named themes for people who don't run wallust; pick with --theme <name>
# or drop the name in ~/.config/keybind-legend/theme
THEMES = {
    "everforest": FALLBACK,
    "nord": {
        "bg": "#2E3440", "fg": "#D8DEE9",
        "c0": "#3B4252", "c1": "#BF616A", "c2": "#A3BE8C", "c3": "#EBCB8B",
        "c4": "#81A1C1", "c5": "#B48EAD", "c6": "#88C0D0", "c7": "#E5E9F0",
        "c8": "#4C566A", "c9": "#BF616A", "c10": "#A3BE8C", "c11": "#EBCB8B",
        "c12": "#81A1C1", "c13": "#B48EAD", "c14": "#8FBCBB", "c15": "#ECEFF4",
    },
    "gruvbox": {
        "bg": "#282828", "fg": "#EBDBB2",
        "c0": "#3C3836", "c1": "#CC241D", "c2": "#98971A", "c3": "#D79921",
        "c4": "#458588", "c5": "#B16286", "c6": "#689D6A", "c7": "#A89984",
        "c8": "#928374", "c9": "#FB4934", "c10": "#B8BB26", "c11": "#FABD2F",
        "c12": "#83A598", "c13": "#D3869B", "c14": "#8EC07C", "c15": "#EBDBB2",
    },
    "catppuccin": {
        "bg": "#1E1E2E", "fg": "#CDD6F4",
        "c0": "#313244", "c1": "#F38BA8", "c2": "#A6E3A1", "c3": "#F9E2AF",
        "c4": "#89B4FA", "c5": "#CBA6F7", "c6": "#94E2D5", "c7": "#BAC2DE",
        "c8": "#6C7086", "c9": "#F38BA8", "c10": "#A6E3A1", "c11": "#F9E2AF",
        "c12": "#89B4FA", "c13": "#CBA6F7", "c14": "#94E2D5", "c15": "#A6ADC8",
    },
    "tokyonight": {
        "bg": "#1A1B26", "fg": "#C0CAF5",
        "c0": "#24283B", "c1": "#F7768E", "c2": "#9ECE6A", "c3": "#E0AF68",
        "c4": "#7AA2F7", "c5": "#BB9AF7", "c6": "#7DCFFF", "c7": "#A9B1D6",
        "c8": "#565F89", "c9": "#F7768E", "c10": "#9ECE6A", "c11": "#E0AF68",
        "c12": "#7AA2F7", "c13": "#BB9AF7", "c14": "#7DCFFF", "c15": "#C0CAF5",
    },
    "dracula": {
        "bg": "#282A36", "fg": "#F8F8F2",
        "c0": "#44475A", "c1": "#FF5555", "c2": "#50FA7B", "c3": "#F1FA8C",
        "c4": "#BD93F9", "c5": "#FF79C6", "c6": "#8BE9FD", "c7": "#F8F8F2",
        "c8": "#6272A4", "c9": "#FF6E6E", "c10": "#69FF94", "c11": "#FFFFA5",
        "c12": "#D6ACFF", "c13": "#FF92DF", "c14": "#A4FFFF", "c15": "#FFFFFF",
    },
    "rose-pine": {
        "bg": "#191724", "fg": "#E0DEF4",
        "c0": "#1F1D2E", "c1": "#EB6F92", "c2": "#9CCFD8", "c3": "#F6C177",
        "c4": "#31748F", "c5": "#C4A7E7", "c6": "#9CCFD8", "c7": "#E0DEF4",
        "c8": "#6E6A86", "c9": "#EB6F92", "c10": "#9CCFD8", "c11": "#F6C177",
        "c12": "#31748F", "c13": "#C4A7E7", "c14": "#EBBCBA", "c15": "#E0DEF4",
    },
}

# hyprland 0.55+ loads hyprland.lua over hyprland.conf when both exist, so same order here
CONFIG_PATHS = {
    "hyprland": [XDG_CONFIG / "hypr/hyprland.lua", XDG_CONFIG / "hypr/hyprland.conf"],
    "sway": [XDG_CONFIG / "sway/config", HOME / ".sway/config"],
    "niri": [XDG_CONFIG / "niri/config.kdl"],
}

COLOR_TEMPLATE = """    --bg: {bg};
    --bg-deep: color-mix(in srgb, {bg} 40%, black);
    --bg-surface: {c0};
    --fg: {fg};
    --fg-dim: {c8};
    --border: color-mix(in srgb, {c8} 50%, transparent);
    --accent: {c6};
    --mod-super: {c4};
    --mod-super-shift: {c1};
    --mod-super-ctrl: {c5};
    --mod-super-alt: {c2};
    --mod-ctrl: {c12};
    --mod-ctrl-alt: {c9};
    --mod-bare: {c3};
    --mod-super-alt-shift: {c13};
    --mod-super-ctrl-shift: {c11};
"""

ARROW = "\u2192"

# -- normalization --
# every parser funnels through mk() so the page sees one vocabulary
MOD_MAP = {
    "super": "SUPER", "mod4": "SUPER", "mod": "SUPER", "meta": "SUPER",
    "logo": "SUPER", "win": "SUPER", "hyper": "SUPER",
    "shift": "SHIFT",
    "ctrl": "CTRL", "control": "CTRL",
    "alt": "ALT", "mod1": "ALT",
}
KEY_MAP = {
    "prior": "pageup", "next": "pagedown",
    "page_up": "pageup", "page_down": "pagedown",
    "enter": "return", "esc": "escape", "del": "delete",
}


def norm_mods(raw):
    """raw mod string -> sorted '+'-joined tokens (SHIFT+SUPER, ALT+CTRL, ...)."""
    if not raw:
        return ""
    toks = []
    for t in re.split(r"[+\s_]+", raw.strip()):
        t = t.lstrip("$").lower()
        found = [MOD_MAP[t]] if t in MOD_MAP else []
        if not found and t:
            # hyprland matches mod names as substrings, so SUPERSHIFT is legal there
            found = [MOD_MAP[n] for n in ("super", "shift", "ctrl", "control", "alt") if n in t]
        for c in found:
            if c not in toks:
                toks.append(c)
    return "+".join(sorted(toks))


def norm_key(k):
    k = k.strip().lower()
    return KEY_MAP.get(k, k)


def mk(mods, key, dispatcher="", args="", comment="", category="General", src=""):
    return {
        "mods": norm_mods(mods),
        "key": norm_key(key),
        "dispatcher": dispatcher or "",
        "args": (args or "").strip(),
        "comment": (comment or "").strip(),
        "category": (category or "General").strip() or "General",
        "src": (src or "").strip(),
    }


RULE = "-=_#*\u2500\u2501\u2550"


def header_from_comment(raw, prefix):
    """Section-header comment -> category name, else None.

    A header is either fenced by a rule (2+ dashes / box chars) or ALL CAPS.
    A single dash inside prose ("left-hand") doesn't count."""
    s = raw.strip()
    if not s.startswith(prefix):
        return None
    body = s[len(prefix):].strip()
    m = re.match(r"^[%s\s]*(.+?)[%s\s]*$" % (RULE, RULE), body)
    if not m:
        return None
    text = m.group(1).strip()
    if not text or not any(ch.isalpha() for ch in text):
        return None
    decorated = bool(re.match(r"^[%s]{2,}" % RULE, body) or re.search(r"[%s]{2,}$" % RULE, body))
    upperish = bool(re.match(r"^[A-Z0-9 /&+()._-]+$", text))
    if decorated or upperish:
        return re.sub(r"\s*\(.*?\)\s*$", "", text).strip() or text
    return None


# -- labels --
DIRS = {"l": "Left", "r": "Right", "u": "Up", "d": "Down"}
EXEC_APPS = [
    ("fuzzel", "App Launcher"), ("steam", "Steam"), ("lutris", "Lutris"), ("code", "VS Code"),
    ("librewolf", "LibreWolf"), ("brave", "Brave"), ("firefox", "Firefox"), ("thunar", "File Manager"),
    ("nautilus", "File Manager"), ("kitty", "Terminal"), ("foot", "Terminal"), ("alacritty", "Terminal"),
    ("nvidia-settings", "GPU Settings"), ("hyprctl reload", "Reload Hyprland"),
    ("hyprctl dispatch exit", "Exit Hyprland"), ("keybind-legend", "Keybind Legend"), ("dunstctl close-all", "Dismiss All"),
    ("dunstctl close", "Dismiss Notification"), ("dunstctl history-pop", "Notification History"),
]


def title_words(s):
    s = re.sub(r"[-_]+", " ", s).strip()
    return re.sub(r"\b[a-z]", lambda m: m.group().upper(), s)


def _cap(s):
    return s[:1].upper() + s[1:]


def _num(s):
    try:
        return float(s.rstrip("%"))
    except ValueError:
        return 0.0


def _script_name(path):
    base = [p for p in path.split("/") if p]
    base = base[-1] if base else path
    return title_words(re.sub(r"\.(sh|py)$", "", base, flags=re.I))


def humanize_exec(c):
    c = c.strip()
    first = c.split()[0] if c else ""
    # a script path names itself; a path further along (grim ~/x.png) says nothing
    if "/" in first:
        name = _script_name(first)
        rest = c[len(first):].strip()
        if rest and len(rest) <= 16 and not re.search(r"[/|;&$]", rest):
            return name + " " + title_words(rest)
        return name
    # before the app list, or 'kitty -e btop' would just read Terminal
    m = re.match(r"^(?:kitty|foot|alacritty|wezterm start)\s+(?:-e|--)\s+(\S+)", c)
    if m:
        return _script_name(m.group(1)) + " (Terminal)"
    for k, v in EXEC_APPS:
        if c == k or c.startswith(k + " "):
            return v
    has = lambda *xs: all(x in c for x in xs)
    rules = [
        (has("set-volume") and c.endswith("+"), "Volume Up"), (has("set-volume") and c.endswith("-"), "Volume Down"),
        (has("set-mute", "SOURCE"), "Toggle Mic Mute"), (has("set-mute", "toggle"), "Toggle Mute"),
        (has("set-sink-volume", "+"), "Volume Up"), (has("set-sink-volume", "-"), "Volume Down"),
        (has("set-sink-mute"), "Toggle Mute"), (has("set-source-mute"), "Toggle Mic Mute"),
        (has("playerctl play-pause"), "Play/Pause"), (has("playerctl next"), "Next Track"),
        (has("playerctl previous"), "Prev Track"),
        (has("grim", "slurp", "wl-copy"), "Region " + ARROW + " Clipboard"),
        (has("grim", "slurp"), "Screenshot Region"),
        (has("grim", "wl-copy"), "Screen " + ARROW + " Clipboard"), (has("grim"), "Screenshot"),
        (has("cliphist"), "Clipboard History"),
        (has("brightnessctl", "+"), "Brightness Up"), (has("brightnessctl", "-"), "Brightness Down"),
        (has("systemctl poweroff"), "Power Off"), (has("systemctl reboot"), "Reboot"),
        (has("quickshell kill") or has("killall quickshell"), "Reload Quickshell"),
    ]
    for hit, label in rules:
        if hit:
            return label
    return c[:32] + "..." if len(c) > 35 else c


def humanize(b):
    """bind -> short label. A comment / description from the config always wins."""
    if b["comment"]:
        return _cap(b["comment"])
    d, a = b["dispatcher"], b["args"]
    simple = {
        "killactive": "Close Window", "exit": "Exit Hyprland", "togglefloating": "Toggle Floating",
        "pseudo": "Pseudo Tile", "togglesplit": "Toggle Split", "centerwindow": "Center Window",
        "pin": "Pin Window", "forcerendererreload": "Reload Renderer",
    }
    if d in simple:
        return simple[d]
    if d == "exec":
        return humanize_exec(a)
    if d == "cyclenext":
        return "Previous Window" if a == "prev" else "Next Window"
    if d == "fullscreen":
        # hyprlang: no arg / 0 is real fullscreen, 1 is maximize
        return "Maximize" if a == "1" else "True Fullscreen"
    if d in ("movefocus", "movewindow", "swapwindow"):
        verb = {"movefocus": "Focus", "movewindow": "Move", "swapwindow": "Swap"}[d]
        return verb + " " + DIRS.get(a, a)
    if d == "resizeactive":
        p = [x for x in re.split(r"[, ]+", a) if x]
        if p and p[0] == "exact" and len(p) >= 3:
            return "Resize to %sx%s" % (p[1], p[2])
        x, y = (_num(p[0]) if p else 0.0), (_num(p[1]) if len(p) > 1 else 0.0)
        if y == 0:
            return "Shrink Width" if x < 0 else "Grow Width"
        return "Shrink Height" if y < 0 else "Grow Height"
    if d == "workspace":
        if re.fullmatch(r"[erm]\+1", a):
            return "Next Workspace"
        if re.fullmatch(r"[erm]-1", a):
            return "Prev Workspace"
        return "Workspace " + a
    if d in ("movetoworkspace", "movetoworkspacesilent"):
        if re.fullmatch(r"\d+", a):
            return "Move %s WS %s" % (ARROW, a)
        if a.startswith("special:"):
            return "Move %s %s" % (ARROW, _cap(a[len("special:"):]))
        return "Move %s %s" % (ARROW, a)
    if d == "togglespecialworkspace":
        return "Toggle " + _cap(a or "special")
    if d == "layoutmsg":
        return {"togglesplit": "Toggle Split", "swapsplit": "Swap Split"}.get(a, "Layout: " + a)
    if d == "global":
        return title_words(a.split(":")[-1])
    if d == "submap":
        return "Leave Submap" if a == "reset" else "Submap: " + a
    if d == "lua":
        # "bump_opacity -0.05": title the name, keep the args as written
        name, _, rest = a.partition(" ")
        return (title_words(name) + (" " + rest if rest else "")) if name else "Lua Function"
    return (d + " " + a).strip()


# -- Hyprland (hyprlang .conf) --
BIND_RE = re.compile(r"^bind([a-z]*)\s*=\s*(.*)$")


def split_hypr_comment(line):
    """hyprlang: '#' starts a comment, '##' is a literal '#'."""
    out, i = [], 0
    while i < len(line):
        if line[i] == "#":
            if line[i + 1:i + 2] == "#":
                out.append("#")
                i += 2
                continue
            return "".join(out), line[i + 1:].strip()
        out.append(line[i])
        i += 1
    return "".join(out), ""


def _expand_path(p, base):
    p = os.path.expandvars(os.path.expanduser(p.strip().strip('"')))
    if not os.path.isabs(p):
        p = os.path.join(str(base), p)
    return sorted(glob.glob(p)) or []


def parse_hyprland(text, path=None, files=None):
    """hyprland.conf. Follows `source =` includes; `files` collects every file read."""
    state = {"vars": {}, "binds": [], "category": "General", "submap": None}
    _hypr_conf_lines(text, Path(path).parent if path else Path.cwd(), state, files, 0)
    return state["binds"]


def _hypr_conf_lines(text, base, st, files, depth):
    variables = st["vars"]

    def resolve(s):
        for k in sorted(variables, key=len, reverse=True):
            s = s.replace("$" + k, variables[k])
        return s

    for raw in text.splitlines():
        line = raw.strip()
        if line.startswith("#"):
            h = header_from_comment(line, "#")
            if h is not None and not st["submap"]:
                st["category"] = h
            continue
        code, comment = split_hypr_comment(line)
        code = code.strip()
        if not code:
            continue
        m = re.match(r"^\$([A-Za-z0-9_]+)\s*=\s*(.*)$", code)
        if m:
            # resolve at definition time so $a = $b chains work
            variables[m.group(1)] = resolve(m.group(2).strip())
            continue
        m = re.match(r"^(submap|source|unbind)\s*=\s*(.*)$", code)
        if m:
            kind, val = m.group(1), resolve(m.group(2)).strip()
            if kind == "submap":
                st["submap"] = None if val in ("reset", "") else val.split(",")[0].strip()
            elif kind == "source" and depth < 10:
                for f in _expand_path(val, base):
                    if files is not None:
                        files.append(Path(f))
                    try:
                        sub = Path(f).read_text(errors="replace")
                    except OSError:
                        continue
                    # a header inside the sourced file shouldn't leak into the rest of this one
                    cat = st["category"]
                    _hypr_conf_lines(sub, Path(f).parent, st, files, depth + 1)
                    st["category"] = cat
            elif kind == "unbind":
                p = [x.strip() for x in val.split(",")]
                if len(p) >= 2:
                    gone = (norm_mods(p[0]), norm_key(p[1]))
                    st["binds"] = [b for b in st["binds"] if (b["mods"], b["key"]) != gone]
            continue
        m = BIND_RE.match(code)
        if not m:
            continue
        flags, content = m.group(1), resolve(m.group(2))
        if "m" in flags:  # mouse drag binds
            continue
        parts = [p.strip() for p in content.split(",")]
        desc = ""
        if "d" in flags:  # bindd = MODS, key, description, dispatcher, args
            if len(parts) < 4:
                continue
            desc = parts.pop(2)
        if len(parts) < 3:
            continue
        mods, key, dispatcher = parts[0], parts[1], parts[2]
        if key.startswith("mouse:"):
            continue
        category = "Submap: " + st["submap"] if st["submap"] else st["category"]
        st["binds"].append(mk(mods, key, dispatcher, ",".join(parts[3:]), desc or comment, category, line))


# -- Hyprland (lua, 0.55+) --
# Not a Lua VM. It walks the token stream and evaluates the subset a config
# uses to build binds: locals, string concat, tables, numeric/ipairs loops,
# if with a known condition, local functions called at load time, require().
# Callbacks (hl.on, a function handed to hl.bind) are never run.

class _Unknown:
    def __repr__(self):
        return "?"


UNKNOWN = _Unknown()


class LuaTable:
    def __init__(self):
        self.hash, self.arr = {}, []

    def get(self, k):
        if isinstance(k, (int, float)) and not isinstance(k, bool) and k == int(k) and 1 <= k <= len(self.arr):
            return self.arr[int(k) - 1]
        return self.hash.get(k)


class LuaFunc:
    def __init__(self, name, params, chunk, start, end, env):
        self.name, self.params, self.chunk = name, params, chunk
        self.start, self.end, self.env = start, end, env


class Dsp:
    """an hl.dsp.* dispatcher value, kept symbolic"""

    def __init__(self, path, args):
        self.path, self.args = path, args


class NS:
    """a namespace path like hl.dsp.window, or os / string / math"""

    def __init__(self, path):
        self.path = path


class Env:
    def __init__(self, parent=None):
        self.vars, self.parent = {}, parent

    def lookup(self, name):
        e = self
        while e:
            if name in e.vars:
                return e.vars[name]
            e = e.parent
        return BUILTINS.get(name, UNKNOWN)

    def assign(self, name, val):
        e = self
        while e:
            if name in e.vars:
                e.vars[name] = val
                return
            if e.parent is None:
                e.vars[name] = val
                return
            e = e.parent


BUILTINS = {
    "hl": NS(("hl",)), "os": NS(("os",)), "string": NS(("string",)), "math": NS(("math",)),
    "ipairs": NS(("ipairs",)), "pairs": NS(("pairs",)), "tostring": NS(("tostring",)),
    "tonumber": NS(("tonumber",)), "require": NS(("require",)), "dofile": NS(("dofile",)),
    "nil": None,
}

LUA_TOKEN = re.compile(r"""
    (?P<ws>[ \t\r\f\v]+) | (?P<nl>\n)
  | (?P<lcomment>--\[(?P<leq>=*)\[)
  | (?P<comment>--[^\n]*)
  | (?P<lstr>\[(?P<seq>=*)\[)
  | (?P<num>0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<str>"|')
  | (?P<op>\.\.\.|\.\.|==|~=|<=|>=|//|::|<<|>>|[-+*/%^\#&~|<>=(){}\[\];:,.])
""", re.X)

KEYWORDS = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "goto",
            "if", "in", "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"}

BINARY = {"or": (1, 1), "and": (2, 2), "<": (3, 3), ">": (3, 3), "<=": (3, 3), ">=": (3, 3),
          "~=": (3, 3), "==": (3, 3), "|": (4, 4), "~": (5, 5), "&": (6, 6), "<<": (7, 7),
          ">>": (7, 7), "..": (9, 8), "+": (10, 10), "-": (10, 10), "*": (11, 11), "/": (11, 11),
          "//": (11, 11), "%": (11, 11), "^": (14, 13)}


class LuaError(Exception):
    def __init__(self, msg, line=None):
        super().__init__(msg)
        self.line = line


class _Return(Exception):
    def __init__(self, vals):
        self.vals = vals


class _Break(Exception):
    pass


def _lua_string(text, i, q):
    out = []
    esc = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
           "\\": "\\", '"': '"', "'": "'", "\n": "\n"}
    while i < len(text):
        c = text[i]
        if c == q:
            return "".join(out), i + 1
        if c == "\n":
            break
        if c == "\\":
            n = text[i + 1:i + 2]
            if n in esc:
                out.append(esc[n])
                i += 2
            elif n == "x":
                out.append(chr(int(text[i + 2:i + 4], 16)))
                i += 4
            elif n == "z":
                i += 2
                while i < len(text) and text[i].isspace():
                    i += 1
            elif n.isdigit():
                m = re.match(r"\d{1,3}", text[i + 1:])
                out.append(chr(int(m.group())))
                i += 1 + len(m.group())
            else:
                out.append(n)
                i += 2
            continue
        out.append(c)
        i += 1
    raise LuaError("unfinished string")


class Chunk:
    """one tokenized lua file plus its comments"""

    def __init__(self, text, path=None):
        self.text, self.path = text, path
        self.toks = []           # (kind, value, line, start, end)
        self.comments = {}       # line -> trailing/whole comment text
        self.code_lines = set()
        self.headers = []        # (line, category)
        self._lex()

    def _lex(self):
        t, i, line = self.text, 0, 1
        while i < len(t):
            m = LUA_TOKEN.match(t, i)
            if not m:
                raise LuaError("bad character %r at line %d" % (t[i], line), line)
            kind = m.lastgroup
            if kind in ("leq", "seq"):
                kind = "lcomment" if m.group("lcomment") else "lstr"
            if kind == "ws":
                i = m.end()
            elif kind == "nl":
                line += 1
                i = m.end()
            elif kind == "comment":
                self.comments[line] = m.group()[2:].strip()
                if line not in self.code_lines:
                    h = header_from_comment(m.group(), "--")
                    if h is not None:
                        self.headers.append((line, h))
                i = m.end()
            elif kind in ("lcomment", "lstr"):
                eq = m.group("leq") if kind == "lcomment" else m.group("seq")
                close = "]" + eq + "]"
                j = t.find(close, m.end())
                if j < 0:
                    raise LuaError("unfinished long bracket at line %d" % line, line)
                body = t[m.end():j]
                if kind == "lstr":
                    self.toks.append(("str", body[1:] if body.startswith("\n") else body, line, i, j + len(close)))
                    self.code_lines.add(line)
                line += body.count("\n")
                i = j + len(close)
            elif kind == "str":
                try:
                    s, j = _lua_string(t, m.end(), m.group())
                except (LuaError, ValueError):
                    raise LuaError("unfinished string at line %d" % line, line)
                self.toks.append(("str", s, line, i, j))
                self.code_lines.add(line)
                i = j
            else:
                v = m.group()
                if kind == "num":
                    v = int(v, 16) if v[:2].lower() == "0x" else (float(v) if re.search(r"[.eE]", v) else int(v))
                elif kind == "name" and v in KEYWORDS:
                    kind = "kw"
                self.toks.append((kind, v, line, i, m.end()))
                self.code_lines.add(line)
                i = m.end()
        self.toks.append(("eof", None, line, len(t), len(t)))
        self.header_lines = [h[0] for h in self.headers]

    def category_at(self, line):
        k = bisect.bisect_right(self.header_lines, line) - 1
        return self.headers[k][1] if k >= 0 else "General"

    def trailing_comment(self, line):
        # only a comment that shares its line with code labels a bind
        if line in self.comments and line in self.code_lines:
            return self.comments[line]
        return ""


def lua_tostr(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, float):
        return str(int(v)) if v == int(v) else "%.14g" % v
    if v is None:
        return "nil"
    return str(v)


def _truthy(v):
    return v is not None and v is not False


class LuaInterp:
    def __init__(self, base_dir):
        self.base = Path(base_dir)
        self.binds = []
        self.files = []
        self.seen_binds = set()   # (chunk id, token index) of every hl.bind evaluated
        self.chunks = []
        self.submap = None
        self.depth = 0
        self.notes = []
        # (caller chunk, call line, callee chunk, line its body starts after) of each local
        # function call being evaluated, outermost first: a bind made by a helper takes
        # its section from where the helper was called (section_line)
        self.call_sites = []

    # -- token helpers --
    def peek(self, k=0):
        return self.c.toks[self.pos + k]

    def at(self, kind, val=None, k=0):
        t = self.peek(k)
        return t[0] == kind and (val is None or t[1] == val)

    def at_op(self, val):
        return self.at("op", val)

    def at_kw(self, val):
        return self.at("kw", val)

    def next(self):
        t = self.c.toks[self.pos]
        self.pos += 1
        return t

    def expect(self, kind, val=None):
        t = self.next()
        if t[0] != kind or (val is not None and t[1] != val):
            raise LuaError("line %d: expected %s, got %r" % (t[2], val or kind, t[1]))
        return t

    def block_end(self, i):
        """index of the token closing the block opened just before i"""
        toks, depth = self.c.toks, 1
        while toks[i][0] != "eof":
            k, v = toks[i][0], toks[i][1]
            if k == "kw":
                if v in ("function", "do", "if", "repeat"):
                    depth += 1
                elif v in ("end", "until"):
                    depth -= 1
                    if depth == 0:
                        return i
            i += 1
        raise LuaError("unclosed block")

    # -- running --
    def run_chunk(self, chunk, env=None):
        if env is None:
            self.root = env = Env()
        self.chunks.append(chunk)
        saved = getattr(self, "c", None), getattr(self, "pos", 0)
        self.c, self.pos = chunk, 0
        try:
            self.block(len(chunk.toks) - 1, env)
        except _Return as r:
            return r.vals[0] if r.vals else None
        finally:
            self.c, self.pos = saved
        return None

    def block(self, end, env):
        while self.pos < end:
            self.statement(env)

    def statement(self, env):
        t = self.peek()
        k, v = t[0], t[1]
        if k == "op" and v == ";":
            self.next()
        elif k == "op" and v == "::":
            self.pos += 3
        elif k == "kw" and v == "local":
            self.next()
            if self.at_kw("function"):
                self.next()
                name = self.expect("name")[1]
                env.vars[name] = None
                env.vars[name] = self.funcbody(env, name)
            else:
                names = [self.expect("name")[1]]
                self._skip_attrib()
                while self.at_op(","):
                    self.next()
                    names.append(self.expect("name")[1])
                    self._skip_attrib()
                vals = []
                if self.at_op("="):
                    self.next()
                    vals = self.exprlist(env)
                for i, n in enumerate(names):
                    env.vars[n] = vals[i] if i < len(vals) else None
        elif k == "kw" and v == "function":
            self.next()
            parts = [self.expect("name")[1]]
            while self.at_op(".") or self.at_op(":"):
                self.next()
                parts.append(self.expect("name")[1])
            f = self.funcbody(env, parts[-1])
            if len(parts) == 1:
                env.assign(parts[0], f)
        elif k == "kw" and v == "for":
            self.for_stat(env)
        elif k == "kw" and v == "if":
            self.if_stat(env)
        elif k == "kw" and v == "do":
            self.next()
            end = self.block_end(self.pos)
            self.block(end, Env(env))
            self.pos = end + 1
        elif k == "kw" and v in ("while", "repeat"):
            # condition-driven loops can't be evaluated statically
            self.next()
            if v == "while":
                while not self.at_kw("do"):
                    self.next()
                self.next()
                self.pos = self.block_end(self.pos) + 1
            else:
                self.pos = self.block_end(self.pos) + 1
                self.expr(env)
        elif k == "kw" and v == "return":
            self.next()
            vals = []
            if not (self.at_kw("end") or self.at("eof") or self.at_kw("else")
                    or self.at_kw("elseif") or self.at_kw("until") or self.at_op(";")):
                vals = self.exprlist(env)
            raise _Return(vals)
        elif k == "kw" and v == "break":
            self.next()
            raise _Break()
        elif k == "kw" and v == "goto":
            self.pos += 2
        else:
            self.exprstat(env)

    def _skip_attrib(self):
        if self.at_op("<"):
            self.pos += 3

    def exprstat(self, env):
        target = self.suffixedexp(env, want_ref=True)
        if self.at_op("=") or self.at_op(","):
            targets = [target]
            while self.at_op(","):
                self.next()
                targets.append(self.suffixedexp(env, want_ref=True))
            self.expect("op", "=")
            vals = self.exprlist(env)
            for i, tg in enumerate(targets):
                val = vals[i] if i < len(vals) else None
                if tg[0] == "name":
                    env.assign(tg[1], val)
                elif tg[0] == "index" and isinstance(tg[1], LuaTable):
                    tg[1].hash[tg[2]] = val

    def for_stat(self, env):
        self.next()
        n1 = self.expect("name")[1]
        if self.at_op("="):
            self.next()
            a = self.expr(env)
            self.expect("op", ",")
            b = self.expr(env)
            step = 1
            if self.at_op(","):
                self.next()
                step = self.expr(env)
            self.expect("kw", "do")
            start = self.pos
            end = self.block_end(start)
            seq = []
            if all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in (a, b, step)) and step:
                x = a
                while (x <= b if step > 0 else x >= b) and len(seq) < 1000:
                    seq.append([x])
                    x += step
            else:
                self.note("line %d: for loop with unknown bounds skipped" % self.c.toks[start][2])
            names = [n1]
        else:
            names = [n1]
            while self.at_op(","):
                self.next()
                names.append(self.expect("name")[1])
            self.expect("kw", "in")
            it = self.exprlist(env)
            self.expect("kw", "do")
            start = self.pos
            end = self.block_end(start)
            seq = it[0] if it and isinstance(it[0], list) else []
            if not (it and isinstance(it[0], list)):
                self.note("line %d: generic for over an unknown iterator skipped" % self.c.toks[start][2])
        try:
            for vals in seq:
                e = Env(env)
                for i, n in enumerate(names):
                    e.vars[n] = vals[i] if i < len(vals) else None
                self.pos = start
                self.block(end, e)
        except _Break:
            pass
        self.pos = end + 1

    def if_stat(self, env):
        # split into (cond_start, body_start, body_end) arms, then run the first known-true arm
        self.next()
        arms, toks = [], self.c.toks
        while True:
            cond_pos = self.pos
            self.expr(Env(env), dry=True)
            self.expect("kw", "then")
            body = self.pos
            i, depth = body, 0
            while True:
                kk, vv = toks[i][0], toks[i][1]
                if kk == "eof":
                    raise LuaError("unclosed if")
                if kk == "kw" and vv in ("function", "do", "if", "repeat"):
                    depth += 1
                elif kk == "kw" and vv in ("end", "until") and depth:
                    depth -= 1
                elif depth == 0 and kk == "kw" and vv in ("elseif", "else", "end"):
                    break
                i += 1
            arms.append((cond_pos, body, i))
            self.pos = i
            if toks[i][1] == "elseif":
                self.next()
                continue
            if toks[i][1] == "else":
                self.next()
                body = self.pos
                end = self.block_end(body)
                arms.append((None, body, end))
                final = end
            else:
                final = i
            break
        for cond_pos, body, end in arms:
            if cond_pos is None:
                cv = True
            else:
                self.pos = cond_pos
                cv = self.expr(env)
            if cv is UNKNOWN:
                self.note("line %d: if with an unknown condition skipped" % toks[body][2])
                break
            if _truthy(cv):
                self.pos = body
                self.block(end, Env(env))
                break
        self.pos = final + 1

    def note(self, msg):
        if msg not in self.notes:
            self.notes.append(msg)

    def funcbody(self, env, name):
        self.expect("op", "(")
        params = []
        while not self.at_op(")"):
            t = self.next()
            if t[0] == "name":
                params.append(t[1])
        self.next()
        start = self.pos
        end = self.block_end(start)
        self.pos = end + 1
        return LuaFunc(name, params, self.c, start, end, env)

    # -- expressions --
    def exprlist(self, env):
        vals = [self.expr(env)]
        while self.at_op(","):
            self.next()
            vals.append(self.expr(env))
        return vals

    def expr(self, env, limit=0, dry=False):
        if dry:
            # parse only: used to find the end of an if condition without side effects
            saved = self.binds, self.seen_binds
            self.binds, self.seen_binds = [], set(self.seen_binds)
            try:
                return self.expr(env, limit)
            finally:
                self.binds, self.seen_binds = saved
        t = self.peek()
        if (t[0] == "kw" and t[1] == "not") or (t[0] == "op" and t[1] in ("-", "#", "~")):
            self.next()
            v = self.unary(t[1], self.expr(env, 12))
        else:
            v = self.simpleexp(env)
        while True:
            t = self.peek()
            op = t[1] if t[0] in ("op", "kw") else None
            if op not in BINARY or BINARY[op][0] <= limit:
                return v
            self.next()
            v = self.binop(op, v, self.expr(env, BINARY[op][1]))

    def unary(self, op, v):
        if op == "not":
            return UNKNOWN if v is UNKNOWN else not _truthy(v)
        if op == "-" and isinstance(v, (int, float)) and not isinstance(v, bool):
            return -v
        if op == "#":
            if isinstance(v, str):
                return len(v)
            if isinstance(v, LuaTable):
                return len(v.arr)
        return UNKNOWN

    def binop(self, op, a, b):
        if op == "and":
            return UNKNOWN if a is UNKNOWN else (b if _truthy(a) else a)
        if op == "or":
            return UNKNOWN if a is UNKNOWN else (a if _truthy(a) else b)
        if a is UNKNOWN or b is UNKNOWN:
            return UNKNOWN
        if op == "..":
            ok = lambda x: isinstance(x, (str, int, float)) and not isinstance(x, bool)
            return lua_tostr(a) + lua_tostr(b) if ok(a) and ok(b) else UNKNOWN
        if op in ("==", "~="):
            return (a == b) == (op == "==")
        num = all(isinstance(x, (int, float)) and not isinstance(x, bool) for x in (a, b))
        try:
            if op in ("<", ">", "<=", ">=") and (num or (isinstance(a, str) and isinstance(b, str))):
                return {"<": a < b, ">": a > b, "<=": a <= b, ">=": a >= b}[op]
            if num:
                if op == "+":
                    return a + b
                if op == "-":
                    return a - b
                if op == "*":
                    return a * b
                if op == "/":
                    return a / b
                if op == "//":
                    return a // b
                if op == "%":
                    return a % b
                if op == "^":
                    return float(a) ** b
        except (ZeroDivisionError, OverflowError):
            pass
        return UNKNOWN

    def simpleexp(self, env):
        t = self.peek()
        if t[0] in ("num", "str"):
            self.next()
            return t[1]
        if t[0] == "kw":
            if t[1] == "nil":
                self.next()
                return None
            if t[1] in ("true", "false"):
                self.next()
                return t[1] == "true"
            if t[1] == "function":
                self.next()
                return self.funcbody(env, None)
        if t[0] == "op" and t[1] == "...":
            self.next()
            return UNKNOWN
        if t[0] == "op" and t[1] == "{":
            return self.table(env)
        return self.suffixedexp(env)

    def table(self, env):
        self.expect("op", "{")
        tbl = LuaTable()
        while not self.at_op("}"):
            if self.at_op("["):
                self.next()
                k = self.expr(env)
                self.expect("op", "]")
                self.expect("op", "=")
                tbl.hash[k] = self.expr(env)
            elif self.at("name") and self.at("op", "=", 1):
                k = self.next()[1]
                self.next()
                tbl.hash[k] = self.expr(env)
            else:
                tbl.arr.append(self.expr(env))
            if self.at_op(",") or self.at_op(";"):
                self.next()
        self.next()
        return tbl

    def suffixedexp(self, env, want_ref=False):
        t = self.next()
        ref = None
        if t[0] == "name":
            v = env.lookup(t[1])
            ref = ("name", t[1])
        elif t[0] == "op" and t[1] == "(":
            v = self.expr(env)
            self.expect("op", ")")
        else:
            raise LuaError("line %d: unexpected %r" % (t[2], t[1]))
        while True:
            if self.at_op("."):
                self.next()
                name = self.expect("name")[1]
                ref = ("index", v, name)
                v = self.index(v, name)
            elif self.at_op("["):
                self.next()
                k = self.expr(env)
                self.expect("op", "]")
                ref = ("index", v, k)
                v = self.index(v, k)
            elif self.at_op(":"):
                self.next()
                self.expect("name")
                self.callargs(env)
                v, ref = UNKNOWN, None
            elif self.at_op("(") or self.at("str") or self.at_op("{"):
                call_tok = self.pos
                args, spans = self.callargs(env)
                v = self.call(v, args, spans, call_tok, env)
                ref = None
            else:
                break
        return ref if want_ref else v

    def index(self, v, k):
        if isinstance(v, LuaTable):
            return v.get(k)
        if isinstance(v, NS) and isinstance(k, str):
            return NS(v.path + (k,))
        return UNKNOWN

    def callargs(self, env):
        """returns (values, [(start_char, end_char)] per arg)"""
        if self.at("str"):
            t = self.next()
            return [t[1]], [(t[3], t[4])]
        if self.at_op("{"):
            s = self.peek()[3]
            v = self.table(env)
            return [v], [(s, self.c.toks[self.pos - 1][4])]
        self.expect("op", "(")
        vals, spans = [], []
        while not self.at_op(")"):
            s = self.peek()[3]
            vals.append(self.expr(env))
            spans.append((s, self.c.toks[self.pos - 1][4]))
            if self.at_op(","):
                self.next()
        self.next()
        return vals, spans

    # -- calls --
    def call(self, f, args, spans, call_tok, env):
        a0 = args[0] if args else None
        if isinstance(f, LuaFunc):
            self.call_sites.append((self.c, self.c.toks[call_tok][2], f.chunk, f.chunk.toks[f.start - 1][2]))
            try:
                return self.call_func(f, args)
            finally:
                self.call_sites.pop()
        if not isinstance(f, NS):
            return UNKNOWN
        p = f.path
        if p == ("hl", "bind"):
            self.record_bind(args, spans, call_tok)
            return UNKNOWN
        if p == ("hl", "unbind") and isinstance(a0, str):
            gone = self.split_keys(a0)
            self.binds = [b for b in self.binds if (b["mods"], b["key"]) != gone]
            return None
        if p == ("hl", "define_submap") and isinstance(a0, str):
            fn = next((x for x in args[1:] if isinstance(x, LuaFunc)), None)
            if fn:
                prev, self.submap = self.submap, a0
                try:
                    self.call_func(fn, [])
                finally:
                    self.submap = prev
            return None
        if p[:2] == ("hl", "dsp") and len(p) > 2:
            return Dsp(p[2:], args)
        if p == ("os", "getenv") and isinstance(a0, str):
            # keep HOME as ~ so labels and copied lines stay short
            return "~" if a0 == "HOME" else os.environ.get(a0)
        if p == ("tostring",):
            return lua_tostr(a0) if a0 is not UNKNOWN else UNKNOWN
        if p == ("tonumber",) and isinstance(a0, str):
            try:
                return int(a0)
            except ValueError:
                try:
                    return float(a0)
                except ValueError:
                    return None
        if p == ("ipairs",) and isinstance(a0, LuaTable):
            return [[i + 1, x] for i, x in enumerate(a0.arr)]
        if p == ("pairs",) and isinstance(a0, LuaTable):
            return [[i + 1, x] for i, x in enumerate(a0.arr)] + [[k, x] for k, x in a0.hash.items()]
        if p in (("require",), ("dofile",)) and isinstance(a0, str):
            return self.include(a0, p[0] == "require")
        if p == ("string", "format") and isinstance(a0, str):
            try:
                return a0 % tuple(lua_tostr(x) if isinstance(x, bool) else x for x in args[1:])
            except (TypeError, ValueError):
                return UNKNOWN
        return UNKNOWN

    def call_func(self, f, args):
        if self.depth > 40:
            return UNKNOWN
        e = Env(f.env)
        for i, n in enumerate(f.params):
            e.vars[n] = args[i] if i < len(args) else None
        saved = self.c, self.pos
        self.c, self.pos = f.chunk, f.start
        self.depth += 1
        ret = None
        try:
            self.block(f.end, e)
        except _Return as r:
            ret = r.vals[0] if r.vals else None
        except _Break:
            pass
        finally:
            self.depth -= 1
            self.c, self.pos = saved
        if isinstance(ret, LuaFunc) and ret.name is None:
            # bump_opacity(0.05) hands back a closure; name it after the call
            arg = " ".join(lua_tostr(x) for x in args if isinstance(x, (str, int, float)))
            ret = LuaFunc(((f.name or "") + " " + arg).strip(), ret.params, ret.chunk, ret.start, ret.end, ret.env)
        return ret

    def include(self, name, is_require):
        cands = []
        if is_require:
            rel = name.replace(".", "/")
            cands = [self.base / (rel + ".lua"), self.base / rel / "init.lua"]
        else:
            p = Path(os.path.expanduser(name))
            cands = [p if p.is_absolute() else self.base / p]
        for c in cands:
            if c.exists():
                if c in self.files:
                    return UNKNOWN
                saved_root = self.root
                try:
                    return self.run_chunk(Chunk(c.read_text(errors="replace"), c), Env(self.root))
                finally:
                    self.root = saved_root
                    self.files.append(c)
        self.note("could not find %s(%r)" % ("require" if is_require else "dofile", name))
        return UNKNOWN

    # -- binds --
    @staticmethod
    def split_keys(keys):
        parts = [p.strip() for p in keys.split("+")]
        if len(parts) > 1 and parts[-1] == "" and parts[-2] == "":
            parts = parts[:-2] + ["plus"]  # "SUPER + +"
        return norm_mods(" ".join(parts[:-1])), norm_key(parts[-1])

    def section_line(self, line):
        """the line whose section header a bind at line falls under: from the innermost
        call outwards, a function with no header of its own inside it (a helper) defers
        to the line that called it, in the same file"""
        ln = line
        for caller, call_line, callee, start in reversed(self.call_sites):
            if callee is not self.c or caller is not self.c:
                break
            k = bisect.bisect_right(self.c.header_lines, ln) - 1
            if k >= 0 and self.c.header_lines[k] >= start:
                break  # the function has its own section here
            ln = call_line
        return ln

    def record_bind(self, args, spans, call_tok):
        self.seen_binds.add((id(self.c), call_tok - 3))
        line = self.c.toks[call_tok][2]
        keys = args[0] if args else None
        if not isinstance(keys, str):
            self.note("line %d: hl.bind with a key string that isn't static" % line)
            return
        handler = args[1] if len(args) > 1 else None
        opts = args[2] if len(args) > 2 and isinstance(args[2], LuaTable) else LuaTable()
        if _truthy(opts.hash.get("mouse")) or "mouse:" in keys:
            return
        mods, key = self.split_keys(keys)
        dispatcher, dargs, label = lua_dispatch(handler)
        desc = opts.hash.get("description") or opts.hash.get("desc")
        end_line = self.c.toks[self.pos - 1][2]
        comment = (desc if isinstance(desc, str) else "") or self.c.trailing_comment(end_line) \
            or self.c.trailing_comment(line) or label
        category = "Submap: " + self.submap if self.submap else self.c.category_at(self.section_line(line))
        rest = self.c.text[spans[1][0]:spans[-1][1]] if len(spans) > 1 else ""
        src = "hl.bind(%s%s)" % (json.dumps(keys), (", " + rest) if rest else "")
        b = mk("", key, dispatcher, dargs, comment, category, src)
        b["mods"] = mods
        self.binds.append(b)

    def unseen_binds(self):
        """hl.bind call sites never evaluated (callbacks, unknown branches)"""
        out = []
        for ch in self.chunks:
            t = ch.toks
            for i in range(len(t) - 3):
                if t[i][1] == "hl" and t[i + 1][1] == "." and t[i + 2][1] == "bind" and t[i + 3][1] == "(":
                    if (id(ch), i) not in self.seen_binds:
                        out.append((ch.path, t[i][2]))
        return out


def _dir(v):
    v = lua_tostr(v).lower()
    return {"left": "l", "right": "r", "up": "u", "down": "d"}.get(v, v)


def lua_dispatch(h):
    """handler value -> (dispatcher, args, label) in hyprlang terms where one exists"""
    if isinstance(h, LuaFunc):
        return "lua", h.name or "", ""
    if not isinstance(h, Dsp):
        return "", "", "Lua Function" if h is UNKNOWN else ""
    name = ".".join(h.path)
    a0 = h.args[0] if h.args else None
    t = a0 if isinstance(a0, LuaTable) else LuaTable()
    g = t.hash.get
    s = lambda v: lua_tostr(v) if v is not None and v is not UNKNOWN else ""
    if name in ("exec_cmd", "exec_raw"):
        return "exec", s(a0), ""
    if name == "exit":
        return "exit", "", ""
    if name == "reload_config":
        return "", "", "Reload Config"
    if name == "window.close":
        return "killactive", "", ""
    if name == "window.kill":
        return "", "", "Force Kill Window"
    if name == "window.float":
        act = g("action") or (a0 if isinstance(a0, str) else "toggle")
        return {"on": ("", "", "Float Window"), "off": ("", "", "Tile Window")}.get(act, ("togglefloating", "", ""))
    simple = {"window.pseudo": "pseudo", "window.center": "centerwindow", "window.pin": "pin"}
    if name in simple:
        return simple[name], "", ""
    if name == "window.fullscreen":
        return "fullscreen", "1" if a0 == 1 else "0", ""
    if name == "window.fullscreen_state":
        mode = g("internal")
        if mode == 1:
            return "fullscreen", "1", ""
        if mode == 0:
            return "", "", "Exit Fullscreen"
        return "fullscreen", "0", ""
    if name == "window.cycle_next":
        return "cyclenext", "prev" if _truthy(g("prev")) or a0 == "prev" else "", ""
    if name in ("window.move", "window.swap", "focus"):
        verb = {"window.move": "movewindow", "window.swap": "swapwindow", "focus": "movefocus"}[name]
        if g("direction") is not None:
            return verb, _dir(g("direction")), ""
        if g("workspace") is not None:
            return ("workspace" if name == "focus" else "movetoworkspace"), s(g("workspace")), ""
        if g("monitor") is not None:
            return "", "", ("Focus Monitor " if name == "focus" else "Move to Monitor ") + s(g("monitor"))
        if name == "window.move" and not h.args:
            return "movewindow", "", "Drag Window"
    if name == "window.resize":
        x, y = g("x"), g("y")
        if x is None and y is None:
            return "", "", "Resize Window"
        if _truthy(g("relative")):
            return "resizeactive", "%s %s" % (s(x) or "0", s(y) or "0"), ""
        return "resizeactive", "exact %s %s" % (s(x), s(y)), ""
    if name == "workspace.toggle_special":
        return "togglespecialworkspace", s(a0 if not isinstance(a0, LuaTable) else g("name")), ""
    if name == "layout":
        return "layoutmsg", s(a0), ""
    if name == "global":
        return "global", s(a0), ""
    if name == "submap":
        return "submap", s(a0), ""
    # anything else: name it after the dispatcher path
    arg = s(a0) if isinstance(a0, (str, int, float)) else ""
    return "", "", (title_words(name.replace(".", " ")) + (" " + arg if arg else "")).strip()


def parse_hyprland_lua(text, path=None, files=None, notes=None):
    base = Path(path).parent if path else Path.cwd()
    it = LuaInterp(base)
    try:
        try:
            chunk = Chunk(text, Path(path) if path else None)
        except LuaError as e:
            if not e.line:
                raise
            # read up to the broken line rather than nothing at all
            it.note("stopped early: %s" % e)
            chunk = Chunk("\n".join(text.splitlines()[:e.line - 1]), Path(path) if path else None)
        it.run_chunk(chunk)
    except (LuaError, ValueError, IndexError, RecursionError) as e:
        # a file it can't follow keeps whatever binds came before the trouble
        it.note("stopped early: %s" % e)
    if files is not None:
        files.extend(f for f in it.files if f not in files)
    if notes is not None:
        notes.extend(it.notes)
        for p, line in it.unseen_binds():
            notes.append("%s:%d: hl.bind not evaluated (callback, or a branch not taken)"
                         % (p.name if p else "<lua>", line))
    return it.binds


# -- Sway (i3 grammar) --
SWAY_LABELS = {
    "kill": "Close window", "reload": "Reload sway", "exit": "Exit sway",
    "floating toggle": "Toggle floating", "fullscreen": "Fullscreen",
    "fullscreen toggle": "Fullscreen", "layout toggle split": "Toggle split",
    "splith": "Split horizontal", "splitv": "Split vertical",
    "focus left": "Focus left", "focus right": "Focus right",
    "focus up": "Focus up", "focus down": "Focus down",
    "move left": "Move left", "move right": "Move right",
    "move up": "Move up", "move down": "Move down",
    "move scratchpad": "Move to scratchpad", "scratchpad show": "Show scratchpad",
    "layout stacking": "Layout stacking", "layout tabbed": "Layout tabbed",
    "focus parent": "Focus parent", "focus mode_toggle": "Toggle focus mode",
}


def _sway_action(cmd):
    """sway command -> (dispatcher, args, label)"""
    cmd = re.sub(r"\s+", " ", cmd.strip())
    if not cmd:
        return "", "", ""
    verb = cmd.split(" ", 1)[0]
    if verb == "exec":
        args = re.sub(r"^--no-startup-id\s+", "", cmd[len("exec"):].strip())
        return "exec", args, ""
    if cmd in SWAY_LABELS:
        return "", "", SWAY_LABELS[cmd]
    m = re.match(r"workspace (?:number )?(.+)", cmd)
    if m:
        return "", "", "Workspace " + m.group(1)
    m = re.match(r"move (?:container )?to workspace (?:number )?(.+)", cmd)
    if m:
        return "", "", "Move %s WS %s" % (ARROW, m.group(1))
    m = re.match(r"resize (grow|shrink) (width|height)", cmd)
    if m:
        return "", "", m.group(1).capitalize() + " " + m.group(2)
    m = re.match(r'mode "?([^"]+)"?$', cmd)
    if m:
        return "", "", "Leave mode" if m.group(1) == "default" else "Mode: " + m.group(1)
    return "", "", cmd


def _sway_lines(text):
    # backslash-newline continues a line
    return re.sub(r"\\\n\s*", " ", text).splitlines()


def parse_sway(text, path=None, files=None):
    st = {"vars": {}, "binds": [], "category": "General"}
    _sway_walk(text, Path(path).parent if path else Path.cwd(), st, files, 0)
    return st["binds"]


def _sway_walk(text, base, st, files, depth):
    variables = st["vars"]
    lines = _sway_lines(text)
    for raw in lines:
        m = re.match(r"^\s*set\s+\$(\w+)\s+(.+)", raw)
        if m:
            variables[m.group(1)] = m.group(2).strip()

    def resolve(s):
        for k in sorted(variables, key=len, reverse=True):
            s = s.replace("$" + k, variables[k])
        return s

    modes = []           # open `mode "x" {` blocks
    block = None         # flags of an open `bindsym {` block
    for raw in lines:
        line = raw.strip()
        if line.startswith("#"):
            h = header_from_comment(raw, "#")
            if h is not None and not modes:
                st["category"] = h
            continue
        if not line:
            continue
        if line == "}":
            if block is not None:
                block = None
            elif modes:
                modes.pop()
            continue
        m = re.match(r'^mode\s+(?:--pango_markup\s+)?"?([^"{]+?)"?\s*\{$', line)
        if m:
            modes.append(resolve(m.group(1)).strip())
            continue
        m = re.match(r"^include\s+(.+)$", line)
        if m and depth < 10:
            for f in _expand_path(resolve(m.group(1)), base):
                if files is not None:
                    files.append(Path(f))
                cat = st["category"]
                try:
                    _sway_walk(Path(f).read_text(errors="replace"), Path(f).parent, st, files, depth + 1)
                except OSError:
                    pass
                st["category"] = cat
            continue
        if block is not None:
            rest = line
        elif line.startswith("bindsym"):
            rest = line[len("bindsym"):].strip()
            while True:
                m = re.match(r"^(--[\w-]+(=\S+)?)\s+", rest)
                if not m:
                    break
                rest = rest[m.end():]
            if rest == "{":
                block = True
                continue
        else:
            continue
        pieces = rest.split(None, 1)
        if len(pieces) < 2:
            continue
        combo, cmd = pieces
        combo = resolve(combo)
        *mods_parts, key = combo.split("+")
        if key.lower().startswith("button"):
            continue
        dispatcher, args, label = _sway_action(resolve(cmd))
        category = "Mode: " + modes[-1] if modes else st["category"]
        st["binds"].append(mk("+".join(mods_parts), key, dispatcher, args, label, category,
                              ("bindsym " + line) if block else line))


# -- Niri (KDL) --
NIRI_LABELS = {
    "close-window": "Close window", "quit": "Exit niri",
    "maximize-column": "Maximize column", "center-column": "Center column",
    "fullscreen-window": "Fullscreen",
    "focus-column-left": "Focus left", "focus-column-right": "Focus right",
    "focus-window-up": "Focus up", "focus-window-down": "Focus down",
    "focus-window-or-workspace-up": "Focus up",
    "focus-window-or-workspace-down": "Focus down",
    "move-column-left": "Move left", "move-column-right": "Move right",
    "move-window-up": "Move up", "move-window-down": "Move down",
    "toggle-window-floating": "Toggle floating",
    "switch-focus-between-floating-and-tiling": "Toggle floating",
    "screenshot": "Screenshot", "screenshot-screen": "Screenshot screen",
    "screenshot-window": "Screenshot window",
    "toggle-overview": "Overview", "show-hotkey-overlay": "Hotkey overlay",
}
KDL_STR = r'"((?:[^"\\]|\\.)*)"'


def _kdl_unquote(s):
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), s)


def _niri_action(body):
    """niri action node -> (dispatcher, args, label)"""
    body = body.strip()
    if not body:
        return "", "", ""
    parts = body.split(None, 1)
    verb = parts[0]
    rest = parts[1] if len(parts) > 1 else ""
    if verb in ("spawn", "spawn-sh"):
        toks = [_kdl_unquote(x) for x in re.findall(KDL_STR, rest)]
        if len(toks) >= 3 and toks[0] in ("sh", "bash") and toks[1] == "-c":
            toks = toks[2:]
        return "exec", " ".join(toks) if toks else rest.strip(), ""
    if verb in NIRI_LABELS:
        return "", "", NIRI_LABELS[verb]
    arg = rest.strip().strip('"')
    if verb == "focus-workspace":
        return "", "", "Workspace " + arg
    if verb == "move-column-to-workspace":
        return "", "", "Move %s WS %s" % (ARROW, arg)
    return "", "", (verb.replace("-", " ").capitalize() + (" " + arg if arg else "")).strip()


def _strip_kdl_comment(line):
    out, q, i = [], False, 0
    while i < len(line):
        c = line[i]
        if c == "\\" and q:
            out.append(line[i:i + 2])
            i += 2
            continue
        if c == '"':
            q = not q
        if not q and line.startswith("//", i):
            break
        out.append(c)
        i += 1
    return "".join(out)


def parse_niri(text, path=None, files=None):
    binds, category, in_binds = [], "General", False
    node, depth = "", 0
    lines = text.splitlines()
    for raw in lines:
        line = raw.strip()
        if not in_binds:
            if re.match(r"^binds\s*\{", line):
                in_binds = True
            continue
        if not node:
            h = header_from_comment(raw, "//")
            if h is not None:
                category = h
                continue
        code = _strip_kdl_comment(line).strip()
        if not code:
            continue
        if not node and code.startswith("}"):
            break
        # a node can span lines (Mod+X {\n action;\n}); collect until braces balance
        node = (node + " " + code).strip()
        depth += code.count("{") - code.count("}")
        if depth > 0:
            continue
        depth, whole, node = 0, node, ""
        if whole.startswith("/-") or "{" not in whole:
            continue  # slashdash comments out the whole node
        head, inner = whole.split("{", 1)
        inner = inner[:inner.rfind("}")] if "}" in inner else inner
        combo = head.split(None, 1)[0]
        title = re.search(r'hotkey-overlay-title=' + KDL_STR, head)
        first = [a.strip() for a in re.split(r';(?=(?:[^"]*"[^"]*")*[^"]*$)', inner) if a.strip() and not a.strip().startswith("/-")]
        dispatcher, args, label = _niri_action(first[0] if first else "")
        if title:
            label = _kdl_unquote(title.group(1))
        *mods_parts, key = combo.split("+")
        binds.append(mk("+".join(mods_parts), key, dispatcher, args, label, category, whole))
    return binds


PARSERS = {"hyprland": parse_hyprland, "sway": parse_sway, "niri": parse_niri}


def parse_config(compositor, path, files=None, notes=None):
    """read + parse one config; picks the lua parser for .lua files"""
    path = Path(path)
    text = path.read_text(errors="replace")
    if files is not None:
        files.append(path)
    if compositor == "hyprland" and path.suffix == ".lua":
        binds = parse_hyprland_lua(text, path, files, notes)
    else:
        binds = PARSERS[compositor](text, path, files)
    out = []
    for b in binds:
        if b["key"]:
            b["desc"] = humanize(b)
            out.append(b)
    return out


# -- palette / detection / io --
def load_palette(path):
    colors = dict(FALLBACK)
    if path and path.exists():
        txt = path.read_text()

        def find(key):
            m = re.search(r'"%s"\s*:\s*"([^"]+)"' % re.escape(key), txt)
            return m.group(1) if m else None

        for i in range(16):
            v = find("color%d" % i)
            if v:
                colors["c%d" % i] = v
        for src, dst in (("background", "bg"), ("foreground", "fg")):
            v = find(src)
            if v:
                colors[dst] = v
    return colors


def first_existing(paths):
    for p in paths:
        if p.exists():
            return p
    return None


def detect_compositor():
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return "hyprland"
    if os.environ.get("SWAYSOCK"):
        return "sway"
    if os.environ.get("NIRI_SOCKET"):
        return "niri"
    for name, paths in CONFIG_PATHS.items():
        if first_existing(paths):
            return name
    return "hyprland"


MOD_LABELS = {"SUPER": "Super", "SHIFT": "Shift", "CTRL": "Ctrl", "ALT": "Alt"}


def combo_label(b):
    order = ["SUPER", "CTRL", "ALT", "SHIFT"]
    mods = [MOD_LABELS[m] for m in order if m in b["mods"].split("+")]
    key = b["key"]
    if len(key) == 1 or re.fullmatch(r"f\d+", key):
        key = key.upper()
    elif key.startswith("xf86"):
        key = "XF86" + key[4:]
    else:
        key = key.capitalize()
    return "+".join(mods + [key])


def build_html(bindings, colors, subtitle, footer, user_css="", meta=""):
    color_css = COLOR_TEMPLATE.format(**colors)
    # '</' inside a command would close the script tag early
    raw = "const RAW_BINDINGS = " + json.dumps(bindings, ensure_ascii=True).replace("</", "<\\/") + ";"
    main = MAIN.replace(
        "Corsair K100 &mdash; auto-generated from hyprland.conf", subtitle
    ).replace(
        "Super+F1 &middot; Parsed from hyprland.conf", footer
    )
    if user_css.strip():
        # last inside <style> so it wins over the palette and named themes
        main = main.replace(
            "</style>", "\n  /* user theme.css override */\n" + user_css + "\n</style>", 1
        )
    head = HEAD.replace("<meta charset=\"UTF-8\">", "<meta charset=\"UTF-8\">\n" + meta, 1) if meta else HEAD
    return head + color_css + main + raw + "\n" + JS


def open_in_browser(path):
    subprocess.Popen(
        ["xdg-open", "file://%s" % path],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def resolve_colors(theme_arg, palette_arg):
    """--theme NAME > ~/.config/keybind-legend/theme > --palette / wallust > Everforest.
    Returns (colors, files whose mtime should bust the cache)."""
    name = theme_arg
    sources = []
    theme_file = CONFIG_DIR / "theme"
    if not name and theme_file.exists():
        sources.append(theme_file)
        lines = theme_file.read_text().strip().splitlines()
        name = lines[0].strip() if lines else ""
    if name:
        key = name.lower()
        if key not in THEMES:
            sys.exit("keybind-legend: unknown theme %r (have: %s)" % (name, ", ".join(sorted(THEMES))))
        return dict(THEMES[key]), sources
    ppath = palette_arg or first_existing(PALETTE_CANDIDATES)
    if ppath and ppath.exists():
        return load_palette(ppath), sources + [ppath]
    return dict(FALLBACK), sources


def _mtime(p):
    try:
        return p.stat().st_mtime
    except (OSError, AttributeError):
        return 0


META_RE = re.compile(r'<meta name="keybind-legend" content="([^"]*)">')


def cache_fresh(output, key, extra_sources):
    """output is reusable when it was built with the same inputs and nothing it read changed since"""
    try:
        head = output.read_text(errors="replace")[:4096]
    except OSError:
        return False
    m = META_RE.search(head)
    if not m:
        return False
    try:
        info = json.loads(html.unescape(m.group(1)))
    except ValueError:
        return False
    if info.get("key") != key:
        return False
    out_t = _mtime(output)
    files = [Path(f) for f in info.get("files", [])] + list(extra_sources)
    return all(out_t > _mtime(f) for f in files)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Generate an interactive keybind legend.")
    ap.add_argument("--compositor", choices=list(PARSERS), help="force compositor (default: auto-detect)")
    ap.add_argument("--config", type=Path, help="path to the compositor config (.lua or .conf for hyprland)")
    ap.add_argument("--theme", help="built-in palette: " + ", ".join(sorted(THEMES)))
    ap.add_argument("--palette", type=Path, help="path to a wallust-format colors.json")
    ap.add_argument("--output", type=Path, default=DEFAULT_OUTPUT, help="output HTML path")
    ap.add_argument("--no-open", action="store_true", help="generate only, don't launch a browser")
    ap.add_argument("--force", action="store_true", help="regenerate even if the cached page looks current")
    ap.add_argument("--list", action="store_true", help="print the parsed binds as text and exit")
    args = ap.parse_args(argv)

    compositor = args.compositor or detect_compositor()
    conf = args.config or first_existing(CONFIG_PATHS[compositor]) or CONFIG_PATHS[compositor][0]
    conf = conf.expanduser()
    if not conf.exists():
        sys.exit("keybind-legend: no %s config found at %s" % (compositor, conf))

    if args.list:
        notes = []
        binds = parse_config(compositor, conf, notes=notes)
        for b in binds:
            print("%-22s %-28s %s" % (combo_label(b), b["desc"], b["category"]))
        print("%d binds from %s" % (len(binds), conf), file=sys.stderr)
        for n in notes:
            print("note: " + n, file=sys.stderr)
        return

    output = args.output
    output.parent.mkdir(parents=True, exist_ok=True)
    colors, color_sources = resolve_colors(args.theme, args.palette)
    css_file = CONFIG_DIR / "theme.css"
    user_css = css_file.read_text() if css_file.exists() else ""

    # the key covers anything that isn't a file mtime: flags, and this script itself
    me = Path(__file__).resolve()
    key = hashlib.sha1(json.dumps([
        compositor, str(conf.resolve()), args.theme, str(args.palette),
        hashlib.sha1(me.read_bytes()).hexdigest() if me.exists() else "",
    ]).encode()).hexdigest()[:16]
    if not args.force and cache_fresh(output, key, [css_file] + color_sources):
        if not args.no_open:
            open_in_browser(output)
        return

    files = []
    bindings = parse_config(compositor, conf, files=files)
    label = html.escape(conf.name)
    launcher = next((b for b in bindings if "keybind-legend" in b["args"] + b["src"]), None)
    subtitle = "Corsair K100 &mdash; auto-generated from %s" % label
    footer = "Parsed from %s &middot; %s" % (label, compositor)
    if launcher:
        footer = html.escape(combo_label(launcher)) + " &middot; " + footer
    meta = '<meta name="keybind-legend" content="%s">' % html.escape(
        json.dumps({"key": key, "files": [str(f) for f in files]}), quote=True)

    output.write_text(build_html(bindings, colors, subtitle, footer, user_css, meta))
    if not args.no_open:
        open_in_browser(output)


# -- page template: HEAD + palette vars + MAIN + bindings json + JS --
HEAD = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<title>Keybind Legend &mdash; Corsair K100</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  :root {
"""

MAIN = r"""    --u: 42px;
    --gap: 3px;
    --radius-key: 5px;
    --radius-md: 8px;
    --radius-lg: 12px;
    --radius-xl: 16px;
    --shadow-key: 0 1px 0 1px rgba(0,0,0,0.35), 0 2px 6px rgba(0,0,0,0.2);
    --shadow-key-hover: 0 1px 0 1px rgba(0,0,0,0.35), 0 4px 12px rgba(0,0,0,0.3);
    --shadow-key-pressed: 0 0 0 1px rgba(0,0,0,0.35), 0 1px 2px rgba(0,0,0,0.15);
    --transition-fast: 150ms ease;
    --transition-base: 250ms ease;
    --mono: 'JetBrainsMono Nerd Font Mono','JetBrainsMono NFM','JetBrains Mono',monospace;
    --sans: 'Inter',system-ui,-apple-system,sans-serif;
  }

  body { background:var(--bg-deep); color:var(--fg); font-family:var(--sans); min-height:100vh; user-select:none; }

  /* -- Layout -- */
  .container { max-width:1520px; margin:0 auto; padding:24px 24px; }
  .header { display:flex; align-items:center; justify-content:space-between; margin-bottom:16px; }
  .header h1 { font-family:var(--mono); font-size:0.85rem; font-weight:700; letter-spacing:0.14em; color:var(--accent); text-transform:uppercase; }
  .header .subtitle { font-size:0.6rem; color:var(--fg-dim); margin-top:3px; letter-spacing:0.03em; }
  .header-right { display:flex; gap:8px; align-items:center; }

  /* Stats bar */
  .stats-bar { display:flex; gap:14px; align-items:center; font-family:var(--mono); font-size:0.55rem; color:var(--fg-dim); letter-spacing:0.03em; }
  .stats-bar .stat { display:flex; align-items:center; gap:4px; }
  .stats-bar .stat-val { color:var(--accent); font-weight:700; }
  .stats-bar .stat-conflict { color:var(--mod-super-shift); }

  /* View toggle */
  .view-toggle { background:var(--bg); border:1px solid var(--border); border-radius:var(--radius-md); padding:7px 14px; color:var(--fg-dim); font-family:var(--mono); font-size:0.62rem; font-weight:600; cursor:pointer; transition:all var(--transition-fast); letter-spacing:0.04em; }
  .view-toggle:hover { border-color:var(--accent); color:var(--fg); }
  .view-toggle.active { background:var(--accent); color:var(--bg-deep); border-color:var(--accent); }

  /* Search */
  .search-box { position:relative; }
  .search-box input { background:var(--bg); border:1px solid var(--border); border-radius:var(--radius-md); padding:7px 12px 7px 30px; color:var(--fg); font-family:var(--mono); font-size:0.7rem; width:220px; outline:none; transition:all var(--transition-base); }
  .search-box input:focus { border-color:var(--accent); box-shadow:0 0 0 3px color-mix(in srgb,var(--accent) 15%,transparent); }
  .search-box input::placeholder { color:var(--fg-dim); font-family:var(--sans); }
  .search-box::before { content:'\2315'; position:absolute; left:10px; top:50%; transform:translateY(-50%); color:var(--fg-dim); font-size:0.85rem; pointer-events:none; }

  /* Settings */
  .settings-btn { background:var(--bg); border:1px solid var(--border); border-radius:var(--radius-md); width:34px; height:34px; display:flex; align-items:center; justify-content:center; cursor:pointer; color:var(--fg-dim); font-size:0.85rem; transition:all var(--transition-fast); position:relative; }
  .settings-btn:hover { border-color:var(--accent); color:var(--fg); }
  .settings-menu { display:none; position:absolute; top:40px; right:0; background:var(--bg); border:1px solid var(--border); border-radius:var(--radius-lg); padding:12px 16px; min-width:200px; z-index:50; box-shadow:0 8px 24px rgba(0,0,0,0.3); }
  .settings-menu.open { display:block; }
  .settings-menu label { display:flex; align-items:center; justify-content:space-between; gap:12px; font-size:0.7rem; color:var(--fg); padding:6px 0; cursor:pointer; font-family:var(--sans); }
  .settings-menu input[type=checkbox] { accent-color:var(--accent); width:15px; height:15px; }

  /* -- Filters -- */
  .filters { display:flex; flex-direction:column; gap:6px; margin-bottom:14px; }
  .filter-row { display:flex; gap:5px; flex-wrap:wrap; align-items:center; }
  .filter-label { font-family:var(--mono); font-size:0.55rem; font-weight:600; letter-spacing:0.1em; text-transform:uppercase; color:var(--fg-dim); min-width:70px; }
  .chip { display:inline-flex; align-items:center; gap:5px; padding:4px 12px; border-radius:9999px; border:1px solid var(--border); background:transparent; color:var(--fg-dim); font-family:var(--sans); font-size:0.62rem; font-weight:500; cursor:pointer; transition:all var(--transition-fast); white-space:nowrap; }
  .chip:hover { border-color:var(--fg); color:var(--fg); background:color-mix(in srgb,var(--bg-surface) 60%,transparent); }
  .chip.active { color:var(--bg-deep); border-color:transparent; font-weight:700; }
  .chip .dot { width:7px; height:7px; border-radius:50%; flex-shrink:0; }
  .chip .count { font-family:var(--mono); font-size:0.5rem; opacity:0.6; }

  /* -- Main layout -- */
  .main { display:flex; gap:16px; align-items:flex-start; }
  .keyboard-wrap { flex:1; min-width:0; display:flex; flex-direction:column; align-items:center; }

  /* -- Viewport scaling -- */
  .keyboard-scaler { transform-origin:top center; width:fit-content; }

  /* -- Keyboard chassis -- */
  .keyboard {
    display:flex; flex-direction:column; width:fit-content;
    background: linear-gradient(180deg, color-mix(in srgb,var(--bg) 92%,white) 0%, var(--bg) 6%, color-mix(in srgb,var(--bg) 94%,black) 100%);
    border-radius:var(--radius-xl); border:1px solid color-mix(in srgb,var(--fg-dim) 18%,transparent);
    box-shadow: 0 1px 0 color-mix(in srgb,var(--fg-dim) 8%,transparent), 0 8px 32px rgba(0,0,0,0.35), inset 0 1px 0 color-mix(in srgb,var(--fg-dim) 6%,transparent);
    overflow:hidden;
  }
  .kb-body { display:flex; gap:0; }

  /* -- Left section: G1-G6 macros -- */
  .kb-left {
    display:flex; flex-direction:column; align-items:center; justify-content:flex-start; gap:var(--gap);
    padding:12px 6px 12px 10px;
    border-right:1px solid color-mix(in srgb,var(--fg-dim) 10%,transparent);
  }
  .kb-macros { display:flex; flex-direction:column; gap:var(--gap); }

  /* -- Center: main keyboard -- */
  .kb-center { display:flex; flex-direction:column; gap:var(--gap); padding:12px 10px; }
  .kb-row { display:flex; gap:var(--gap); }
  .kb-gap { flex-shrink:0; }

  /* -- Right section: numpad -- */
  .kb-right {
    display:flex; flex-direction:column; gap:var(--gap); align-items:stretch;
    padding:12px 10px 12px 6px;
    border-left:1px solid color-mix(in srgb,var(--fg-dim) 10%,transparent);
  }
  .numpad-spacer { height:calc(var(--u) + var(--gap)); }

  /* -- Nav cluster: navigation + arrow keys -- */
  .kb-nav {
    display:grid;
    grid-template-columns: repeat(3, var(--u));
    grid-auto-rows: var(--u);
    gap: var(--gap);
    padding: 12px 10px;
    align-content: start;
  }

  /* Numpad */
  .kb-numpad { display:grid; grid-template-columns:repeat(4,var(--u)); grid-template-rows:repeat(5,var(--u)); gap:var(--gap); }

  /* -- Top bezel -- */
  .kb-bezel {
    display:flex; align-items:flex-start; justify-content:space-between;
    padding:10px 14px 8px 14px;
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg) 95%,white),color-mix(in srgb,var(--bg) 98%,black));
    border-bottom:1px solid color-mix(in srgb,var(--fg-dim) 8%,transparent);
  }

  /* Bezel left: [Profile btn] [iCUE wheel] [Win Lock btn] */
  .bezel-left { display:flex; align-items:center; gap:6px; }

  .bezel-btn {
    width:18px; height:18px; border-radius:3px; flex-shrink:0;
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg-surface) 95%,white),var(--bg-surface));
    border:1px solid color-mix(in srgb,var(--fg-dim) 20%,transparent);
    display:flex; align-items:center; justify-content:center;
    font-family:var(--mono); font-size:0.6rem; color:var(--fg-dim); cursor:default;
    box-shadow:0 1px 3px rgba(0,0,0,0.25);
  }

  .icue-wheel {
    width:44px; height:44px; border-radius:50%; position:relative; flex-shrink:0;
    background:radial-gradient(circle at 35% 35%,color-mix(in srgb,var(--bg-surface) 95%,white),var(--bg-surface) 70%,color-mix(in srgb,var(--bg-surface) 85%,black));
    border:2px solid color-mix(in srgb,var(--fg-dim) 25%,transparent);
    box-shadow:0 0 0 3px color-mix(in srgb,var(--accent) 18%,transparent), 0 2px 8px rgba(0,0,0,0.4);
    cursor:pointer; transition:all var(--transition-base);
  }
  .icue-wheel:hover { box-shadow:0 0 0 3px color-mix(in srgb,var(--accent) 40%,transparent), 0 2px 12px rgba(0,0,0,0.5); }
  .icue-wheel::before { content:''; position:absolute; inset:5px; border-radius:50%; border:1px solid color-mix(in srgb,var(--fg-dim) 20%,transparent); background:radial-gradient(circle at 40% 40%,color-mix(in srgb,var(--bg-surface) 92%,white),var(--bg-surface)); }
  .icue-wheel::after { content:''; position:absolute; width:2px; height:7px; background:var(--accent); top:7px; left:50%; transform:translateX(-50%); border-radius:1px; z-index:1; }

  /* Bezel right: top row [Mute] [Vol roller], bottom row [Stop] [Prev] [Play] [Next] */
  .bezel-right { display:flex; flex-direction:column; align-items:flex-end; gap:4px; }
  .bezel-right-top { display:flex; align-items:center; gap:4px; }
  .bezel-right-bottom { display:flex; align-items:center; gap:3px; }

  .mute-btn {
    width:18px; height:18px; border-radius:3px; flex-shrink:0;
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg-surface) 95%,white),var(--bg-surface));
    border:1px solid color-mix(in srgb,var(--fg-dim) 20%,transparent);
    display:flex; align-items:center; justify-content:center; cursor:default;
    box-shadow:0 1px 3px rgba(0,0,0,0.25);
    font-family:var(--mono); font-size:0.55rem; color:var(--fg-dim);
  }

  .vol-roller {
    width:56px; height:12px; border-radius:6px; position:relative; overflow:hidden; cursor:default; flex-shrink:0;
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg-surface) 82%,white),var(--bg-surface),color-mix(in srgb,var(--bg-surface) 88%,black));
    border:1px solid color-mix(in srgb,var(--fg-dim) 25%,transparent);
    box-shadow:inset 0 1px 3px rgba(0,0,0,0.25), 0 1px 0 color-mix(in srgb,var(--fg-dim) 8%,transparent);
  }
  .vol-roller::before { content:''; position:absolute; inset:2px 4px; background:repeating-linear-gradient(90deg,transparent,transparent 2px,color-mix(in srgb,var(--fg-dim) 12%,transparent) 2px,color-mix(in srgb,var(--fg-dim) 12%,transparent) 3px); border-radius:2px; }

  .media-btn {
    height:18px; width:18px; border-radius:3px; flex-shrink:0;
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg-surface) 95%,white),var(--bg-surface));
    border:1px solid color-mix(in srgb,var(--fg-dim) 20%,transparent);
    display:flex; align-items:center; justify-content:center;
    font-family:var(--mono); font-size:0.55rem;
    color:var(--fg-dim); cursor:default;
    box-shadow:0 1px 3px rgba(0,0,0,0.25);
  }

  /* -- Keys -- */
  .key {
    --bind-color:var(--fg-dim);
    height:var(--u); min-width:var(--u); border-radius:var(--radius-key);
    background:linear-gradient(180deg,color-mix(in srgb,var(--bg-surface) 96%,white),var(--bg-surface));
    border:1px solid color-mix(in srgb,var(--fg-dim) 20%,transparent);
    border-bottom:2px solid color-mix(in srgb,var(--fg-dim) 15%,black);
    display:flex; flex-direction:column; align-items:center; justify-content:center;
    position:relative; cursor:default;
    transition:all var(--transition-fast); padding:1px 2px; flex-shrink:0;
    box-shadow:var(--shadow-key);
  }
  .key:focus-visible { outline:2px solid var(--accent); outline-offset:2px; }
  .key .label { font-family:var(--mono); font-size:0.52rem; font-weight:600; color:var(--fg-dim); transition:color var(--transition-fast); line-height:1; }
  .key .binding-preview { font-size:0.36rem; font-weight:500; color:transparent; transition:color var(--transition-fast); line-height:1; text-align:center; max-width:100%; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; margin-top:1px; }
  .key.macro { background:linear-gradient(180deg,color-mix(in srgb,var(--accent) 8%,var(--bg-surface)),color-mix(in srgb,var(--accent) 4%,var(--bg-surface))); border-color:color-mix(in srgb,var(--accent) 20%,var(--border)); }
  .key.macro .label { color:var(--accent); font-size:0.46rem; }
  .key.dimmed { opacity:0.15; transition:opacity var(--transition-fast); }
  .key.bound {
    border-color:color-mix(in srgb,var(--bind-color) 40%,transparent);
    background:linear-gradient(180deg,color-mix(in srgb,var(--bind-color) 10%,var(--bg-surface)),color-mix(in srgb,var(--bind-color) 5%,var(--bg-surface)));
    box-shadow:var(--shadow-key), 0 0 8px color-mix(in srgb,var(--bind-color) 10%,transparent);
  }
  .key.bound .label { color:var(--fg); }
  .key.bound .binding-preview { color:color-mix(in srgb,var(--bind-color) 85%,var(--fg)); }
  .key.bound:hover, .key.selected {
    background:linear-gradient(180deg,color-mix(in srgb,var(--bind-color) 18%,var(--bg-surface)),color-mix(in srgb,var(--bind-color) 10%,var(--bg-surface)));
    box-shadow:var(--shadow-key-hover), 0 0 16px color-mix(in srgb,var(--bind-color) 20%,transparent);
    transform:translateY(-1px); border-bottom-width:1px;
  }
  .key.pressed {
    transform:translateY(2px) !important; border-bottom-width:1px !important;
    box-shadow:var(--shadow-key-pressed) !important;
    transition:all 80ms ease !important;
  }
  .key.selected { outline:2px solid var(--bind-color); outline-offset:1px; }
  .key .multi-dots { position:absolute; bottom:2px; right:3px; display:flex; gap:1.5px; }
  .key .multi-dots .md { width:3px; height:3px; border-radius:50%; }

  /* Conflict dot */
  .conflict-dot { position:absolute; top:3px; left:3px; width:5px; height:5px; border-radius:50%; background:var(--mod-super-shift); animation:conflict-pulse 2s ease-in-out infinite; z-index:2; }
  @keyframes conflict-pulse { 0%,100%{opacity:1;transform:scale(1)} 50%{opacity:0.4;transform:scale(0.7)} }

  /* Setting toggles */
  body.hide-previews .binding-preview { display:none !important; }
  body.hide-glow .key.bound { box-shadow:var(--shadow-key) !important; }
  body.hide-glow .key.bound:hover, body.hide-glow .key.selected { box-shadow:var(--shadow-key-hover) !important; }

  /* -- Detail panel, frosted glass -- */
  .detail-panel { width:270px; flex-shrink:0; background:color-mix(in srgb,var(--bg) 75%,transparent); backdrop-filter:blur(20px); -webkit-backdrop-filter:blur(20px); border:1px solid var(--border); border-radius:var(--radius-lg); padding:16px; position:sticky; top:24px; transition:opacity var(--transition-base); }
  .detail-panel.empty { opacity:0.3; }
  .detail-panel .dp-hint { text-align:center; color:var(--fg-dim); font-size:0.65rem; padding:36px 0; }
  .detail-panel .dp-key-name { font-family:var(--mono); font-size:1.3rem; font-weight:800; color:var(--fg); margin-bottom:2px; }
  .detail-panel .dp-key-sub { font-size:0.58rem; color:var(--fg-dim); margin-bottom:12px; font-weight:500; }
  .dp-binding { margin-bottom:8px; padding:8px 10px; border-radius:var(--radius-md); background:color-mix(in srgb,var(--bg-deep) 50%,var(--bg)); border-left:3px solid var(--entry-color,var(--fg-dim)); position:relative; }
  .dp-binding .dp-mod { font-family:var(--mono); font-size:0.55rem; font-weight:700; letter-spacing:0.04em; margin-bottom:3px; }
  .dp-binding .dp-desc { font-size:0.75rem; font-weight:600; color:var(--fg); margin-bottom:2px; padding-right:24px; }
  .dp-binding .dp-category { font-size:0.5rem; color:var(--fg-dim); font-style:italic; }

  /* Copy button in detail panel */
  .dp-copy { position:absolute; top:8px; right:8px; width:20px; height:20px; border-radius:4px; border:1px solid var(--border); background:transparent; color:var(--fg-dim); font-size:0.6rem; cursor:pointer; display:flex; align-items:center; justify-content:center; transition:all var(--transition-fast); padding:0; line-height:1; }
  .dp-copy:hover { border-color:var(--accent); color:var(--accent); }
  .dp-copy.copied { border-color:var(--mod-super-alt); color:var(--mod-super-alt); }

  /* -- Hover tooltip -- */
  .hover-tip { position:fixed; z-index:100; background:color-mix(in srgb,var(--bg) 92%,transparent); backdrop-filter:blur(12px); -webkit-backdrop-filter:blur(12px); border:1px solid var(--border); border-radius:var(--radius-md); padding:6px 10px; font-family:var(--mono); font-size:0.58rem; color:var(--fg); pointer-events:none; opacity:0; transition:opacity 120ms ease; max-width:260px; box-shadow:0 4px 16px rgba(0,0,0,0.3); white-space:pre-line; }
  .hover-tip.visible { opacity:1; }

  /* -- Modifier held indicator -- */
  .mod-held-indicator { position:fixed; top:12px; left:50%; transform:translateX(-50%); z-index:200; background:var(--accent); color:var(--bg-deep); font-family:var(--mono); font-size:0.65rem; font-weight:700; padding:6px 18px; border-radius:9999px; opacity:0; transition:opacity 150ms ease; pointer-events:none; letter-spacing:0.06em; box-shadow:0 4px 16px rgba(0,0,0,0.3); }
  .mod-held-indicator.visible { opacity:1; }

  /* -- Cheat sheet -- */
  .cheat-sheet { column-count:3; column-gap:16px; padding:16px 0; }
  @media(max-width:1100px){ .cheat-sheet{column-count:2;} }
  @media(max-width:700px){ .cheat-sheet{column-count:1;} }
  .cs-category { break-inside:avoid; margin-bottom:14px; background:var(--bg); border:1px solid var(--border); border-radius:var(--radius-lg); padding:12px 14px; }
  .cs-category h3 { font-family:var(--mono); font-size:0.62rem; font-weight:700; letter-spacing:0.1em; text-transform:uppercase; color:var(--accent); margin-bottom:8px; }
  .cs-item { display:flex; align-items:baseline; gap:8px; padding:3px 0; font-size:0.62rem; border-bottom:1px solid color-mix(in srgb,var(--border) 40%,transparent); }
  .cs-item:last-child { border-bottom:none; }
  .cs-item .cs-keys { font-family:var(--mono); font-weight:600; white-space:nowrap; flex-shrink:0; min-width:120px; }
  .cs-item .cs-desc { color:var(--fg); }

  /* -- Overflow media keys -- */
  .media-section { margin-top:14px; }
  .media-section h2 { font-family:var(--mono); font-size:0.58rem; font-weight:600; letter-spacing:0.1em; text-transform:uppercase; color:var(--fg-dim); margin-bottom:8px; }
  .media-grid { display:grid; grid-template-columns:repeat(auto-fill,minmax(220px,1fr)); gap:4px; }
  .media-item { display:flex; align-items:center; gap:8px; padding:6px 10px; border-radius:var(--radius-md); background:var(--bg); border:1px solid var(--border); font-size:0.62rem; }
  .media-item .mi-key { font-family:var(--mono); font-weight:600; white-space:nowrap; flex-shrink:0; }
  .media-item .mi-desc { color:var(--fg); }

  .footer { text-align:center; margin-top:18px; font-size:0.5rem; color:var(--fg-dim); letter-spacing:0.04em; }

  /* -- Print layout -- */
  @media print {
    body { background:white !important; color:black !important; }
    .container { max-width:100%; padding:0; }
    .header-right, .filters, .settings-btn, .search-box, .view-toggle, .hover-tip, .mod-held-indicator, .footer, .media-section { display:none !important; }
    .main { display:none !important; }
    .cheat-sheet { display:block !important; column-count:3; color:black; }
    .cs-category { border:1px solid #ccc; background:white; }
    .cs-category h3 { color:black; }
    .cs-item .cs-keys { color:#333; }
    .cs-item .cs-desc { color:black; }
    .cs-item { border-bottom-color:#eee; }
    .stats-bar { display:none !important; }
  }
</style>
</head>
<body>
<div class="container">
  <div class="header">
    <div>
      <h1>Keybind Legend</h1>
      <div class="subtitle">Corsair K100 &mdash; auto-generated from hyprland.conf</div>
    </div>
    <div class="header-right">
      <div class="stats-bar" id="statsBar"></div>
      <button class="view-toggle" id="viewToggle">List View</button>
      <div class="search-box">
        <input type="text" id="search" placeholder="Search bindings..." autocomplete="off" spellcheck="false">
      </div>
      <div class="settings-btn" id="settingsBtn" title="Settings">&#x2699;
        <div class="settings-menu" id="settingsMenu">
          <label>Key previews <input type="checkbox" id="optPreviews" checked></label>
          <label>Glow effects <input type="checkbox" id="optGlow" checked></label>
        </div>
      </div>
    </div>
  </div>

  <div class="filters">
    <div class="filter-row"><span class="filter-label">Layer</span><div id="modChips"></div></div>
    <div class="filter-row"><span class="filter-label">Category</span><div id="catChips"></div></div>
  </div>

  <div class="main" id="mainView">
    <div class="keyboard-wrap">
      <div class="keyboard-scaler" id="keyboardScaler">
        <div class="keyboard" id="keyboard">
          <div class="kb-bezel" id="bezel"></div>
          <div class="kb-body" id="kbBody"></div>
        </div>
      </div>
      <div class="media-section" id="mediaSection"></div>
    </div>
    <div class="detail-panel empty" id="detailPanel">
      <div class="dp-hint">Click a key to inspect its bindings</div>
    </div>
  </div>
  <div class="cheat-sheet" id="cheatSheet" style="display:none"></div>
  <div class="footer">Super+F1 &middot; Parsed from hyprland.conf</div>
</div>
<div class="hover-tip" id="hoverTip"></div>
<div class="mod-held-indicator" id="modIndicator"></div>

<script>
"""

JS = r"""

// config text lands in innerHTML below, so escape it
function esc(s) { return String(s).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c])); }

const MOD_COLORS = {'SUPER':'var(--mod-super)','SHIFT+SUPER':'var(--mod-super-shift)','CTRL+SUPER':'var(--mod-super-ctrl)','ALT+SUPER':'var(--mod-super-alt)','CTRL':'var(--mod-ctrl)','ALT+CTRL':'var(--mod-ctrl-alt)','ALT+SHIFT+SUPER':'var(--mod-super-alt-shift)','CTRL+SHIFT+SUPER':'var(--mod-super-ctrl-shift)','':'var(--mod-bare)'};
const MOD_LABELS = {'SUPER':'Super','SHIFT+SUPER':'Super+Shift','CTRL+SUPER':'Super+Ctrl','ALT+SUPER':'Super+Alt','CTRL':'Ctrl','ALT+CTRL':'Ctrl+Alt','ALT+SHIFT+SUPER':'Super+Alt+Shift','CTRL+SHIFT+SUPER':'Super+Ctrl+Shift','':'No Modifier'};

// labels come precomputed from the python side
const BINDINGS = RAW_BINDINGS;

// -- K100 Layout --
const U = 40, G = 3;

const MAIN_ROWS = [
  [['escape','Esc',1],['_g',0.5],['f1','F1',1],['f2','F2',1],['f3','F3',1],['f4','F4',1],['_g',0.25],['f5','F5',1],['f6','F6',1],['f7','F7',1],['f8','F8',1],['_g',0.25],['f9','F9',1],['f10','F10',1],['f11','F11',1],['f12','F12',1]],
  [['grave','`',1],['1','1',1],['2','2',1],['3','3',1],['4','4',1],['5','5',1],['6','6',1],['7','7',1],['8','8',1],['9','9',1],['0','0',1],['minus','\u2013',1],['equal','=',1],['backspace','Bksp',2]],
  [['tab','Tab',1.5],['q','Q',1],['w','W',1],['e','E',1],['r','R',1],['t','T',1],['y','Y',1],['u','U',1],['i','I',1],['o','O',1],['p','P',1],['bracketleft','[',1],['bracketright',']',1],['backslash','\\',1.5]],
  [['caps_lock','Caps',1.75],['a','A',1],['s','S',1],['d','D',1],['f','F',1],['g','G',1],['h','H',1],['j','J',1],['k','K',1],['l','L',1],['semicolon',';',1],['apostrophe',"'",1],['return','Enter',2.25]],
  [['shift_l','Shift',2.25],['z','Z',1],['x','X',1],['c','C',1],['v','V',1],['b','B',1],['n','N',1],['m','M',1],['comma',',',1],['period','.',1],['slash','/',1],['shift_r','Shift',2.75]],
  [['control_l','Ctrl',1.25],['super_l','Super',1.25],['alt_l','Alt',1.25],['space','',6.25],['alt_r','Alt',1.25],['super_r','Super',1.25],['menu','Fn',1.25],['control_r','Ctrl',1.25]],
];

const NAV_GRID = [
  [['print','PrtSc'],['scroll_lock','ScrLk'],['pause','Pause']],
  [['insert','Ins'],['home','Home'],['pageup','PgUp']],
  [['delete','Del'],['end','End'],['pagedown','PgDn']],
  [null,null,null],
  [null,['up','\u25B2'],null],
  [['left','\u25C0'],['down','\u25BC'],['right','\u25B6']],
];

const MACROS = [['g1','G1'],['g2','G2'],['g3','G3'],['g4','G4'],['g5','G5'],['g6','G6']];

const NUMPAD = [
  {id:'numlock',l:'Num',r:1,c:1},{id:'kp_divide',l:'/',r:1,c:2},{id:'kp_multiply',l:'*',r:1,c:3},{id:'kp_subtract',l:'\u2013',r:1,c:4},
  {id:'kp_7',l:'7',r:2,c:1},{id:'kp_8',l:'8',r:2,c:2},{id:'kp_9',l:'9',r:2,c:3},{id:'kp_add',l:'+',r:2,c:4,rs:2},
  {id:'kp_4',l:'4',r:3,c:1},{id:'kp_5',l:'5',r:3,c:2},{id:'kp_6',l:'6',r:3,c:3},
  {id:'kp_1',l:'1',r:4,c:1},{id:'kp_2',l:'2',r:4,c:2},{id:'kp_3',l:'3',r:4,c:3},{id:'kp_enter',l:'Ent',r:4,c:4,rs:2},
  {id:'kp_0',l:'0',r:5,c:1,cs:2},{id:'kp_decimal',l:'.',r:5,c:3},
];

const KEY_ALIASES = {
  'return':'return','enter':'return','space':'space','tab':'tab','print':'print','delete':'delete',
  'backspace':'backspace','escape':'escape','left':'left','right':'right','up':'up','down':'down',
  'grave':'grave','minus':'minus','equal':'equal','backslash':'backslash','slash':'slash',
  'comma':'comma','period':'period','semicolon':'semicolon','apostrophe':'apostrophe',
  'bracketleft':'bracketleft','bracketright':'bracketright','caps_lock':'caps_lock',
  'home':'home','end':'end','pageup':'pageup','pagedown':'pagedown','insert':'insert',
  'menu':'menu','pause':'pause','scroll_lock':'scroll_lock',
  'numlock':'numlock','kp_divide':'kp_divide','kp_multiply':'kp_multiply','kp_subtract':'kp_subtract',
  'kp_add':'kp_add','kp_enter':'kp_enter','kp_decimal':'kp_decimal',
};
'abcdefghijklmnopqrstuvwxyz'.split('').forEach(c => KEY_ALIASES[c]=c);
'0123456789'.split('').forEach(c => KEY_ALIASES[c]=c);
for (let i=1;i<=12;i++) KEY_ALIASES['f'+i]='f'+i;
for (let i=0;i<=9;i++) KEY_ALIASES['kp_'+i]='kp_'+i;
MACROS.forEach(([id])=> KEY_ALIASES[id]=id);

// -- Data maps --
const bindMap = {}, mediaBinds = [], allMods = new Set(), allCats = new Set();
BINDINGS.forEach(b => {
  const kid = KEY_ALIASES[b.key];
  if (!kid) { mediaBinds.push(b); return; }
  if (!bindMap[kid]) bindMap[kid] = [];
  bindMap[kid].push(b);
  allMods.add(b.mods);
  allCats.add(b.category);
});

// plain Super first on each key, so the keycap preview shows the main layer, not file order
const MOD_RANK = ['SUPER','SHIFT+SUPER','CTRL+SUPER','ALT+SUPER','ALT+SHIFT+SUPER','CTRL+SHIFT+SUPER','CTRL','ALT+CTRL',''];
Object.values(bindMap).forEach(l => l.sort((a,b) => { const r = m => { const i = MOD_RANK.indexOf(m); return i < 0 ? 99 : i; }; return r(a.mods) - r(b.mods); }));

// -- Conflict detection --
const conflicts = {};
Object.entries(bindMap).forEach(([kid, binds]) => {
  const modCounts = {};
  binds.forEach(b => { modCounts[b.mods] = (modCounts[b.mods]||0)+1; });
  const dupes = Object.entries(modCounts).filter(([,c]) => c > 1).map(([m]) => m);
  if (dupes.length) conflicts[kid] = dupes;
});

// -- State --
let filterMod = null, filterCat = null, searchQuery = '', selectedKey = null;
let activeView = 'keyboard'; // 'keyboard' | 'cheatsheet'
let modHeldPrev = null; // previous filterMod before physical mod held
const keyEls = {};

// -- localStorage persistence --
const LS_KEY = 'keybind-legend-state';
function loadState() {
  try {
    const s = JSON.parse(localStorage.getItem(LS_KEY));
    if (!s) return;
    if (s.filterMod !== undefined) filterMod = s.filterMod;
    if (s.filterCat !== undefined) filterCat = s.filterCat;
    if (s.searchQuery) { searchQuery = s.searchQuery; document.getElementById('search').value = s.searchQuery; }
    if (s.showPreviews === false) { document.getElementById('optPreviews').checked = false; document.body.classList.add('hide-previews'); }
    if (s.showGlow === false) { document.getElementById('optGlow').checked = false; document.body.classList.add('hide-glow'); }
    if (s.activeView === 'cheatsheet') { activeView = 'cheatsheet'; }
  } catch(e) {}
}
function saveState() {
  try {
    localStorage.setItem(LS_KEY, JSON.stringify({
      filterMod, filterCat, searchQuery,
      showPreviews: document.getElementById('optPreviews').checked,
      showGlow: document.getElementById('optGlow').checked,
      activeView
    }));
  } catch(e) {}
}

// -- Helper: create key element --
function mkKey(id, label, w, h, extra) {
  const key = document.createElement('div');
  key.className = 'key' + (extra||'');
  key.style.width = w ? (w*U + Math.max(0,Math.floor((w-1)*G))) + 'px' : '';
  if (h) key.style.height = (h*U + Math.max(0,Math.floor((h-1)*G))) + 'px';
  key.dataset.id = id;
  key.setAttribute('tabindex', '0');
  const lbl = document.createElement('div'); lbl.className='label'; lbl.textContent=label; key.appendChild(lbl);
  const bp = document.createElement('div'); bp.className='binding-preview'; key.appendChild(bp);
  const dots = document.createElement('div'); dots.className='multi-dots'; key.appendChild(dots);
  keyEls[id] = key;
  key.addEventListener('click', () => selectKey(id));
  key.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); selectKey(id); } });
  // Hover tooltip
  key.addEventListener('mouseenter', e => showHoverTip(id, e));
  key.addEventListener('mousemove', e => moveHoverTip(e));
  key.addEventListener('mouseleave', () => hideHoverTip());
  return key;
}

function mkGap(w) { const g=document.createElement('div'); g.className='kb-gap'; g.style.width=(w*U+Math.max(0,(w-1))*G)+'px'; return g; }

// -- Hover tooltip --
const hoverTip = document.getElementById('hoverTip');
function showHoverTip(id, e) {
  const binds = bindMap[id];
  if (!binds || !binds.length) return;
  const vis = getVisible(id);
  const list = (vis.length ? vis : binds).slice(0, 5);
  hoverTip.textContent = list.map(b => {
    const mod = b.mods ? (MOD_LABELS[b.mods]||b.mods)+' + ' : '';
    return mod + b.desc;
  }).join('\n');
  if (list.length < (vis.length||binds.length)) hoverTip.textContent += '\n+' + ((vis.length||binds.length) - list.length) + ' more';
  positionHoverTip(e);
  hoverTip.classList.add('visible');
}
function moveHoverTip(e) { positionHoverTip(e); }
function positionHoverTip(e) {
  const tipW = hoverTip.offsetWidth, tipH = hoverTip.offsetHeight;
  let x = e.clientX + 12, y = e.clientY - tipH - 8;
  if (x + tipW > window.innerWidth - 8) x = e.clientX - tipW - 12;
  if (y < 8) y = e.clientY + 20;
  hoverTip.style.left = x + 'px';
  hoverTip.style.top = y + 'px';
}
function hideHoverTip() { hoverTip.classList.remove('visible'); }

// -- Build K100 keyboard --
const bezelEl = document.getElementById('bezel');
const bodyEl = document.getElementById('kbBody');

bezelEl.innerHTML = '<div class="bezel-left"><div class="bezel-btn" title="Profile Switch">&#xf0004;</div><div class="icue-wheel" title="iCUE Control Wheel"></div><div class="bezel-btn" title="Windows Lock">&#xf033e;</div></div><div class="bezel-right"><div class="bezel-right-top"><div class="mute-btn" title="Mute">&#xf075f;</div><div class="vol-roller" title="Volume Roller"></div></div><div class="bezel-right-bottom"><div class="media-btn" title="Stop">&#xf04db;</div><div class="media-btn" title="Previous Track">&#xf04ae;</div><div class="media-btn" title="Play / Pause">&#xf040e;</div><div class="media-btn" title="Next Track">&#xf04ad;</div></div></div>';

const leftSection = document.createElement('div'); leftSection.className='kb-left';
const macroCol = document.createElement('div'); macroCol.className='kb-macros';
MACROS.forEach(([id,label]) => macroCol.appendChild(mkKey(id,label,1,1,' macro')));
leftSection.appendChild(macroCol);
bodyEl.appendChild(leftSection);

const centerSection = document.createElement('div'); centerSection.className='kb-center';
MAIN_ROWS.forEach(row => {
  const rowEl = document.createElement('div'); rowEl.className='kb-row';
  row.forEach(([id,label,w]) => {
    if (id==='_g') { rowEl.appendChild(mkGap(w)); return; }
    rowEl.appendChild(mkKey(id,label,w));
  });
  centerSection.appendChild(rowEl);
});
bodyEl.appendChild(centerSection);

const navSection = document.createElement('div'); navSection.className='kb-nav';
NAV_GRID.forEach((row, ri) => {
  row.forEach((k, ci) => {
    if (!k) return;
    const key = mkKey(k[0], k[1], 1);
    key.style.gridRow = String(ri+1);
    key.style.gridColumn = String(ci+1);
    key.style.width = 'auto';
    navSection.appendChild(key);
  });
});
bodyEl.appendChild(navSection);

const rightSection = document.createElement('div'); rightSection.className='kb-right';
const npSpacer = document.createElement('div'); npSpacer.className='numpad-spacer'; rightSection.appendChild(npSpacer);
const numpadEl = document.createElement('div'); numpadEl.className='kb-numpad';
NUMPAD.forEach(k => {
  const key = mkKey(k.id, k.l, k.cs||1, k.rs||1);
  key.style.gridRow = k.rs ? k.r+' / span '+k.rs : String(k.r);
  key.style.gridColumn = k.cs ? k.c+' / span '+k.cs : String(k.c);
  if (k.rs||k.cs) { key.style.width='auto'; key.style.height='auto'; }
  numpadEl.appendChild(key);
});
rightSection.appendChild(numpadEl);
bodyEl.appendChild(rightSection);

// -- Viewport scaling --
const scaler = document.getElementById('keyboardScaler');
function scaleKeyboard() {
  scaler.style.transform = '';
  const wrap = scaler.parentElement;
  const kbW = scaler.scrollWidth;
  const wrapW = wrap.clientWidth;
  if (kbW > wrapW) {
    scaler.style.transform = 'scale(' + (wrapW / kbW) + ')';
  }
}
let resizeTimer;
window.addEventListener('resize', () => { clearTimeout(resizeTimer); resizeTimer = setTimeout(scaleKeyboard, 60); });

// -- Chips --
const modChips=document.getElementById('modChips'), catChips=document.getElementById('catChips');
const modOrder=['SUPER','SHIFT+SUPER','CTRL+SUPER','ALT+SUPER','ALT+SHIFT+SUPER','CTRL+SHIFT+SUPER','CTRL','ALT+CTRL',''];
const activeMods=modOrder.filter(m=>allMods.has(m));

function mkChip(text,color,active,count){
  const el=document.createElement('button'); el.className='chip'+(active?' active':'');
  if(active) el.style.background=color;
  el.textContent=text;
  if(count!==undefined){const c=document.createElement('span');c.className='count';c.textContent=count;el.appendChild(c);}
  return el;
}

function buildModChips(){
  modChips.innerHTML='';
  const a=mkChip('All','var(--fg)',filterMod===null); a.onclick=()=>{filterMod=null;refresh();}; modChips.appendChild(a);
  activeMods.forEach(mod=>{
    const color=MOD_COLORS[mod]||'var(--fg-dim)', label=MOD_LABELS[mod]||mod||'Bare';
    const count=BINDINGS.filter(b=>b.mods===mod&&KEY_ALIASES[b.key]).length;
    const chip=mkChip(' '+label+' ',color,filterMod===mod,count);
    const dot=document.createElement('span');dot.className='dot';dot.style.background=color;chip.prepend(dot);
    chip.onclick=()=>{filterMod=filterMod===mod?null:mod;refresh();};
    modChips.appendChild(chip);
  });
}

function buildCatChips(){
  catChips.innerHTML='';
  const a=mkChip('All','var(--fg)',filterCat===null); a.onclick=()=>{filterCat=null;refresh();}; catChips.appendChild(a);
  [...allCats].forEach(cat=>{
    const count=BINDINGS.filter(b=>b.category===cat&&KEY_ALIASES[b.key]).length;
    if(!count) return;
    const chip=mkChip(cat,'var(--accent)',filterCat===cat,count);
    chip.onclick=()=>{filterCat=filterCat===cat?null:cat;refresh();};
    catChips.appendChild(chip);
  });
}

// -- Keyboard update --
function getVisible(kid){ const b=bindMap[kid]; if(!b)return[]; return b.filter(b=>{if(filterMod!==null&&b.mods!==filterMod)return false;if(filterCat!==null&&b.category!==filterCat)return false;if(searchQuery&&!b.desc.toLowerCase().includes(searchQuery)&&!b.category.toLowerCase().includes(searchQuery)&&!(MOD_LABELS[b.mods]||'').toLowerCase().includes(searchQuery))return false;return true;}); }

function updateKeyboard(){
  Object.entries(keyEls).forEach(([id,el])=>{
    const vis=getVisible(id), all=bindMap[id]||[];
    el.classList.remove('bound','dimmed'); el.querySelector('.binding-preview').textContent=''; el.style.removeProperty('--bind-color'); el.querySelector('.multi-dots').innerHTML='';
    // Remove old conflict dots
    const oldDot = el.querySelector('.conflict-dot');
    if (oldDot) oldDot.remove();
    if(!vis.length){ if(all.length&&(filterMod!==null||filterCat!==null||searchQuery))el.classList.add('dimmed'); return; }
    el.classList.add('bound');
    const color=MOD_COLORS[vis[0].mods]||'var(--fg-dim)'; el.style.setProperty('--bind-color',color);
    const bp=el.querySelector('.binding-preview'), desc=vis[0].desc, maxL=Math.floor(parseFloat(el.style.width||U)/4.5);
    bp.textContent=desc.length>maxL?desc.slice(0,maxL-1)+'\u2026':desc;
    if(vis.length>1){ const dotsEl=el.querySelector('.multi-dots'); vis.slice(0,4).forEach(b=>{const d=document.createElement('div');d.className='md';d.style.background=MOD_COLORS[b.mods]||'var(--fg-dim)';dotsEl.appendChild(d);}); }
    // Conflict dot
    if (conflicts[id]) {
      const cd = document.createElement('div'); cd.className='conflict-dot'; el.appendChild(cd);
    }
  });
}

function refresh(){ buildModChips(); buildCatChips(); updateKeyboard(); if(selectedKey)showDetail(selectedKey); saveState(); }

// -- Detail panel --
const panel=document.getElementById('detailPanel');
function selectKey(id){
  const el = keyEls[id];
  // Press animation
  el.classList.add('pressed');
  setTimeout(() => el.classList.remove('pressed'), 150);

  Object.values(keyEls).forEach(e=>e.classList.remove('selected'));
  if(selectedKey===id){selectedKey=null;panel.className='detail-panel empty';panel.innerHTML='<div class="dp-hint">Click a key to inspect its bindings</div>';return;}
  selectedKey=id; el.classList.add('selected'); showDetail(id);
}

function showDetail(id){
  const all=bindMap[id]||[], vis=getVisible(id), label=keyEls[id].querySelector('.label').textContent;
  if(!all.length){panel.className='detail-panel empty';panel.innerHTML='<div class="dp-hint">No bindings on this key</div>';return;}
  panel.className='detail-panel'; panel.innerHTML='';
  const n=document.createElement('div');n.className='dp-key-name';n.textContent=label;panel.appendChild(n);
  const s=document.createElement('div');s.className='dp-key-sub';s.textContent=all.length+' binding'+(all.length>1?'s':'')+(vis.length<all.length?' \u00b7 '+vis.length+' shown':'');panel.appendChild(s);
  all.forEach(b=>{
    const isVis=vis.includes(b), e=document.createElement('div');e.className='dp-binding';
    const color=MOD_COLORS[b.mods]||'var(--fg-dim)';e.style.setProperty('--entry-color',color);if(!isVis)e.style.opacity='0.3';
    const modLabel = MOD_LABELS[b.mods]||b.mods||'No Modifier';
    e.innerHTML='<div class="dp-mod" style="color:'+color+'">'+esc(modLabel)+'</div><div class="dp-desc">'+esc(b.desc)+'</div><div class="dp-category">'+esc(b.category)+'</div>';
    // Copy button
    const copyBtn = document.createElement('button');
    copyBtn.className = 'dp-copy';
    copyBtn.innerHTML = '\u29c9';
    copyBtn.title = 'Copy config line';
    copyBtn.addEventListener('click', ev => {
      ev.stopPropagation();
      // the source line from the config; the old rebuild used the keycap label (Bksp, arrows) as the key name
      const line = b.src || ('bind = ' + (b.mods||'') + ', ' + b.key + ', ' + b.dispatcher + (b.args ? ', ' + b.args : ''));
      navigator.clipboard.writeText(line).then(() => {
        copyBtn.classList.add('copied');
        copyBtn.innerHTML = '\u2713';
        setTimeout(() => { copyBtn.classList.remove('copied'); copyBtn.innerHTML = '\u29c9'; }, 1500);
      });
    });
    e.appendChild(copyBtn);
    panel.appendChild(e);
  });
}

// -- Search --
document.getElementById('search').addEventListener('input',e=>{
  searchQuery=e.target.value.toLowerCase().trim();
  selectedKey=null; Object.values(keyEls).forEach(el=>el.classList.remove('selected'));
  panel.className='detail-panel empty'; panel.innerHTML='<div class="dp-hint">Click a key to inspect its bindings</div>';
  updateKeyboard();
  saveState();
});

// -- Keyboard navigation --
document.addEventListener('keydown', e => {
  if (e.key === 'Escape' && selectedKey) {
    Object.values(keyEls).forEach(el=>el.classList.remove('selected'));
    selectedKey=null;
    panel.className='detail-panel empty';
    panel.innerHTML='<div class="dp-hint">Click a key to inspect its bindings</div>';
  }
});

// -- Settings --
document.getElementById('settingsBtn').addEventListener('click',e=>{
  e.stopPropagation();
  document.getElementById('settingsMenu').classList.toggle('open');
});
document.addEventListener('click',()=>document.getElementById('settingsMenu').classList.remove('open'));
document.getElementById('settingsMenu').addEventListener('click',e=>e.stopPropagation());
document.getElementById('optPreviews').addEventListener('change',e=>{document.body.classList.toggle('hide-previews',!e.target.checked);saveState();});
document.getElementById('optGlow').addEventListener('change',e=>{document.body.classList.toggle('hide-glow',!e.target.checked);saveState();});

// -- Live modifier detection --
const modIndicator = document.getElementById('modIndicator');
const heldMods = new Set();
const KEY_TO_MOD = {'Control':'CTRL','Shift':'SHIFT','Alt':'ALT','Meta':'SUPER'};

function updateModHeld() {
  const parts = [];
  if (heldMods.has('CTRL')) parts.push('CTRL');
  if (heldMods.has('ALT')) parts.push('ALT');
  if (heldMods.has('SHIFT')) parts.push('SHIFT');
  if (heldMods.has('SUPER')) parts.push('SUPER');
  if (!parts.length) {
    if (modHeldPrev !== null) { filterMod = modHeldPrev; modHeldPrev = null; refresh(); }
    modIndicator.classList.remove('visible');
    return;
  }
  const combo = parts.join('+');
  modIndicator.textContent = parts.map(p => p[0]+p.slice(1).toLowerCase()).join(' + ') + ' held';
  modIndicator.classList.add('visible');
  if (modHeldPrev === null) modHeldPrev = filterMod;
  filterMod = allMods.has(combo) ? combo : null;
  refresh();
}

document.addEventListener('keydown', e => {
  const mod = KEY_TO_MOD[e.key];
  if (mod && !heldMods.has(mod)) { heldMods.add(mod); updateModHeld(); }
});
document.addEventListener('keyup', e => {
  const mod = KEY_TO_MOD[e.key];
  if (mod) { heldMods.delete(mod); updateModHeld(); }
});
window.addEventListener('blur', () => { heldMods.clear(); updateModHeld(); });

// -- Media keys --
if(mediaBinds.length){
  const sec=document.getElementById('mediaSection');
  sec.innerHTML='<h2>Media & Special Keys</h2>';
  const grid=document.createElement('div');grid.className='media-grid';
  mediaBinds.forEach(b=>{
    const item=document.createElement('div');item.className='media-item';
    const modStr=b.mods?(MOD_LABELS[b.mods]||b.mods)+' + ':'';
    const keyLabel=b.key.replace(/^xf86audio/i,'').replace(/^xf86/i,'');
    item.innerHTML='<span class="mi-key" style="color:'+(MOD_COLORS[b.mods]||'var(--mod-bare)')+'">'+esc(modStr+keyLabel)+'</span><span class="mi-desc">'+esc(b.desc)+'</span>';
    grid.appendChild(item);
  });
  sec.appendChild(grid);
}

// -- Stats bar --
function buildStats() {
  const totalPhysical = Object.keys(keyEls).length;
  const boundKeys = Object.keys(bindMap).length;
  const totalBindings = BINDINGS.filter(b => KEY_ALIASES[b.key]).length;
  const conflictCount = Object.keys(conflicts).length;
  // Most-used modifier
  const modCounts = {};
  BINDINGS.forEach(b => { if (KEY_ALIASES[b.key]) modCounts[b.mods] = (modCounts[b.mods]||0)+1; });
  let topMod = '', topModCount = 0;
  Object.entries(modCounts).forEach(([m,c]) => { if(c>topModCount){topMod=m;topModCount=c;} });
  const bar = document.getElementById('statsBar');
  bar.innerHTML =
    '<span class="stat"><span class="stat-val">'+totalBindings+'</span> binds</span>' +
    '<span class="stat"><span class="stat-val">'+Math.round(100*boundKeys/totalPhysical)+'%</span> coverage</span>' +
    '<span class="stat">top: <span class="stat-val">'+(MOD_LABELS[topMod]||'None')+'</span></span>' +
    (conflictCount ? '<span class="stat"><span class="stat-val stat-conflict">'+conflictCount+'</span> conflicts</span>' : '');
}

// -- Cheat sheet --
function buildCheatSheet() {
  const cs = document.getElementById('cheatSheet');
  cs.innerHTML = '';
  const catMap = {};
  BINDINGS.forEach(b => {
    if (!KEY_ALIASES[b.key]) return;
    if (!catMap[b.category]) catMap[b.category] = [];
    catMap[b.category].push(b);
  });
  Object.entries(catMap).forEach(([cat, binds]) => {
    const sec = document.createElement('div'); sec.className='cs-category';
    const h = document.createElement('h3'); h.textContent=cat; sec.appendChild(h);
    binds.forEach(b => {
      const row = document.createElement('div'); row.className='cs-item';
      const modStr = b.mods ? (MOD_LABELS[b.mods]||b.mods)+' + ' : '';
      row.innerHTML = '<span class="cs-keys" style="color:'+(MOD_COLORS[b.mods]||'var(--mod-bare)')+'">'+esc(modStr+b.key.toUpperCase())+'</span><span class="cs-desc">'+esc(b.desc)+'</span>';
      sec.appendChild(row);
    });
    cs.appendChild(sec);
  });
}

// -- View toggle --
const viewToggle = document.getElementById('viewToggle');
const mainView = document.getElementById('mainView');
const cheatSheet = document.getElementById('cheatSheet');

function applyView() {
  if (activeView === 'cheatsheet') {
    mainView.style.display = 'none';
    cheatSheet.style.display = '';
    viewToggle.textContent = 'Keyboard View';
    viewToggle.classList.add('active');
    buildCheatSheet();
  } else {
    mainView.style.display = '';
    cheatSheet.style.display = 'none';
    viewToggle.textContent = 'List View';
    viewToggle.classList.remove('active');
    setTimeout(scaleKeyboard, 10);
  }
}

viewToggle.addEventListener('click', () => {
  activeView = activeView === 'keyboard' ? 'cheatsheet' : 'keyboard';
  applyView();
  saveState();
});

// -- Init --
loadState();
applyView();
buildStats();
refresh();
setTimeout(scaleKeyboard, 50);
</script>
</body>
</html>
"""

if __name__ == "__main__":
    main()
