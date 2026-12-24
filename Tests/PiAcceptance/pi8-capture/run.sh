#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
cd "$here/../../.."
mkdir -p build
work=$(mktemp -d "$PWD/build/pi8-capture.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
cp "$here/Extent.in" "$work/main.swift"
swiftc -swift-version 5 Sources/Cra/Services/PiPageExtent.swift "$work/main.swift" -o "$work/extent"
"$work/extent"
swiftc -swift-version 5 "$here/inspect.swift" -o "$work/inspect"
if [ "$#" -gt 0 ] && [ "$1" = --browser ];then
  bash test-local.sh pi-long-page
  "$work/inspect"
  bash test-local.sh pi-opaque-frame
fi
