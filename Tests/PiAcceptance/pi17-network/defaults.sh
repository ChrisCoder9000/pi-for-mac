#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/pi-startup.XXXXXX")
trap 'rm -rf "$work"' EXIT
xcrun swiftc Sources/Cra/App/PiEngineDefaults.swift Tests/PiAcceptance/pi17-network/Defaults.swift -o "$work/check"
"$work/check" "${CRA_APP:-$PWD/build/Pi.app}"
