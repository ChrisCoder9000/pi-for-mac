#!/bin/bash
# Exercise package-pi.sh in a disposable tree. No signing identity, mount or network required.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/build/dmgbuild-venv/bin"
mkdir -p "$bin" "$tmp/scripts" "$tmp/Pi.app"
cp scripts/package-pi.sh "$tmp/scripts"
for asset in LICENSE resources brand engine; do ln -s "$PWD/$asset" "$tmp/$asset"; done
for tool in tiffutil lipo python3 python; do ln -s /usr/bin/true "$bin/$tool"; done
export PATH="$bin:$PATH" LOG="$tmp/log"
cat > "$bin/stub" <<'STUB'
#!/bin/bash
set -euo pipefail
path="${!#}"
event() {
    echo "$1" >> "$LOG"
    [[ "$1" != "${REJECT:-}" ]]
}
case "${0##*/} $1" in
    "plutil -extract")
        if [[ "$2" == CFBundleIdentifier ]]; then echo local.pi.desktop; else echo 0.1.0-pi.15; fi ;;
    "xcrun swiftc") ln -s /usr/bin/true "$path" ;;
    "xcrun stapler")
        [[ "$2 $3" == "validate -q" && "$path" == */Pi.app ]]
        if [[ "$path" == */volume/* ]]; then event mounted-ticket; else event source-ticket; fi ;;
    "dmgbuild -s") echo image > "$path" ;;
    "hdiutil verify") [[ -s "$path" ]] ;;
    "hdiutil attach") mkdir "$7/Pi.app" ;;
    "hdiutil detach") rmdir "$2/Pi.app" ;;
    "codesign --sign")
        [[ "$2" == "$PI_DEVELOPER_ID_SHA1" && "$3" == --timestamp && "$path" == *.dmg && -s "$path" ]]
        event sign-dmg
        echo signed >> "$path" ;;
    "codesign --verify")
        [[ " $* " == *" --strict "* ]]
        if [[ "$path" == */Pi.app ]]; then [[ " $* " == *" --deep "* ]]; fi
        if [[ -z "${PI_DEVELOPER_ID_SHA1:-}" ]]; then event ad-hoc; exit; fi
        req="${@: -2:1}"
        [[ "$req" == '-R=anchor apple generic and '* && "$req" == *'certificate 1[field.1.2.840.113635.100.6.2.6] exists'* ]]
        [[ "$req" == *'certificate leaf[field.1.2.840.113635.100.6.1.13] exists'* ]]
        [[ "$req" == *"certificate leaf = H\"$PI_DEVELOPER_ID_SHA1\"" ]]
        csreq -r="${req#-R=}" -t >/dev/null
        case "$path" in
            *.dmg) event dmg-signature ;;
            */volume/Pi.app) event mounted-signature ;;
            */Pi.app) event source-signature ;;
            *) exit 1 ;;
        esac ;;
    *) echo "Unexpected command: $0 $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$bin/stub"
for tool in plutil codesign dmgbuild hdiutil xcrun; do ln -s stub "$bin/$tool"; done

dmg=Pi-for-Mac-arm64.dmg
package() {
    : > "$LOG"
    bash "$tmp/scripts/package-pi.sh" "$tmp/Pi.app" "$tmp/$1" >/dev/null
}
unset PI_DEVELOPER_ID_SHA1 REJECT
package default
diff -u <(printf 'ad-hoc\nad-hoc\n') "$LOG"
grep -q 'ad hoc signed' "$tmp/default/Read Me.txt"
if PI_DEVELOPER_ID_SHA1=bad package invalid 2>"$tmp/error"; then exit 1; fi
grep -q 'PI_DEVELOPER_ID_SHA1' "$tmp/error"
[[ ! -s "$LOG" ]]

export PI_DEVELOPER_ID_SHA1=0123456789ABCDEF1234567890123456789abcde
package signed
diff -u <(printf '%s\n' source-signature source-ticket sign-dmg dmg-signature mounted-signature mounted-ticket) "$LOG"
grep -q 'Pi.app is signed with Developer ID and notarized by Apple' "$tmp/signed/Read Me.txt"
(cd "$tmp/signed" && grep -q signed "$dmg" && shasum -a 256 -c "$dmg.sha256")
for failure in source-signature source-ticket sign-dmg dmg-signature mounted-signature mounted-ticket; do
    if REJECT="$failure" package "$failure"; then echo "Ignored $failure failure" >&2; exit 1; fi
    [[ "$(tail -1 "$LOG")" == "$failure" && ! -e "$tmp/$failure/$dmg" ]]
done
echo "Pi DMG packaging checks passed using stand-ins."
