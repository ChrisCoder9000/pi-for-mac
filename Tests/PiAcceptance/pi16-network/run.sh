#!/bin/bash
# Offscreen Settings controls with an in-memory Chromium preference boundary.
set -euo pipefail
cd "$(dirname "$0")/../../.."
suite=Tests/PiAcceptance/pi16-network
core=Packages/CraCore/Sources/CraCore
settings=Sources/Cra/UI/Settings
kit=$settings/SettingsKit.swift
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-network.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
output="${1:-build/pi16-network}"
mkdir -p "$output" "$tmp/home/Library/Logs/DiagnosticReports"
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" TMPDIR="$tmp/"
{
    cat "$suite/Boundary.in"
    echo 'enum Design { enum Radius {'
    grep 'static let settingsCard:' "$core/Design/Design.swift"
    echo '} }'
    sed '/^import CraEngine$/d' Sources/Cra/Services/SecureDNSSetting.swift
    # Keep the actual layout and controls. Omit only Settings search and the
    # full app's layout probes, which depend on a running browser.
    sed -n '/^enum SettingsMetrics {/,/^}$/p
            /^enum SettingsPalette {/,/^}$/p
            /^extension Color {/,/^}$/p
            /^struct SettingsCardRow</,/^}$/p
            /^struct SettingsCardDivider:/,/^}$/p
            /^struct SettingsPictureFrame</,/^}$/p
            /^struct SettingsFeatureRow</,/^}$/p
            /^struct SettingsPlainRow</,/^}$/p' "$kit" |
        grep -Ev 'SettingsRowSizeProbe|SettingsShownRows|SettingsRowSizes|\.settings(RowLayout|RowHeight|SearchTarget)\('
    echo '@MainActor private struct ProfileView { let store: FixtureStore'
    sed -n '/^    private var proxyDetail:/,/^    }$/p' "$settings/PrivacyPane.swift" |
        sed 's/private var proxyDetail:/var proxyDetail:/'
    echo '}'
    sed -n '/^private enum ProxyOwnership {/,$p' "$settings/PrivacyPane.swift"
    cat "$suite/Checks.in"
} > "$tmp/Network.swift"
xcrun swiftc -swift-version 5 -parse-as-library "$core"/L10n*.swift "$core"/SecureDNS.swift \
    "$core/ExtensionProxyControl.swift" "$settings/DNSProviderMenu.swift" "$tmp/Network.swift" -o "$tmp/probe"
nm -u "$tmp/probe" > "$tmp/symbols"
if grep -E 'URLSession|_SCPreferences|_SCNetwork|_SecItem|CraEngineRuntime' "$tmp/symbols"; then
    echo 'Unexpected host network or browser dependency' >&2
    exit 2
fi
"$tmp/probe" "$output" -AppleLanguages '(en)' -AppleLocale en_US
