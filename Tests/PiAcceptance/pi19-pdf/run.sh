#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
if [ "$#" -ne 1 ] || [ ! -f "$1" ]; then
    echo "Expected the synthetic pi17-page-export or pi17-page-drop cra.log" >&2
    exit 64
fi
root="$(mktemp -d "${TMPDIR:-/tmp}/pi-file-only-XXXXXXXX")"
trap 'rm -rf "$root"' EXIT
mkdir "$root/tmp"
export HOME="$root" CFFIXED_USER_HOME="$root" TMPDIR="$root/tmp/" PI_PRINT_FIXTURE="$root"
xcrun clang -fobjc-arc -Wall -Wextra -framework AppKit -framework ApplicationServices -framework PDFKit \
    "$here/FileDestination.m" -o "$root/verify"
"$root/verify" "$1"
