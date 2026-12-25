#!/bin/bash
# Compile just the policy. No browser, profile, signing key, or network access.
set -euo pipefail
cd "$(dirname "$0")/../../.."
bash scripts/test-pi-isolation.sh
work="$(mktemp -d /private/tmp/pi13-update.XXXXXXXX)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home" "$work/data" "$work/run/Pi.app/Contents/Resources"
touch "$work/commands"
xcrun swiftc Sources/Cra/Services/PiUpdatePolicy.swift Tests/PiAcceptance/pi13-policy/main.swift -o "$work/check"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" "$work/check" "$work"
