#!/bin/bash
# Package an existing signed Pi preview without rebuilding or modifying it.
# Usage: scripts/package-pi.sh [path/to/Pi.app] [output-directory]
# PI_DEVELOPER_ID_SHA1 signs the DMG around a previously notarized and stapled app.
# The release pipeline submits and staples the DMG separately, then refreshes its checksum.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
app="${1:-$root/build/Pi.app}"
out="${2:-$root/build/dist/pi}"
assets="$root/resources/dmg/pi"
name=Pi-for-Mac-arm64.dmg
fail() { echo "$*" >&2; exit 1; }

signature_note="This is an ad hoc signed development preview, not notarized."
if [[ -n "${PI_DEVELOPER_ID_SHA1:-}" ]]; then
    [[ "$PI_DEVELOPER_ID_SHA1" =~ ^[0-9a-fA-F]{40}$ ]] ||
        fail "PI_DEVELOPER_ID_SHA1 must be the 40 hex digits of a Developer ID Application certificate."
    # Pin both signatures to the same Apple-issued Developer ID Application certificate (TN3127).
    requirement='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
    requirement+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
    requirement+=" and certificate leaf = H\"$PI_DEVELOPER_ID_SHA1\""
    signature_note="Pi.app is signed with Developer ID and notarized by Apple."
fi

verify_app() {
    if [[ -n "${PI_DEVELOPER_ID_SHA1:-}" ]]; then
        codesign --verify --deep --strict -R="$requirement" "$1"
        xcrun stapler validate -q "$1"
    else
        codesign --verify --deep --strict "$1"
    fi
}

[[ -d "$app" ]] || fail "No Pi.app at $app. Run ./build-local.sh first."
app="$(cd "$app" && pwd -P)"
plist="$app/Contents/Info.plist"
[[ "${app##*/}" == Pi.app && "$(plutil -extract CFBundleIdentifier raw "$plist")" == local.pi.desktop ]] ||
    fail "Expected a local.pi.desktop Pi.app bundle."
version="$(plutil -extract CFBundleShortVersionString raw "$plist")"
[[ "$version" =~ -pi\.([0-9]+)$ ]] || fail "Expected a Pi preview version, got $version."
preview="${BASH_REMATCH[1]}"
lipo "$app/Contents/MacOS/Pi" -verify_arch arm64
verify_app "$app"
python3 "$root/scripts/verify-pi-storage.py" --policy preview "$app"

mkdir -p "$root/build" "$out"
venv="$root/build/dmgbuild-venv"
if [[ ! -x "$venv/bin/dmgbuild" ]]; then
    python3 -m venv "$venv"
    "$venv/bin/python" -m pip install --disable-pip-version-check dmgbuild==1.6.7
fi
stage="$(mktemp -d "$root/build/pi-installer.XXXXXXXX")"
volume="$stage/volume"
cleanup() {
    if [[ -d "$volume/Pi.app" ]]; then hdiutil detach "$volume" || return 1; fi
    rm -rf "$stage"
}
trap cleanup EXIT

# Keep the release notices on the volume and provide visible copies beside the DMG.
mkdir "$stage/Licenses" "$volume"
cp "$root/resources/licenses/"*.txt "$assets/Sparkle.txt" "$stage/Licenses/"
cp "$root/LICENSE" "$stage/Licenses/Pi-and-Cra-MIT.txt"
cp "$root/brand/arc-icons/LICENSE" "$stage/Licenses/Upstream-icons-MIT.txt"
cp "$root/engine/chromium/patches/ungoogled/LICENSE" "$stage/Licenses/ungoogled-Chromium.txt"
sed -e "s/@PREVIEW@/$preview/" -e "s/@SIGNATURE@/$signature_note/" "$assets/ReadMe.template" > "$stage/Read Me.txt"
cp "$assets/layout.json" "$stage/"
xcrun swiftc -O "$root/scripts/make-pi-installer.swift" -o "$stage/render"
"$stage/render" "$stage/layout.json" "$stage" "$preview"
tiffutil -cathidpicheck "$stage/pi.png" "$stage/pi@2x.png" -out "$stage/pi.tiff"
"$venv/bin/dmgbuild" -s "$assets/settings.py" -D app="$app" -D stage="$stage" "Install Pi" "$stage/$name"

if [[ -n "${PI_DEVELOPER_ID_SHA1:-}" ]]; then
    codesign --sign "$PI_DEVELOPER_ID_SHA1" --timestamp --identifier local.pi.desktop.dmg "$stage/$name"
    codesign --verify --strict -R="$requirement" "$stage/$name"
fi
hdiutil verify -quiet "$stage/$name"
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$volume" "$stage/$name"
verify_app "$volume/Pi.app"
"$venv/bin/python" "$root/scripts/verify-pi-installer.py" "$stage" "$app"
hdiutil detach "$volume"
(cd "$stage" && shasum -a 256 "$name" > "$name.sha256")
mkdir -p "$out/Licenses"
cp "$stage/Licenses/"*.txt "$out/Licenses/"
cp "$stage/Read Me.txt" "$out/"
mv "$stage/$name" "$stage/$name.sha256" "$out/"
echo "Verified Pi Preview $preview installer at $out/$name"
