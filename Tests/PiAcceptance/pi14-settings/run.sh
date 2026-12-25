#!/bin/bash
# Offscreen synthetic Settings controls with the real Pi window, tab bars and row views.
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/harness-cracore.sh
suite=Tests/PiAcceptance/pi14-settings
work="$(mktemp -d "${TMPDIR:-/tmp}/pi14-settings.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/home"
ui="Sources/Cra/UI/Settings"
{
    cat "$suite/Check.in"
    sed -n '/^extension SettingsTab {/,/^}$/p; /^final class SettingsWindow: NSWindow {/,/^}$/p; /^struct SettingsTabBar: View {/,/^}$/p; /^private struct SettingsTabButton: View {/,/^}$/p; /^private struct SettingsSelectedTab: ViewModifier {/,/^}$/p' "$ui/SettingsWindowController.swift"
    echo '@MainActor @Observable'
    sed -n '/^final class SettingsNavigation {/,/^}$/p' "$ui/SettingsWindowController.swift"
    sed -n '/^struct PiProfileLabel: View {/,/^}$/p' "$ui/ProfilesPane.swift"
} > "$work/Check.swift"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    "$ui/PiClassicSettings.swift" "$ui/SettingsKit.swift" "$work/Check.swift" -o "$work/check"
HOME="$work/home" CFFIXED_USER_HOME="$work/home" CRA_DATA_DIR="$work/home" TMPDIR="$work/" \
    "$work/check" -AppleLanguages '(en)' -AppleLocale en_US
