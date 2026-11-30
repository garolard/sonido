#!/usr/bin/env bash
# Runs the live tests against plex.tv and the dev server (read-only), using dev.env.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
cd "$ROOT"
[[ -f dev.env ]] || { echo "missing dev.env"; exit 1; }
set -a; source dev.env; set +a
cd "$SONIDOKIT"
PLEX_TOKEN="$PLEX_TOKEN" swift test --filter LiveServerTests "$@"
