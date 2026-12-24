#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp="$(mktemp -d "${TMPDIR:-/tmp}/pi-capture-names.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" CFFIXED_USER_HOME="$tmp" CRA_DATA_DIR="$tmp/data" PI_DATA_DIR="$tmp/data"
export CRA_TEST_DOWNLOADS_DIR="$tmp/Downloads" CRA_TEST_PASTEBOARD=local.pi.synthetic.pi11-names
mkdir -p "$PI_DATA_DIR" "$CRA_TEST_DOWNLOADS_DIR"
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
enum AppPaths {
    static let supportDir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PI_DATA_DIR"]!,isDirectory:true)
}
enum CaptureCommands {
SWIFT
sed -n '/^    static func captureFileName()/p' Sources/Cra/UI/Windows/PageCommands.swift >> "$tmp/main.swift"
cat >> "$tmp/main.swift" <<'SWIFT'
}
let folder = LibraryCaptures.folder
precondition(folder.path.contains("/pi-capture-names.") && folder.lastPathComponent == "Captures")
let fm = FileManager.default
try fm.createDirectory(at:folder,withIntermediateDirectories:true)
let fixed = Date(timeIntervalSince1970: 1798142400)
let title = LibraryCaptures.fileName(at:fixed)
precondition(title.hasPrefix("Pi Capture ") && title.hasSuffix(".png"))
precondition(CaptureCommands.captureFileName().hasPrefix("Pi Capture "))
let old = folder.appendingPathComponent(title.replacingOccurrences(of:"Pi Capture ",with:"Cra Capture "))
let original = Data("retained capture".utf8)
try original.write(to:old,options:.withoutOverwriting)
let one = Data("first".utf8)
let two = Data("second".utf8)
let first = LibraryCaptures.save(one,at:fixed)!
let second = LibraryCaptures.save(two,at:fixed)!
precondition(first.lastPathComponent == title)
precondition(second.lastPathComponent == String(title.dropLast(4))+" 2.png")
precondition((try? Data(contentsOf: first)) == one && (try? Data(contentsOf: second)) == two)
precondition(LibraryCaptures.remove(second) && !fm.fileExists(atPath:second.path))
precondition((try? Data(contentsOf:old)) == original && (try? Data(contentsOf:first)) == one)
print("PASS Pi capture names for Library and Save, duplicate suffix, old capture retained")
SWIFT
xcrun swiftc -swift-version 5 Sources/Cra/Services/LibraryCaptures.swift "$tmp/main.swift" -o "$tmp/names"
"$tmp/names"
