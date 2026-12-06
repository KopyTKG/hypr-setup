# keybind-legend (vendored)

SUPER+F1: Hyprland's binds drawn on a keyboard, in the browser. It reads
`~/.config/hypr/hyprland.lua` (and what it `require`s) without running it, writes
`~/.cache/hypr/keybind-legend.html` and opens it with `xdg-open`. Section comments in
the bind files (`-- ==== Windows ====`) are its categories.

- Upstream: https://codeberg.org/enoki/keybind-legend (MIT, see LICENSE)
- Copy of commit `382eee6e1edc257216ec121ae0d2a4f6d63dbc9f` (2026-10-29); no AUR package.
- `install.sh` links `keybind-legend.py` to `~/.local/bin/keybind-legend`.

## Local change

A bind made through a local helper (`local function bind(...) hl.bind(...) end`, as
every bind file here does) took its section from the line of the `hl.bind` inside the
helper, above every section header, so it landed in General. Now (`section_line` and
`call_sites` in `LuaInterp`) a bind's section is found from the innermost call outwards:
a function with no section header inside it defers to the line that called it, in the
same file; one with its own headers keeps them. Upstream's 32 tests pass with it. Worth
sending upstream; until then, keep it when updating:

```sh
diff -u <(git -C /path/to/upstream show 382eee6:keybind-legend.py) vendor/keybind-legend/keybind-legend.py
```
