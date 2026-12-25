#!/bin/bash
# Read-only probe. Use a throwaway bundle identifier and home. No browser process,
# Keychain, update download or application replacement. The feed must match byte for byte.
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="$PWD/build/Pi.app"
plist="$app/Contents/Info.plist"
feed="${1:?Pass the signed arm64.xml}"
endpoint=$(plutil -extract SUFeedURL raw "$plist")
version=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")
tmp=$(mktemp -d "$PWD/build/feed-check.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
bash scripts/test-pi-isolation.sh "$plist"
curl -fsS --max-time 30 "$endpoint" > "$tmp/live.xml"
cmp "$feed" "$tmp/live.xml"
xcrun swiftc -swift-version 5 Tests/UpdateFeedCheck.swift -F vendor/sparkle -framework Sparkle \
  -Xlinker -rpath -Xlinker "$PWD/vendor/sparkle" -o "$tmp/feedcheck"
for mode in current older; do
    stub="$tmp/$mode.app"
    mkdir -p "$tmp/home" "$stub/Contents"
    python3 - "$plist" "$stub" "$mode" <<'PY'
import plistlib,sys,uuid
from pathlib import Path
src,dst,mode = sys.argv[1:]
data = plistlib.loads(Path(src).read_bytes())
data = {k:v for k,v in data.items() if k.startswith("SU") or k in ("CFBundleName", "CFBundleShortVersionString", "CFBundleVersion", "LSMinimumSystemVersion")}
data.update(CFBundleIdentifier="local.pi.feedtest."+uuid.uuid4().hex, SUEnableAutomaticChecks=False, SUAutomaticallyUpdate=False)
if mode=="older":
    data.update(CFBundleVersion=str(int(data["CFBundleVersion"])-1), CFBundleShortVersionString="0.1.0-pi.13")
Path(dst,"Contents","Info.plist").write_bytes(plistlib.dumps(data))
PY
    actual=$(HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" "$tmp/feedcheck" "$stub")
    expected="NONE"
    if [[ "$mode" == older ]]; then expected="FOUND $version $build"; fi
    echo "$mode $actual"
    [[ "$actual" == "$expected" ]]
done
