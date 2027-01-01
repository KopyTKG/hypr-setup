#!/usr/bin/env python3
"""Your own Twitch channel, for the twitch.toml widget.

    twitch.py login      # once, in a terminal
    twitch.py logout
    twitch.py status | viewers | uptime | title | category | followers | subs

Register an application at https://dev.twitch.tv/console/apps with client type
"Public" and any redirect URL (http://localhost), and give `login` its client ID.
There is no client secret: Twitch's device code flow has you confirm a code in
the browser. The tokens are kept in the keyring, never in this repository.
"""

import fcntl
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timezone

KEY = ("service", "hypr-setup-twitch")
SCOPES = "moderator:read:followers channel:read:subscriptions"
AUTH = "https://id.twitch.tv/oauth2/"
API = "https://api.twitch.tv/helix/"
RUNTIME = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
CACHE = os.path.join(RUNTIME, "twitch-widget.json")
TTL = 25  # seconds; every row of the widget reads the same answer


def load():
    found = subprocess.run(["secret-tool", "lookup", *KEY], capture_output=True, text=True)
    return json.loads(found.stdout) if found.returncode == 0 and found.stdout else None


def save(account):
    subprocess.run(["secret-tool", "store", "--label=Twitch widget", *KEY],
                   input=json.dumps(account), text=True, check=True)


def request(url, data=None, headers=None):
    body = urllib.parse.urlencode(data).encode() if data else None
    with urllib.request.urlopen(urllib.request.Request(url, body, headers or {}), timeout=10) as answer:
        return json.load(answer)


def refresh(account):
    # Twitch gives a public client a new refresh token each time and drops the old one.
    new = request(AUTH + "token", {"client_id": account["client_id"], "grant_type": "refresh_token",
                                   "refresh_token": account["refresh_token"]})
    account.update(access_token=new["access_token"], refresh_token=new["refresh_token"])
    save(account)


def get(account, path, **query):
    url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
    for again in (True, False):
        headers = {"Client-Id": account["client_id"], "Authorization": "Bearer " + account["access_token"]}
        try:
            return request(url, headers=headers)
        except urllib.error.HTTPError as error:
            if error.code != 401 or not again:
                raise
            refresh(account)


def fetch():
    account = load()
    if not account:
        return {"error": "not logged in"}
    me = get(account, "users")["data"][0]["id"]
    stream = get(account, "streams", user_id=me)["data"]
    channel = get(account, "channels", broadcaster_id=me)["data"][0]
    info = {
        "live": bool(stream),
        "viewers": stream[0]["viewer_count"] if stream else None,
        "started": stream[0]["started_at"] if stream else None,
        "title": channel["title"],
        "category": channel["game_name"],
        "followers": get(account, "channels/followers", broadcaster_id=me)["total"],
    }
    try:
        info["subs"] = get(account, "subscriptions", broadcaster_id=me, first=1)["total"]
    except urllib.error.HTTPError:  # only affiliates and partners have subscribers
        info["subs"] = None
    return info


def read():
    # One lock, so that rows read together ask Twitch once and refresh the token once.
    with open(CACHE + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            if time.time() - os.path.getmtime(CACHE) < TTL:
                with open(CACHE) as cached:
                    return json.load(cached)
        except (OSError, ValueError):
            pass
        try:
            info = fetch()
        except urllib.error.HTTPError as error:
            info = {"error": "log in again" if error.code in (400, 401) else f"Twitch: {error.code}"}
        except (urllib.error.URLError, TimeoutError):
            info = {"error": "no connection"}
        with open(CACHE, "w") as cached:
            json.dump(info, cached)
        return info


def login():
    client_id = input("Client ID: ").strip()
    device = request(AUTH + "device", {"client_id": client_id, "scopes": SCOPES})
    print(f"Open {device['verification_uri']} and confirm the code {device['user_code']}")
    subprocess.Popen(["xdg-open", device["verification_uri"]],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    deadline = time.time() + device["expires_in"]
    while time.time() < deadline:
        time.sleep(device.get("interval", 5))
        try:
            token = request(AUTH + "token", {
                "client_id": client_id, "scopes": SCOPES, "device_code": device["device_code"],
                "grant_type": "urn:ietf:params:oauth:grant-type:device_code"})
        except urllib.error.HTTPError as error:
            if b"authorization_pending" in error.read():
                continue
            raise
        save({"client_id": client_id, "access_token": token["access_token"],
              "refresh_token": token["refresh_token"]})
        forget_cache()
        print("Logged in.")
        return
    sys.exit("The code expired; run login again.")


def forget_cache():
    try:
        os.remove(CACHE)
    except FileNotFoundError:
        pass


def show(name):
    info = read()
    if "error" in info:
        if name == "status":
            print(info["error"])
            return
        sys.exit(info["error"])
    if name == "status":
        print("LIVE" if info["live"] else "offline")
    elif name == "uptime":
        if not info["started"]:
            print("")
            return
        started = datetime.fromisoformat(info["started"].replace("Z", "+00:00"))
        minutes = int((datetime.now(timezone.utc) - started).total_seconds() // 60)
        print(f"{minutes // 60}:{minutes % 60:02d}")
    elif info.get(name) is None:
        # Offline viewers are a gap in the graph; a channel without subs shows a dash.
        if name == "viewers":
            sys.exit(1)
        print("")
    else:
        print(info[name])


if __name__ == "__main__":
    command = sys.argv[1] if len(sys.argv) > 1 else ""
    if command == "login":
        login()
    elif command == "logout":
        subprocess.run(["secret-tool", "clear", *KEY])
        forget_cache()
    elif command in ("status", "viewers", "uptime", "title", "category", "followers", "subs"):
        show(command)
    else:
        sys.exit(__doc__)
