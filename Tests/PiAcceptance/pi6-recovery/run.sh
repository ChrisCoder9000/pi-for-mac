#!/bin/bash
# Stops only the uniquely named fixture renderer inside this QA Pi process.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
root="$(cd "$here/../../.." && pwd -P)"
app="$(cd "${CRA_APP:-$root/build/Pi.app}" && pwd -P)"
mkdir -p "$root/build/pi-qa"
scratch="$(mktemp -d "$root/build/pi-qa/renderer.XXXXXXXX")"
cp "$here"/{recover,audit}.py "$scratch/"
cd "$scratch"
python3 -I -S recover.py "$app" | tee session.log
name="$(awk '/^Synthetic directory / {print $3; exit}' session.log)"
python3 -I -S audit.py "$name"
