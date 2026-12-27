#!/bin/bash
# Sets APP_VERSION and increments BUILD_VERSION in scripts/build.sh.
# Usage: scripts/bump_version.sh 1.0.1
set -euo pipefail

NEW="${1:?Usage: scripts/bump_version.sh <major.minor.patch>}"
if [[ ! "$NEW" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Version must look like 1.2.3" >&2
  exit 1
fi

FILE="$(cd "$(dirname "$0")" && pwd)/build.sh"
read -r _ build < <("$FILE" --version)
sed -i '' \
  -e "s/^APP_VERSION=\".*\"/APP_VERSION=\"$NEW\"/" \
  -e "s/^BUILD_VERSION=\".*\"/BUILD_VERSION=\"$((build + 1))\"/" \
  "$FILE"
"$FILE" --version
