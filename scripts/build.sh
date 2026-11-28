#!/usr/bin/env bash
# Usage: scripts/build.sh [ios|tv|apple|android|all]   (default: all)
# Apple: simulator builds, ad-hoc signed ("Sign to Run Locally") so the Keychain works.
# all: every platform that exists (Android once android/ has a Gradle project).
# Output trimmed to errors/warnings.
set -euo pipefail
source "$(dirname "$0")/lib.sh"
cd "$ROOT"

build_apple() {
  local scheme=$1 platform=$2
  echo "▸ $scheme ($platform)"
  set +e
  xcodebuild -project "$XCODEPROJ" -scheme "$scheme" \
    -destination "generic/platform=$platform" \
    -derivedDataPath build/dd build CODE_SIGN_IDENTITY=- 2>&1 \
    | grep -E "error:|warning:|\*\* BUILD" | grep -v appintentsmetadataprocessor | sort -u
  local status=${PIPESTATUS[0]}
  set -e
  return "$status"
}

ios() { build_apple Sonido "iOS Simulator"; }
tv() { build_apple SonidoTV "tvOS Simulator"; }
apple() { ios && tv; }
android() {
  has_android || no_android
  echo "▸ android"
  (cd "$ANDROID" && ./gradlew --quiet assembleDebug)
}

case "${1:-all}" in
  ios) ios ;;
  tv) tv ;;
  apple) apple ;;
  android) android ;;
  all) apple && { ! has_android || android; } ;;
  *) echo "usage: $0 [ios|tv|apple|android|all]"; exit 2 ;;
esac
