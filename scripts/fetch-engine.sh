#!/bin/bash
# Downloads the pinned engine (Chrome's framework with Cra's layer and patches, built by
# scripts/build-chromium.sh and published by scripts/publish-engine.sh) into vendor/engine
# (ENGINE_DIR overrides; scripts/build.sh puts the other CPU's in vendor/engine-<arch>). Safe to re-run;
# skips what is already there. docs/chromium-engine.md says what the engine is.
set -euo pipefail
cd "$(dirname "$0")/.."

ENGINE_VERSION="${ENGINE_VERSION:-159.0.8154.113}"
# Bump the suffix when the build changes but the Chrome version does not.
ENGINE_RELEASE="${ENGINE_RELEASE:-engine-${ENGINE_VERSION}-19}"
CPU="${ENGINE_CPU:-$([ "$(uname -m)" = arm64 ] && echo arm64 || echo x64)}"
DIR="${ENGINE_DIR:-vendor/engine}"
URL="${ENGINE_URL:-https://github.com/crabrowser/cra/releases/download/${ENGINE_RELEASE}/cra_framework_${CPU}.tar.xz}"

if [ -d "$DIR/Cra Framework.framework" ] && [ "$(cat "$DIR/.cra-source" 2>/dev/null)" = "$URL" ]; then
  exit 0
fi
echo "Downloading the engine ${ENGINE_RELEASE} (${CPU})..."
rm -rf "$DIR-download"
mkdir -p "$DIR-download"
if [ "$ENGINE_RELEASE" = engine-159.0.8154.113-19 ] && [ -f "LocalDependencies/cra_framework_${CPU}.tar.xz" ]; then
  cp "LocalDependencies/cra_framework_${CPU}.tar.xz" "$DIR-download/engine.tar.xz"
else
  python3 scripts/download-release.py "$URL" "$DIR-download/engine.tar.xz"
fi
# Pin the engine payload of this source snapshot before unpacking.
if [ "$ENGINE_RELEASE" = engine-159.0.8154.113-19 ]; then
  case "$CPU" in
    arm64) expected=caae0e61c6e853fb66aa88ec5047e21b204f002b5d4146ca0c90391d53aef77b ;;
    x64) expected=b8e5561964c769f1f2b29be8a18b78622c5b6a84d12da83cfb414e4d35974108 ;;
    *) exit 1 ;;
  esac
  echo "$expected  $DIR-download/engine.tar.xz" | shasum -a 256 -c -
fi
tar -xJf "$DIR-download/engine.tar.xz" -C "$DIR-download"
[ -d "$DIR-download/Cra Framework.framework" ] || { echo "No Cra Framework.framework in $URL" >&2; exit 1; }
rm -rf "$DIR"
mkdir -p "$DIR"
mv "$DIR-download/Cra Framework.framework" "$DIR/"
rm -rf "$DIR-download"
echo "$URL" > "$DIR/.cra-source"
