#!/bin/bash
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
cd "$here/../../.."
root="${PI_TEST_ROOT:-$PWD/build}"
mkdir -p "$root"
work="$(mktemp -d "$(cd "$root" && pwd -P)/pi10-policy.XXXXXX")"
mkdir -p "$work/home" "$work/temp"
export HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/temp/"
source scripts/harness-cracore.sh
swiftc -parse-as-library "${CRACORE[@]}" "$here/Policy.swift" -o "$work/check"
"$work/check"
