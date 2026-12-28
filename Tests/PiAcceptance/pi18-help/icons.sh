#!/bin/bash
# Compare Finder's native workspace icon before/after test-app Dock changes.
set -euo pipefail
cd "$(dirname "$0")"/../../..
app="$(cd "${CRA_APP:-$PWD/build/Pi.app}" && pwd -P)"
case "$app" in */Applications/*|/System/*) echo 'Use a disposable build of Pi.app' >&2; exit 2 ;; esac
test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.pi.desktop
test ! -e "$app/"$'Icon\r'
if xattr -p com.apple.FinderInfo "$app" >/dev/null 2>&1; then
    echo 'Use a fresh build without custom Finder metadata.' >&2
    exit 2
fi
tmp="$(mktemp -d /private/tmp/pi18-icons.XXXXXX)"
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/workspace.swift" <<'SWIFT'
import AppKit
let path = CommandLine.arguments[1]
let name = FileManager.default.displayName(atPath: path)
precondition(["Pi", "Pi.app"].contains(name), name)
let icon = NSWorkspace.shared.icon(forFile: path)
icon.size = NSSize(width: 128, height: 128)
// Render canonical pixels instead of comparing TIFF metadata or cached sizes.
let side = 256
guard icon.isValid,
      let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil),
      let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                          bytesPerRow: side*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
else { fatalError("Missing workspace icon") }
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
let pixels = Data(bytes: ctx.data!, count: side*side*4)
precondition(Set(pixels).count > 32)
try pixels.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
print("Native workspace display name", name)
SWIFT
xcrun swiftc "$tmp/workspace.swift" -o "$tmp/workspace"
while IFS= read -r name; do
    case "$name" in CRA_*|PI_*) unset "$name" ;; esac
done < <(compgen -e)
export CRA_APP="$app" CRA_SCENARIO_DATA="$tmp/profile" CRA_BUDGETS=report
export HOME="$CRA_SCENARIO_DATA/home" CFFIXED_USER_HOME="$CRA_SCENARIO_DATA/home"
mkdir -p "$HOME/Library/Logs/DiagnosticReports"
export PI_DATA_DIR="$CRA_SCENARIO_DATA" CRA_DATA_DIR="$CRA_SCENARIO_DATA" CRA_SYNC_ICLOUD_DIR="$CRA_SCENARIO_DATA/mock-cloud"
sample="$app/Contents/Resources/app-icons/landscape.png"
cp "$sample" "$CRA_SCENARIO_DATA/AppIcon.png"
"$tmp/workspace" "$app" "$tmp/before.rgba"
for run in 1 2; do
    rm -f "$CRA_SCENARIO_DATA"/cra*.log "$CRA_SCENARIO_DATA/chromium.log"
    scripts/scenario.sh pi18-icons
    "$tmp/workspace" "$app" "$tmp/after.rgba"
    cmp "$tmp/before.rgba" "$tmp/after.rgba"
    cmp "$sample" "$CRA_SCENARIO_DATA/AppIcon.png"
    for pick in custom candy dark; do
        grep -Eq "dock tile $pick: .* draws=picked .* given=" build/scenarios/pi18-icons/stdout.log
    done
    grep -E 'dock tile (custom|candy|light|dark)|bundle icon (custom|restored)|settings icon tiles pane' build/scenarios/pi18-icons/stdout.log
    echo "PASS F09 start $run, native Dock assignments, picker, simulated appearance, unchanged workspace icon and custom file"
done
