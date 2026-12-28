#!/bin/bash
# Static checks only. Optionally pass a release's Contents/Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."
plist=resources/Info.plist
if [[ $# -gt 0 ]]; then plist="$1"; fi
plutil -lint "$plist"
python3 - "$plist" <<'PY'
from pathlib import Path
import plistlib
import re
import sys


def require(condition, message):
    if not condition:
        sys.exit(f"Pi isolation failed: {message}")


source = Path("resources/Info.plist").resolve()
built = Path(sys.argv[1]).resolve()
require(not any(k.startswith("SU") for k in plistlib.loads(source.read_bytes())),
        "the source plist must have no Sparkle keys")
notes = Path("resources/PiChangelog.txt").read_bytes()
catalog = Path("resources/PiModels.json").read_bytes()
require(catalog.strip() == b'{"components":{}}', "Pi's local catalog must not declare models or external paths")
require(len(notes) <= 16_384 and notes.decode("utf-8").strip(), "invalid bundled changelog")
if built != source:
    info = plistlib.loads(built.read_bytes())
    require(info.get("CFBundleIdentifier") == "local.pi.desktop"
            and info.get("CFBundleExecutable") == "Pi", "expected Pi.app")
    version = re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-pi\.([0-9]+)", info.get("CFBundleShortVersionString", ""))
    require(version and int(version[1]) >= 13 and re.fullmatch(r"[1-9][0-9]*", info.get("CFBundleVersion", "")),
            "expected Pi Preview 13 or later with a numeric build")
    expected = {
        "SUFeedURL": "https://pi-browser.chrisss.me/updates/arm64.xml",
        "SUPublicEDKey": "yCKraAwxKFfxmen7rdNi0OyI+65OidaAarqnJfWfF6I=",
        "SURequireSignedFeed": True, "SUVerifyUpdateBeforeExtraction": True,
        "SUAllowsKeyRotationBeforeExtraction": False, "SUSendProfileInfo": False,
        "SUEnableAutomaticChecks": True, "SUAutomaticallyUpdate": True,
        "SUScheduledCheckInterval": 28_800,
    }
    require({k for k in info if k.startswith("SU")} == expected.keys(), "unexpected or missing Sparkle keys")
    for key, value in expected.items():
        require(type(info[key]) is type(value) and info[key] == value, f"invalid {key}")
    require("LSEnvironment" not in info, "unexpected environment overrides")
    bundled = built.parent / "Resources/PiChangelog.txt"
    require(bundled.is_file() and not bundled.is_symlink() and bundled.read_bytes() == notes,
            "PiChangelog.txt must match the shipped notes")
    models = built.parent / "Resources/PiModels.json"
    require(models.is_file() and not models.is_symlink() and models.read_bytes() == catalog,
            "PiModels.json must match the sealed empty model catalog")

service = Path("Sources/Cra/Services")
updater = (service / "SoftwareUpdater.swift").read_text()
policy = (service / "PiUpdatePolicy.swift").read_text()
reporter = (service / "SharingService.swift").read_text()
require("var mayReport: Bool { false }" in reporter, "reporting must remain disabled")
require(not re.search(r"URLSession|URLRequest|CRA_SHARING_ENDPOINT|(?:CRA|PI)_UPDATE_(?:FEED|URL)"
                      r"|setFeedURL|github\.com/crabrowser|crabrowser\.app|releases\.arc\.net",
                      updater + policy + reporter), "unexpected distribution or reporting transport")
require("let endpoint = PiUpdatePolicy.endpoint" in updater and
        re.findall(r"\bfeedURL\s*=(?!=)\s*(.*)", updater) == ["endpoint"] and
        "func feedURLString(for updater: SPUUpdater) -> String? { feedURL }" in updater,
        "only PiUpdatePolicy may select the feed")
require("sendSystemProfile: false" in updater and "client.sendsSystemProfile = false" in updater and
        updater.index("client.sendsSystemProfile = false") < updater.index("try client.start()") and
        not re.search(r"sendSystemProfile:\s*true|sendsSystemProfile\s*=\s*true", updater),
        "system profile reporting must be off before Sparkle starts")
PY
echo "PASS — Pi update isolation and reporting checks"
