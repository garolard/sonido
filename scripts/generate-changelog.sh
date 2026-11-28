#!/usr/bin/env bash
# Generate release notes from commits since the nearest previous vMAJOR.MINOR.PATCH tag.
# Usage: scripts/generate-changelog.sh <tag> <output-file>
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <tag> <output-file>" >&2
  exit 2
fi

tag=$1
output_file=$2

if ! git rev-parse --verify --quiet "$tag^{commit}" >/dev/null; then
  echo "tag does not resolve to a commit: $tag" >&2
  exit 2
fi

previous_tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*.[0-9]*.[0-9]*' "$tag^" 2>/dev/null || true)

{
  echo "# Sonido $tag"
  echo
  if [[ -n "$previous_tag" ]]; then
    echo "Changes since $previous_tag:"
    echo
    git log --pretty=format:'- %s (%h)' "$previous_tag..$tag"
  else
    echo "Changes included in the first tagged release:"
    echo
    git log --pretty=format:'- %s (%h)' "$tag"
  fi
  echo
} > "$output_file"

echo "Generated $output_file"
