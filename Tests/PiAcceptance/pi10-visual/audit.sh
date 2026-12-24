#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
test -n "${1:-}" && test -d "$1"
work="$(cd "$1" && pwd -P)"
mkdir -p "$work/home" "$work/temp"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
xcrun swiftc -O "$suite/Visual.swift" -o "$work/audit"
"$work/audit" "$suite/Preview9.json" "$work" | tee "$work/supplemental.log"
