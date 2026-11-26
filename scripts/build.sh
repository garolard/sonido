#!/usr/bin/env bash
# Usage: scripts/build.sh [ios|tv|all]   (default: all)
# Builds for the simulator, ad-hoc signed ("Sign to Run Locally") so the Keychain works.
# Output trimmed to errors/warnings.
set -euo pipefail
cd "$(dirname "$0")/.."

build() {
  local scheme=$1 platform=$2
  echo "▸ $scheme ($platform)"
  set +e
  xcodebuild -project Sonido.xcodeproj -scheme "$scheme" \
    -destination "generic/platform=$platform" \
    -derivedDataPath build/dd build CODE_SIGN_IDENTITY=- 2>&1 \
    | grep -E "error:|warning:|\*\* BUILD" | grep -v appintentsmetadataprocessor | sort -u
  local status=${PIPESTATUS[0]}
  set -e
  return "$status"
}

case "${1:-all}" in
  ios) build Sonido "iOS Simulator" ;;
  tv)  build SonidoTV "tvOS Simulator" ;;
  all) build Sonido "iOS Simulator" && build SonidoTV "tvOS Simulator" ;;
  *)   echo "usage: $0 [ios|tv|all]"; exit 2 ;;
esac
