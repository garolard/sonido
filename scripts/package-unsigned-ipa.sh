#!/usr/bin/env bash
# Archive an iOS or tvOS app without a signing identity and wrap it as an IPA.
# Usage: scripts/package-unsigned-ipa.sh <scheme> <platform> <app-name> <version> <build-number> <output-dir>
set -euo pipefail

if [[ $# -ne 6 ]]; then
  echo "usage: $0 <scheme> <platform> <app-name> <version> <build-number> <output-dir>" >&2
  exit 2
fi

scheme=$1
platform=$2
app_name=$3
version=$4
build_number=$5
output_dir=$6
repo_root=$(cd "$(dirname "$0")/.." && pwd)

case "$platform" in
  iOS|tvOS) ;;
  *) echo "platform must be iOS or tvOS" >&2; exit 2 ;;
esac

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "version must use MAJOR.MINOR.PATCH format" >&2
  exit 2
fi

if [[ ! "$build_number" =~ ^[0-9]+$ ]]; then
  echo "build number must be numeric" >&2
  exit 2
fi

mkdir -p "$output_dir"
output_dir=$(cd "$output_dir" && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/sonido-ipa.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT

archive_path="$work_dir/$app_name.xcarchive"
ipa_path="$output_dir/Sonido-$version-$platform.ipa"

cd "$repo_root"
xcodebuild \
  -project Sonido.xcodeproj \
  -scheme "$scheme" \
  -configuration Release \
  -destination "generic/platform=$platform" \
  -archivePath "$archive_path" \
  -derivedDataPath "$work_dir/DerivedData" \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$build_number" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  archive

archive_app="$archive_path/Products/Applications/$app_name.app"
if [[ ! -d "$archive_app" ]]; then
  echo "archive did not contain $archive_app" >&2
  exit 1
fi

if codesign -dv "$archive_app" >/dev/null 2>&1; then
  echo "archive unexpectedly contains a signed app; expected an unsigned IPA" >&2
  exit 1
fi

staging_dir="$work_dir/staging"
mkdir -p "$staging_dir/Payload"
ditto "$archive_app" "$staging_dir/Payload/$app_name.app"

if [[ -e "$staging_dir/Payload/$app_name.app/embedded.mobileprovision" ]]; then
  echo "unsigned archive unexpectedly contains an embedded provisioning profile" >&2
  exit 1
fi

(
  cd "$staging_dir"
  ditto -c -k --sequesterRsrc --keepParent Payload "$ipa_path"
)

echo "Created unsigned IPA: $ipa_path"
