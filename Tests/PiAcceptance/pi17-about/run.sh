#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
tmp="$(mktemp -d /tmp/pi-about.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
out="${1:-$PWD/build/pi17-about}"
mkdir -p "$out" "$tmp/home"
app="${CRA_APP:-$PWD/build/Pi.app}"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home"
xcrun swiftc -parse-as-library "${CRACORE[@]}" Sources/Cra/UI/Windows/PiAboutPanel.swift Tests/PiAcceptance/pi17-about/Check.swift -o "$tmp/check"
"$tmp/check" "$app" "$out"
