#!/usr/bin/env bash
# Runs SonidoKit unit tests natively on macOS (fast, no simulator).
# Extra args go to `swift test`, e.g. scripts/test.sh --filter PlexClient
set -euo pipefail
cd "$(dirname "$0")/../Packages/SonidoKit"
swift test "$@"
