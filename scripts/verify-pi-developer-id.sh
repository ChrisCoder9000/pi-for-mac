#!/bin/bash
# Verify a Pi distribution build before submission or after stapling. No ticket is
# required here. The release driver validates the stapled ticket separately.
set -euo pipefail
# Only macOS tools and the developer tools' Python standard library are needed.
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { echo "Pi Developer ID verification failed: $*" >&2; exit 1; }
[[ $# == 1 && -d "$1" ]] || fail "Usage: $0 path/to/Pi.app"
[[ "${PI_DEVELOPER_ID_SHA1:-}" =~ ^[0-9a-fA-F]{40}$ ]] ||
    fail "Set PI_DEVELOPER_ID_SHA1 to the 40 hex digits of a Developer ID Application certificate."
app="$(cd "$1" && pwd -P)"
[[ "${app##*/}" == Pi.app ]] || fail "Expected Pi.app"
cd "$(dirname "$0")/.."

# Match the DMG packager's Apple Developer ID Application requirement (TN3127).
requirement='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
requirement+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
requirement+=" and certificate leaf = H\"$PI_DEVELOPER_ID_SHA1\""
codesign --verify --deep --strict -R="$requirement and identifier \"local.pi.desktop\"" "$app"
scripts/test-pi-isolation.sh "$app/Contents/Info.plist"
python3 scripts/verify-pi-storage.py --policy preview "$app"

# --deep alone can miss standalone binaries such as Chromium's dylibs. Check the
# certificate, timestamp and runtime on each, including Sparkle and its helpers.
python3 -I - "$app" "$requirement" <<'PY'
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

app, requirement = Path(sys.argv[1]), sys.argv[2]
files = subprocess.check_output(["scripts/macho-files.sh", app]).split(b"\0")
binaries = [Path(os.fsdecode(f)) for f in files if f]
if app / "Contents/MacOS/Pi" not in binaries:
    sys.exit("Pi Developer ID verification failed: main executable missing from Mach-O scan")
for path in binaries:
    def fail(reason):
        sys.exit(f"Pi Developer ID verification failed for {path.relative_to(app)}: {reason}")

    if subprocess.run(["codesign", "--verify", "--strict", "-R=" + requirement, path]).returncode:
        fail("invalid signature or unexpected certificate")
    # Pi ships only arm64. Reject extra slices whose flags or entitlements might differ.
    if subprocess.check_output(["lipo", "-archs", path]).strip() != b"arm64":
        fail("expected arm64 only")
    details = subprocess.run(["codesign", "-d", "--verbose=4", "--entitlements", "-", "--xml", path],
                             capture_output=True)
    if details.returncode:
        fail("could not read signature")
    flags = re.search(rb"^CodeDirectory .*? flags=(0x[0-9a-fA-F]+)", details.stderr, re.MULTILINE)
    if not flags or not (int(flags[1], 16) & 0x10000):  # CS_RUNTIME
        fail("hardened runtime is disabled")
    if not re.search(rb"^Timestamp=\S", details.stderr, re.MULTILINE):
        fail("missing secure timestamp")
    claims = plistlib.loads(details.stdout) if details.stdout else {}
    if "com.apple.security.get-task-allow" in claims or "get-task-allow" in claims:
        fail("debugging entitlement is present")
print(f"Verified pinned Developer ID signatures, hardened runtime and timestamps on {len(binaries)} Mach-O files")
PY
scripts/check-hardened-runtime.sh "$app"
