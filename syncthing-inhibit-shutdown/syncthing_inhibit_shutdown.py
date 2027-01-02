#!/usr/bin/env python3
import json
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET

CONFIG = sys.argv[1]
GUI = sys.argv[2]
SYNCING = {"sync-waiting", "sync-preparing", "syncing"}


def get(path, **query):
    key = ET.parse(CONFIG).findtext("gui/apikey")
    url = GUI + path + ("?" + urllib.parse.urlencode(query) if query else "")
    req = urllib.request.Request(url, headers={"X-API-Key": key})
    with urllib.request.urlopen(req) as resp:
        return json.load(resp)


def reasons():
    found = []
    for folder in get("/rest/config/folders"):
        if folder["paused"]:
            continue
        state = get("/rest/db/status", folder=folder["id"])["state"]
        if state in SYNCING:
            found.append(f"folder {folder['id']}: state={state}")
    for device, conn in get("/rest/system/connections")["connections"].items():
        if not conn["connected"]:
            continue
        need = get("/rest/db/completion", device=device)["needBytes"]
        if need > 0:
            found.append(f"device {device}: needBytes={need}")
    return found


inhibitor = None
try:
    while True:
        busy = reasons()
        if busy and inhibitor is None:
            print("inhibit: " + "; ".join(busy), flush=True)
            inhibitor = subprocess.Popen(
                [
                    "systemd-inhibit",
                    "--what=shutdown:sleep",
                    "--who=syncthing-inhibit-shutdown",
                    "--why=Syncthing is syncing",
                    "sleep",
                    "infinity",
                ]
            )
        elif not busy and inhibitor is not None:
            print("don't inhibit", flush=True)
            inhibitor.terminate()
            inhibitor.wait()
            inhibitor = None
        time.sleep(600)
finally:
    if inhibitor is not None:
        inhibitor.terminate()
