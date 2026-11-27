#!/usr/bin/env python3
"""Redacts a Plex JSON response (stdin) before it is saved as a public test fixture (stdout).

The repo is public, so fixtures must not identify the dev server, its owner or anyone it is
shared with. Removed or replaced:
  - the account token (PLEX_TOKEN) and any accessToken/authToken values
  - server/client machine identifiers and library UUIDs (stable fakes, see below)
  - the server's friendly name, other users' names/emails/ids
  - the dev server's LAN address, public IPv4 addresses, plex.direct hashes
  - filesystem paths of media files and library folders (kept relative: Artist/Album/file)

Fakes are stable: real → fake pairs live in Config/fixture-redactions.local.txt (gitignored, one
`real==>fake` per line, the same format as `git filter-repo --replace-text`), so an id seen in
one fixture gets the same fake in every other fixture.
"""

import ipaddress
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MAP_FILE = ROOT / "Config" / "fixture-redactions.local.txt"

ID_KEYS = {"machineIdentifier", "clientIdentifier", "uuid", "librarySectionUUID"}
KEEP_IDS = {"sonido-dev"}
NAME_KEYS = {"friendlyName"}
PERSON_KEYS = {"username", "email", "sourceTitle", "ownerId", "homeUserId", "userID", "accountID"}
TOKEN_KEYS = {"accessToken", "authToken", "token"}
PATH_KEYS = {"file", "path"}
API_PREFIXES = ("/library", "/:/", "/hubs", "/playlists", "/status", "/photo", "/music", "/data/media")
DOC_NETS = [ipaddress.ip_network(n) for n in ("192.0.2.0/24", "198.51.100.0/24", "203.0.113.0/24")]


def load_map():
    pairs = {}
    if MAP_FILE.exists():
        for line in MAP_FILE.read_text().splitlines():
            if "==>" in line:
                real, fake = line.split("==>", 1)
                pairs[real] = fake
    return pairs


def save_map(pairs):
    MAP_FILE.write_text("".join(f"{real}==>{fake}\n" for real, fake in pairs.items()))


def fake_for(real, pairs, kind):
    if real in pairs:
        return pairs[real]
    n = sum(1 for fake in pairs.values() if fake.startswith(kind)) + 1
    if kind == "id-uuid":
        fake = f"00000000-0000-4000-8000-{100 + n:012d}"
    elif kind == "id-hex":
        fake = f"{0xD0000000 + n:x}".rjust(len(real), "d")
    elif kind == "ip":
        fake = f"198.51.100.{100 + n}"
    else:
        fake = f"{kind}-{n}"
    pairs[real] = fake
    return fake


def relative_media_path(value, key):
    if not value.startswith("/") or value.startswith(API_PREFIXES):
        return value
    keep = 3 if key == "file" else 1
    return "/data/media/" + "/".join(value.rstrip("/").split("/")[-keep:])


def walk(node, pairs):
    if isinstance(node, list):
        return [walk(item, pairs) for item in node]
    if not isinstance(node, dict):
        return node
    out = {}
    for key, value in node.items():
        if isinstance(value, (dict, list)):
            out[key] = walk(value, pairs)
        elif key in TOKEN_KEYS and isinstance(value, str) and value:
            out[key] = f"REDACTED-{key}"
        elif key in ID_KEYS and isinstance(value, str) and value and value not in KEEP_IDS:
            kind = "id-uuid" if re.fullmatch(r"[0-9a-fA-F-]{36}", value) else "id-hex" if re.fullmatch(r"[0-9a-f]+", value) else "id"
            out[key] = fake_for(value, pairs, kind)
        elif key in NAME_KEYS and isinstance(value, str):
            out[key] = pairs.setdefault(value, "Home NAS")
        elif key in PERSON_KEYS and value not in (None, ""):
            out[key] = fake_for(value, pairs, "person") if isinstance(value, str) else 1000001
        elif key in PATH_KEYS and isinstance(value, str):
            out[key] = relative_media_path(value, key)
        else:
            out[key] = value
    return out


def main():
    pairs = load_map()
    token = os.environ.get("PLEX_TOKEN", "")
    lan = re.sub(r"^[a-z]+://", "", os.environ.get("PLEX_LAN_URL", "")).split(":")[0].split("/")[0]
    if lan:
        pairs.setdefault(lan, "192.168.0.10")
        pairs.setdefault(lan.replace(".", "-"), "192-168-0-10")

    text = json.dumps(walk(json.load(sys.stdin), pairs), indent=4)

    if token:
        text = text.replace(token, "REDACTED")
    text = re.sub(r"\b[0-9a-f]{32}(?=\.plex\.direct)", "0123456789abcdef0123456789abcdef", text)

    def public_ip(match):
        raw = match.group(0)
        try:
            ip = ipaddress.ip_address(raw.replace("-", "."))
        except ValueError:
            return raw
        if not ip.is_global or any(ip in net for net in DOC_NETS):
            return raw
        fake = fake_for(str(ip), pairs, "ip")
        return fake if "." in raw else fake.replace(".", "-")

    text = re.sub(r"\b\d{1,3}(?:[.-]\d{1,3}){3}\b", public_ip, text)
    for real, fake in sorted(pairs.items(), key=lambda p: -len(p[0])):
        text = text.replace(real, fake)

    save_map(pairs)
    sys.stdout.write(text + "\n")


if __name__ == "__main__":
    main()
