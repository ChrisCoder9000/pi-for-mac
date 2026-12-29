#!/bin/bash
# Read-only probe. Use a throwaway bundle identifier and home. No browser process,
# Keychain, update download or application replacement. The feed must match byte for byte.
# Usage: bash Tests/PiAcceptance/pi13-published/run.sh arm64.xml [path/to/stapled/Pi.app]
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="${2:-${CRA_APP:-$PWD/build/Pi.app}}"
plist="$app/Contents/Info.plist"
feed="${1:?Pass the signed arm64.xml}"
endpoint=$(plutil -extract SUFeedURL raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
tmp=$(mktemp -d "${TMPDIR:-/tmp}/pi-feed-check.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
bash scripts/test-pi-isolation.sh "$plist"
curl -fsS --max-time 30 "$endpoint" > "$tmp/live.xml"
cmp "$feed" "$tmp/live.xml"
xcrun swiftc -swift-version 5 Tests/UpdateFeedCheck.swift -F vendor/sparkle -framework Sparkle \
  -Xlinker -rpath -Xlinker "$PWD/vendor/sparkle" -o "$tmp/feedcheck"
# Keep the first Sparkle client (Preview 13) and also exercise the immediately
# preceding preview once those are distinct.
modes=(current older)
if [[ "$version" = "0.1.0-pi.21" ]]; then modes+=(published17); fi
if (( 10#${version##*.} > 14 )); then modes+=(previous); fi
for mode in "${modes[@]}"; do
    stub="$tmp/$mode.app"
    mkdir -p "$tmp/home" "$stub/Contents"
    python3 -I -S - "$plist" "$stub" "$mode" <<'PY'
import plistlib,sys,uuid
from pathlib import Path
src,dst,mode = sys.argv[1:]
data = plistlib.loads(Path(src).read_bytes())
data = {k:v for k,v in data.items() if k.startswith("SU") or k in ("CFBundleName", "CFBundleShortVersionString", "CFBundleVersion", "LSMinimumSystemVersion")}
data.update(CFBundleIdentifier="local.pi.feedtest."+uuid.uuid4().hex, SUEnableAutomaticChecks=False, SUAutomaticallyUpdate=False)
if mode!="current":
    prefix, preview = data["CFBundleShortVersionString"].rsplit(".", 1)
    client = "0.1.0-pi.13" if mode=="older" else f"{prefix}.{int(preview)-1}"
    if mode == "published17":
        data.update(CFBundleVersion="202612261953", CFBundleShortVersionString="0.1.0-pi.17")
    else:
        data.update(CFBundleVersion=str(int(data["CFBundleVersion"])-1), CFBundleShortVersionString=client)
Path(dst,"Contents","Info.plist").write_bytes(plistlib.dumps(data))
PY
    actual=$(HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/feedcheck" "$stub")
    expected="NONE"
    if [[ "$mode" != current ]]; then expected="FOUND $version $build"; fi
    echo "$mode $actual"
    [[ "$actual" == "$expected" ]]
done
