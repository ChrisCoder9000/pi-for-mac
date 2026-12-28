#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi18-favorites
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-folder-signout.XXXXXX")"
cleanup() {
  if [[ -n "${server:-}" ]]; then kill "$server" 2>/dev/null || true; wait "$server" 2>/dev/null || true; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
unset HTTP_PROXY HTTPS_PROXY ALL_PROXY http_proxy https_proxy all_proxy CRA_LIVE_FOLDER_DEBUG
export NO_PROXY=127.0.0.1 no_proxy=127.0.0.1
source scripts/harness-cracore.sh
mkdir -p "$tmp/live-folder-plugins" "$tmp/data"
cp -R resources/live-folder-plugins/github "$tmp/live-folder-plugins/"
sed -e '/^@main/,$d' -e 's/var snapshots = 0/var snapshots = 0; var items = [String](); var failures = [String]()/' \
    -e 's/snapshots += 1/snapshots += 1; items = snapshot.items.map { $0.id }/' \
    -e '/func applyLiveFailure/s/fatalError(.*)/failures.append(error.rawValue)/' \
    Tests/PiLiveSessionTests.swift > "$tmp/Store.swift"
xcrun swiftc -swift-version 5 Sources/CraPluginHost/main.swift -framework JavaScriptCore -o "$tmp/CraPluginHost"
xcrun swiftc -swift-version 5 -emit-module -emit-library -module-name CraEngine \
    "$fixture/Loopback.swift" -o "$tmp/libCraEngine.dylib" -Xlinker -install_name -Xlinker @rpath/libCraEngine.dylib \
    -emit-module-path "$tmp/CraEngine.swiftmodule"
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" -I "$tmp" -L "$tmp" -lCraEngine \
    Sources/Cra/Perf/Perf.swift Sources/Cra/Services/{CraLog,Scheduler,Persistence,LiveFolderManager,LiveFolderPluginStore,PiRestrictedFetch}.swift \
    Tests/Support/ManualScheduler.swift "$tmp/Store.swift" "$fixture/Checks.swift" -o "$tmp/test"
python3 -I -S "$fixture/server.py" "$tmp" &
server=$!
for i in {1..300}; do [[ -s "$tmp/port" ]] && break; sleep .01; done
PI_FIXTURE_PORT="$(cat "$tmp/port")" "$tmp/test" "$tmp"
