#!/bin/bash
# Render the real SwiftUI views in isolation, using only synthetic device data.
set -euo pipefail
suite="$(cd "$(dirname "$0")" && pwd -P)"
sources="$suite/../../../Sources/Cra"
out="${1:-$suite/../../../build/pi12-ui}"
mkdir -p "$out"
out="$(cd "$out" && pwd -P)"
work="$(mktemp -d "${TMPDIR:-/tmp}/pi12-ui.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
{
    cat "$suite/Render.in"
    echo 'extension SettingsSyncService {'
    sed -n '/^    struct FolderCategories: /,/^    }$/p' "$sources/Services/SettingsSyncService.swift"
    echo '}'
    echo '@MainActor'
    sed -n '/^private struct PiFolderCategoryPicker {/,/^}$/p' "$sources/UI/Settings/SyncSection.swift"
    echo
    sed -n '/^struct PiArcPreview: /,/^}$/p' "$sources/Services/Import/BrowserSources.swift"
    sed -n '/^private struct ArcPreviewPicker: View {/,/^}$/p' "$sources/UI/Onboarding/ImportFlowViews.swift"
    sed -n '/^private struct PiPairingReview: View {/,$p' "$sources/UI/Settings/SyncSection.swift"
} > "$work/Review.swift"
xcrun swiftc -parse-as-library "$work/Review.swift" -o "$work/render"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" TMPDIR="$work/" TZ=UTC \
    "$work/render" "$out" -AppleLanguages '(en)' -AppleLocale en_US
