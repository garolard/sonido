#!/usr/bin/env bash
# Runs the live tests against plex.tv and the dev server (read-only), using dev.env.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f dev.env ]] || { echo "missing dev.env"; exit 1; }
set -a; source dev.env; set +a
cd Packages/SonidoKit
PLEX_TOKEN="$PLEX_TOKEN" swift test --filter LiveServerTests "$@"
