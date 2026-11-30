# Shared paths for the scripts. Source it: `source "$(dirname "$0")/lib.sh"` (from scripts/)
# or `source "$(dirname "$0")/../lib.sh"` (from scripts/apple/).
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
APPLE="$ROOT/apple"
ANDROID="$ROOT/android"
XCODEPROJ="$APPLE/Sonido.xcodeproj"
SONIDOKIT="$APPLE/Packages/SonidoKit"
FIXTURES="$SONIDOKIT/Tests/SonidoKitTests/Fixtures"

# True once android/ holds a Gradle project.
has_android() { [[ -x "$ANDROID/gradlew" ]]; }

no_android() {
  echo "android/ has no Gradle project yet" >&2
  return 2
}
