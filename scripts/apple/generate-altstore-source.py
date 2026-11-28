#!/usr/bin/env python3
"""Create an AltStore Classic source JSON, keeping prior versions available."""

from __future__ import annotations

import argparse
import json
import re
from datetime import datetime, timezone
from pathlib import Path
from urllib.parse import quote


APPLE_ROOT = Path(__file__).resolve().parents[2] / "apple"
TEMPLATE_PATH = APPLE_ROOT / "Config" / "altstore-source.json"
APP_BUNDLE_ID = "com.devs4fun.sonido"
MIN_IOS_VERSION = "27.2"


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", required=True, help="Version tag, for example v1.2.3")
    parser.add_argument("--build-number", required=True, type=int)
    parser.add_argument("--repository", required=True, help="GitHub owner/repository")
    parser.add_argument("--ipa", required=True, type=Path, help="Built iOS IPA")
    parser.add_argument("--changelog", required=True, type=Path)
    parser.add_argument(
        "--previous-source",
        required=True,
        type=Path,
        help="Previous release's source JSON (or the empty template for the first release)",
    )
    parser.add_argument("--output", required=True, type=Path)
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    match = re.fullmatch(r"v(\d+\.\d+\.\d+)", args.tag)
    if match is None:
        raise SystemExit("tag must use vMAJOR.MINOR.PATCH format")
    if args.build_number < 1:
        raise SystemExit("build number must be positive")
    if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", args.repository):
        raise SystemExit("repository must use owner/repository format")
    if not args.ipa.is_file():
        raise SystemExit(f"iOS IPA does not exist: {args.ipa}")

    source = json.loads(TEMPLATE_PATH.read_text(encoding="utf-8"))
    app = next(
        (entry for entry in source["apps"] if entry["bundleIdentifier"] == APP_BUNDLE_ID),
        None,
    )
    if app is None:
        raise SystemExit(f"source template is missing app {APP_BUNDLE_ID}")

    previous_source = json.loads(args.previous_source.read_text(encoding="utf-8"))
    previous_app = next(
        (
            entry
            for entry in previous_source.get("apps", [])
            if entry.get("bundleIdentifier") == APP_BUNDLE_ID
        ),
        None,
    )
    if previous_app is None:
        raise SystemExit(f"previous source is missing app {APP_BUNDLE_ID}")
    previous_versions = previous_app.get("versions", [])
    if not isinstance(previous_versions, list):
        raise SystemExit("previous source app versions must be an array")

    changelog_lines = args.changelog.read_text(encoding="utf-8").strip().splitlines()
    if changelog_lines and changelog_lines[0].startswith("# "):
        changelog_lines.pop(0)
    while changelog_lines and not changelog_lines[0].strip():
        changelog_lines.pop(0)
    if changelog_lines and changelog_lines[0].startswith("Changes "):
        changelog_lines.pop(0)
    while changelog_lines and not changelog_lines[0].strip():
        changelog_lines.pop(0)
    release_description = "\n".join(changelog_lines).strip() or "Initial release."

    version = match.group(1)
    ipa_name = args.ipa.name
    download_url = (
        f"https://github.com/{args.repository}/releases/download/"
        f"{quote(args.tag, safe='')}/{quote(ipa_name, safe='')}"
    )
    current_version = {
        "version": version,
        "buildVersion": str(args.build_number),
        "date": datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z"),
        "localizedDescription": release_description,
        "downloadURL": download_url,
        "size": args.ipa.stat().st_size,
        "minOSVersion": MIN_IOS_VERSION,
    }
    app["versions"] = [current_version, *previous_versions]

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Generated {args.output}")


if __name__ == "__main__":
    main()
