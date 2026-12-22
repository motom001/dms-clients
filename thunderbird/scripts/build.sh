#!/usr/bin/env bash
# Builds dist/ablago-thunderbird-<version>.xpi: the folder extension/ as it is, zipped. Nothing is compiled, bundled or
# downloaded. Same source, same bytes: fixed order and times.
set -euo pipefail
cd "$(dirname "$0")/.."
version="$(sed -nE 's/^  "version": "([0-9.]+)",$/\1/p' extension/manifest.json)"
target="$PWD/dist/ablago-thunderbird-$version.xpi"
mkdir -p dist
rm -f "$target"
copy="$(mktemp -d)"
trap 'rm -rf "$copy"' EXIT
cp -R extension/. "$copy"
find "$copy" -type d -exec chmod 755 {} +
find "$copy" -type f -exec chmod 644 {} +
find "$copy" -exec env TZ=UTC touch -t 202601010000 {} +
cd "$copy"
find . -type f | LC_ALL=C sort | TZ=UTC zip -X -q "$target" -@
echo "$target"
