#!/bin/bash
# Use the synthetic local PDFs produced by browser.sh export. No print jobs.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
case "${2:-export}" in export|drop) ;; *) exit 2 ;; esac
log="$1/build/scenarios/pi17-page-${2:-export}/cra.log"
test -s "$log"
work=$(mktemp -d "${TMPDIR:-/tmp}/pi-panel.XXXXXX")
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/"
xcrun swiftc -swift-version 5 "$suite/PDF.swift" -o "$work/check"
python3 -IS - "$work/check" "$log" --cancel <<'PY'
import subprocess, sys
subprocess.run(sys.argv[1:], timeout=20, check=True)
PY
