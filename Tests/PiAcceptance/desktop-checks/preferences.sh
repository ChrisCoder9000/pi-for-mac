#!/bin/bash
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
sandbox="$(mktemp -d "$out/preferences.XXXXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home" CRA_ARC_DIR="$sandbox/noarc" CRA_DIA_DIR="$sandbox/nodia" CRA_DATA_DIR="$sandbox/fresh"
mkdir -p "$HOME" "$CRA_DATA_DIR"
{
sed -n '1,/let store = AppComposition(clock: clock).store/p' Tests/PiImportReviewTests.swift
cat <<'EOF'
        if CommandLine.arguments.last != "seed" {
            check(!store.settings.showToolbar, "Explicit false was lost")
            check(store.settings.toolbarShowsFullURL, "Unchecked setting was overwritten")
            check(store.prefs.sidebarWidth == 339, "Reviewed width was lost")
            check(!store.settings.instantLinks && !store.settings.tidyTabs, "Unexpected inherited choice")
            check(store.settings.autoArchive == .sevenDays, "Archive timer changed")
            check(store.settings.linkRoutes.map(\.text) == ["taken", "example.test", "recent"], "Overlapping routes changed")
            check(store.integrityProblems().isEmpty, "Invalid sidebar")
            print("PASS", CommandLine.arguments.last!, count, "assertions on restored preferences")
            return
        }
EOF
sed -n '/let first = store.createProfile/,/check(store.integrityProblems().isEmpty, "valid sidebar")/p' Tests/PiImportReviewTests.swift
cat <<'EOF'
        store.flushSaves()
        print("PASS seed", count, "review and import assertions")
    }
}
EOF
} >"$sandbox/PreferencesCheck.swift"
source scripts/harness-cracore.sh
TEST_DIR="$sandbox"
sed -n '/^xcrun swiftc /,/^  Tests\/Support\/ManualScheduler/p' scripts/test-store.sh | sed 's@Tests/StoreTests.swift@"$TEST_DIR/PreferencesCheck.swift"@' > "$sandbox/compile.sh"
source "$sandbox/compile.sh"
for phase in seed restart-one restart-two; do "$sandbox/store-tests" "$phase"; done
