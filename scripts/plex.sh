#!/usr/bin/env bash
# Query the dev Plex server with credentials from dev.env (gitignored).
# Usage: scripts/plex.sh /library/sections            → pretty JSON to stdout
#        scripts/plex.sh /library/sections sections   → also saves fixture
#                                                      Packages/SonidoKit/Tests/SonidoKitTests/Fixtures/sections.json
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f dev.env ]] || { echo "missing dev.env (see Config/Secrets.example.env)"; exit 1; }
set -a; source dev.env; set +a
PLEX_URL=${PLEX_LAN_URL:?PLEX_LAN_URL not set in dev.env}
[[ $PLEX_URL == http* ]] || PLEX_URL="http://$PLEX_URL"
path=${1:?path required, e.g. /library/sections}
out=$(curl -fsS -H "Accept: application/json" \
  -H "X-Plex-Token: $PLEX_TOKEN" \
  -H "X-Plex-Client-Identifier: sonido-dev" \
  -H "X-Plex-Product: Sonido" \
  "$PLEX_URL$path" | python3 -m json.tool)
echo "$out"
if [[ -n "${2:-}" ]]; then
  # The repo is public: strip the token, ids, names, addresses and file paths before saving.
  echo "$out" | python3 -I scripts/redact-fixture.py > "Packages/SonidoKit/Tests/SonidoKitTests/Fixtures/$2.json"
  echo "saved fixture: $2.json" >&2
fi
