#!/bin/bash
# Standalone macOS browser build. Fetches and verifies pinned dependencies, or uses local archives.
set -euo pipefail
cd "$(dirname "$0")"
unset CRA_ENGINE_OUT CRA_ENGINE_TEST CRA_RELEASE CRA_INSTALL_DIR CRA_GOOGLE_API_KEY CRA_PROVISIONING_PROFILE CRA_SIGN_IDENTITY CRA_SPARKLE_URL CRA_SPARKLE_SHA256 CRA_SPARKLE_DIR ENGINE_RELEASE ENGINE_VERSION ENGINE_URL ENGINE_DIR ENGINE_CPU
export CRA_ARCH=arm64 CRA_BUNDLE_ID=local.pi.desktop CRA_VERSION=0.1.0-pi.14
export CRA_SWIFT_JOBS="${CRA_SWIFT_JOBS:-8}"
scripts/build.sh "${1:-release}"
codesign --verify --deep --strict --verbose=1 build/Pi.app
