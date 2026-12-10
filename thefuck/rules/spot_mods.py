# thefuck rule: `spot mods allow firwll` -> `spot mods allow firewall`.
# spot answers a mod name it does not know with "there is no init.lua in
# <mods dir>/<name>"; offer the mods that are installed and are close to it.
import os
from difflib import get_close_matches

from thefuck.utils import for_app

NO_INIT = "there is no init.lua in "


def _mods_dir(output):
    line = next((l for l in output.splitlines() if NO_INIT in l), "")
    path = line.split(NO_INIT, 1)[1].split(":")[0].strip() if line else ""
    return os.path.dirname(path), os.path.basename(path)


@for_app("spot")
def match(command):
    return NO_INIT in command.output


def get_new_command(command):
    directory, wrong = _mods_dir(command.output)
    try:
        installed = sorted(
            d for d in os.listdir(directory) if os.path.isfile(os.path.join(directory, d, "init.lua"))
        )
    except OSError:
        return []
    close = get_close_matches(wrong, installed, n=3, cutoff=0.5)
    parts = command.script_parts
    return [" ".join(m if p == wrong else p for p in parts) for m in close]
