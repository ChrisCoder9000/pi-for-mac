#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
fixture=Tests/PiAcceptance/pi9-presence
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-presence.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp" PI_DATA_DIR="$tmp"
unset CRA_SYNC_DEVICE CRA_SYNC_ICLOUD_DIR CRA_SYNC_CLOUDKIT CRA_SYNC_CLOUDKIT_ZONE
source scripts/harness-cracore.sh
panel="${PI_TEST_DOCUMENTS_SOURCE:-Sources/Cra/UI/Settings/PiSharedDocuments.swift}"
coverage=-DPI_ACCESS_BASELINE
if grep -Fq 'accessLifetime: Duration' "$panel"; then
    grep -Fq 'Button("Check Access Again") { model.exchange(send: false) }' "$panel"
    coverage=-DPI_ACCESS_EXPIRY
elif [[ "${PI_TEST_ACCESS_BASELINE:-0}" != 1 ]]; then
    echo 'Expected access expiry and recovery support. Only use PI_TEST_ACCESS_BASELINE=1 for the historical panel.' >&2
    exit 1
fi
# Reuse the two-client in-memory server, adding a counter at connection time
# and a cancel answer at the dialog. The production panel itself is unchanged.
{
    cat "$panel"
    sed -e '/^@main private struct CollaborationCheck/,$d' \
        -e '/private final class NSAlert {/a\
    static var cancel = false, prompts: [String] = []' \
        -e '/return .alertSecondButtonReturn/i\
        let text = ((accessoryView as? NSScrollView)?.documentView as? NSTextView)?.string ?? ""\
        Self.prompts.append(messageText + " " + informativeText + " " + text)\
        if Self.cancel { return .alertFirstButtonReturn }' \
        -e '/static let server = PiSharedCloud()/a\
    static var connects = 0' \
        -e 's/throws -> PiSharedCloud { server }/throws -> PiSharedCloud { connects += 1; return server }/' \
        Tests/PiAcceptance/pi8-presence/Checks.in
    cat "$fixture/Checks.in"
} > "$tmp/Checks.swift"
sed 's,URL(fileURLWithPath: "/tmp/unused"),URL(fileURLWithPath: ProcessInfo.processInfo.environment["PI_DATA_DIR"]!),g' \
    Tests/PiSharedDocumentWindowTypes.swift > "$tmp/Types.swift"
xcrun swiftc "$coverage" -swift-version 5 -parse-as-library "${CRACORE[@]}" \
    Sources/Cra/Services/{PiDocumentArchive,PiViewer,PiSharedDocument}.swift \
    Sources/Cra/UI/Notes/PiNoteStore.swift "$tmp/Types.swift" "$tmp/Checks.swift" -o "$tmp/t"
nm -u "$tmp/t" > "$tmp/symbols"
if grep -E 'CKContainer|URLSession|_SecItem|_NSPasteboard' "$tmp/symbols"; then exit 8; fi
"$tmp/t"
if grep -Fq 'if PiSharedCloud.supported && book.role != .revoked && row.id == book.head' "$panel"; then
    echo 'GAP S21 Source confirms the sharing row containing Refresh is hidden for revoked clients.'
fi
