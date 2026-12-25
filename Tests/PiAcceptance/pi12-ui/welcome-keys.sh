#!/bin/bash
# Dispatch synthetic AppKit key events only to an offscreen Pi welcome panel.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
work="$(mktemp -d "${TMPDIR:-/tmp}/pi12-welcome.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
xcrun swiftc -parse-as-library "$suite/../../../Sources/Cra/UI/Onboarding/PiWelcome.swift" \
    "$suite/WelcomeKeys.swift" -o "$work/welcome-keys"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/" \
    "$work/welcome-keys" -AppleLanguages '(en)' -AppleLocale en_US
