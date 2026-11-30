#!/usr/bin/env bash
# Usage: scripts/format.sh [apple|android|all]   (default: all)
# apple: swift-format in place, and canonicalises the Xcode project file.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
cd "$ROOT"

apple() {
  swift format --in-place --recursive --parallel \
    apple/Sonido apple/SonidoTV apple/Packages/SonidoKit/Sources apple/Packages/SonidoKit/Tests
  xcrun xcprojformatter --update "$XCODEPROJ"
}
android() {
  has_android || no_android
  echo "no Android formatter configured yet" >&2
}

case "${1:-all}" in
  apple) apple ;;
  android) android ;;
  all) apple && { ! has_android || android; } ;;
  *) echo "usage: $0 [apple|android|all]"; exit 2 ;;
esac
