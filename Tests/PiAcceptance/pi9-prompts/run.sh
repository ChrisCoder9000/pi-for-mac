#!/bin/bash
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
cd "$suite/../../.."
mkdir -p build
work="$(mktemp -d "$PWD/build/pi9-prompts.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
export HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work/"
export CRA_DATA_DIR="$work/synthetic" PI_DATA_DIR="$work/synthetic" CRA_ARC_DIR="$work/no-arc" CRA_DIA_DIR="$work/no-dia"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR
mkdir -p "$work/synthetic"
source scripts/harness-cracore.sh
python3 "$suite/assemble.py" > "$work/Consent.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$work/Consent.swift" -o "$work/check"
"$work/check"
if [[ "${1:-}" == "--models" ]]; then
    # Link just the relevant Swift Testing suites to the same CraCore in a
    # disposable package, without taking the full test suite's scratch lock.
    core=""
    for arg in "${CRACORE[@]}"; do
        if [[ -f "$arg/libCraCore.dylib" ]]; then core="$arg"; break; fi
    done
    [[ -n "$core" ]]
    models="$work/Models"
    mkdir -p "$models/Tests/ConsentModels"
    for test in PermissionAsk PermissionPrompt SiteSettingsPage PlayerCall AnswerOnce ChromeToolbarBubble; do
        cp "Packages/CraCore/Tests/CraCoreTests/${test}Tests.swift" "$models/Tests/ConsentModels/"
    done
    version="$(xcrun swiftc -print-target-info | python3 -c 'import json,sys; print(json.load(sys.stdin)["target"]["triple"].split("macosx")[-1])')"
    cat > "$models/Package.swift" <<SWIFT
// swift-tools-version:5.10
import PackageDescription
let package = Package(name: "ConsentModels", platforms: [.macOS("$version")], targets: [.testTarget(name: "ConsentModels")])
SWIFT
    swift test --package-path "$models" --jobs 2 -Xswiftc -I -Xswiftc "$core" -Xlinker -L -Xlinker "$core" \
        -Xlinker -lCraCore -Xlinker -rpath -Xlinker "$core"
fi
