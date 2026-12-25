#!/bin/bash
# Standalone macOS browser build. Fetches and verifies pinned dependencies, or uses local archives.
set -euo pipefail
cd "$(dirname "$0")"
unset CRA_ENGINE_OUT CRA_ENGINE_TEST CRA_RELEASE CRA_INSTALL_DIR CRA_GOOGLE_API_KEY CRA_PROVISIONING_PROFILE CRA_SIGN_IDENTITY CRA_SPARKLE_URL CRA_SPARKLE_SHA256 CRA_SPARKLE_DIR ENGINE_RELEASE ENGINE_VERSION ENGINE_URL ENGINE_DIR ENGINE_CPU
export CRA_ARCH=arm64 CRA_BUNDLE_ID=local.pi.desktop CRA_VERSION=0.1.0-pi.15
export CRA_SWIFT_JOBS="${CRA_SWIFT_JOBS:-8}"
if [[ "${1:-}" == --developer-id ]]; then
    # Deliberately opt in. Never auto-select among a developer's signing identities.
    identity="$(printf '%s' "${PI_DEVELOPER_ID_SHA1:-}" | tr '[:lower:]' '[:upper:]')"
    [[ "$identity" =~ ^[0-9A-F]{40}$ ]] &&
        security find-identity -v -p codesigning | grep -E "^[[:space:]]*[0-9]+\) $identity \"Developer ID Application: " >/dev/null ||
        { echo "Set PI_DEVELOPER_ID_SHA1 to a valid Developer ID Application fingerprint." >&2; exit 1; }
    export CRA_SIGN_IDENTITY="$identity" CRA_BUILD="${CRA_BUILD:-$(date +%Y%m%d%H%M)}"
    scripts/build.sh release
    app="build/pi-developer-id/$CRA_BUILD/Pi.app"
    scripts/verify-pi-developer-id.sh "$app"
else
    scripts/build.sh "${1:-release}"
    codesign --verify --deep --strict --verbose=1 build/Pi.app
fi
