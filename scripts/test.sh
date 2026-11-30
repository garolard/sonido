#!/usr/bin/env bash
# Usage: scripts/test.sh [apple|android|all] [extra args]   (default: all)
# apple: SonidoKit tests natively on macOS via `swift test` (fast, no simulator).
# android: JVM unit tests via Gradle, once android/ has a Gradle project.
# Extra args go to the platform's runner, e.g. scripts/test.sh apple --filter PlexClient.
set -euo pipefail
source "$(dirname "$0")/lib.sh"

platform=all
case "${1:-}" in
  apple|android|all) platform=$1; shift ;;
  -*|"") ;;
  *) echo "usage: $0 [apple|android|all] [extra args]"; exit 2 ;;
esac

apple() { (cd "$SONIDOKIT" && swift test "$@"); }
android() {
  has_android || no_android
  (cd "$ANDROID" && ./gradlew test "$@")
}

case "$platform" in
  apple) apple "$@" ;;
  android) android "$@" ;;
  all)
    if [[ $# -gt 0 ]]; then echo "extra args need a platform: $0 apple|android ..." >&2; exit 2; fi
    apple && { ! has_android || android; }
    ;;
esac
