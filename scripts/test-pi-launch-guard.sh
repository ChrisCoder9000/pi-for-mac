#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"/..
guard="$(mktemp -d "$PWD/build/pi-guard.XXXXXX")"
trap 'rm -rf "$guard"' EXIT
export CRA_APP="$guard/Fixture.app"
mkdir -p "$CRA_APP/Contents/MacOS"
printf '#!/bin/bash\ntouch "%s"\n' "$guard/launched" >"$CRA_APP/Contents/MacOS/Pi"
chmod +x "$CRA_APP/Contents/MacOS/Pi"
plist="$CRA_APP/Contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleIdentifier -string wrong.identifier "$plist"
plutil -insert CFBundleExecutable -string Pi "$plist"
check() {
    local rc=0
    ./test-local.sh local-first-run >"$guard/out" 2>&1 || rc=$?
    [[ "$rc" = 2 && ! -e "$guard/launched" ]]
    grep -q "Nothing launched" "$guard/out"
}
check
plutil -replace CFBundleIdentifier -string local.pi.desktop "$plist"
plutil -replace CFBundleExecutable -string Cra "$plist"
check
echo "PASS wrong bundle identifier and executable both rejected before launch"
