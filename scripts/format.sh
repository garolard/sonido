#!/usr/bin/env bash
# Formats Swift sources in place with the toolchain's swift-format,
# and canonicalises the Xcode project file.
set -euo pipefail
cd "$(dirname "$0")/.."
swift format --in-place --recursive --parallel Sonido SonidoTV Packages/SonidoKit/Sources Packages/SonidoKit/Tests
xcrun xcprojformatter --update Sonido.xcodeproj
