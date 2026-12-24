"""Check non-empty output artifacts. Only print category names and counts."""
from pathlib import Path
from base64 import b64encode
from zipfile import ZipFile
import json
import re
import sys

home = Path(sys.argv[1])
assert home.parent.name.startswith("pi-privacy-") and home.name == "home"
variants = set()
for marker in ["offline-fake-key", "offline-fake-prompt", "offline-fake-instructions",
               "offline-fake-answer", "offline-fake-excerpt"]:
    variants.update(marker.encode(codec) for codec in ("utf-8", "utf-16le", "utf-16be"))
    variants.add(b64encode(marker.encode())[:len(marker) // 3 * 4])

def no_ai(payload):
    assert not any(token in payload for token in variants), "synthetic AI data in file"

all_files = {}
for path in home.rglob("*"):
    if path.is_file() and not path.is_symlink():
        payload = path.read_bytes()
        no_ai(payload)
        all_files[path.relative_to(home)] = payload

for category in ("paired", "export", "choices"):
    group = [contents for file, contents in all_files.items() if file.parts[0] == category]
    assert any(b"PI_EXPORT_CONTROL" in contents for contents in group), category
    if category == "choices":
        assert any(b"PI_SELECTION_CONTROL" in contents for contents in group)
    print(f"PASS S32 {category} included control data and no AI markers in {len(group)} files.")
assert len(all_files[Path("probe.log")]) > 50
print("PASS S32 Redirected output and disposable home checked for synthetic keys, questions, excerpts, instructions and replies.")

for mode in ("hidden", "visible"):
    with ZipFile(home / (mode + ".zip")) as archive:
        members = {entry.filename.split("/", 1)[1]: archive.read(entry)
                   for entry in archive.infolist() if not entry.is_dir() and not entry.filename.startswith("__MACOSX/")}
    for blob in members.values():
        no_ai(blob)
    members = {k:v for k,v in members.items() if not Path(k).name.startswith("._")}
    required = {"summary.txt", "pages.txt", "gpu.json", "perf/perf.json", "cra.log", "cra.previous.log",
                "chromium.log", "chromium.previous.log", "crashes/Cra-recent.ips",
                "crashes/Cra Helper (Renderer)-recent.ips"}
    assert set(members) == required, set(members).symmetric_difference(required)
    for name, payload in members.items():
        no_ai(payload)
        text = payload.decode()
        assert "TRACE_CONTROL" in text, name
        assert "~/test" in text
        for marker in ["USER_MARK", "PASS_MARK", "SECRET_PATH", "SECRET_QUERY", "SECRET_FRAGMENT",
                       "SECRET_SSO", "SEED_PRIVATE_PROFILE", "SEED_URL_QUERY", "PI_EXPORT_CONTROL",
                       "SEED_MEMBER_NAME", "SEED_DOWNLOAD_PATH", "SEED_FILTER_PATTERN", "SEED_CUSTOM_SEARCH",
                       "SEED_NEW_TAB", "custom-search.invalid", "new-site.invalid", home.parent.name]:
            assert marker not in text, (name, marker)
        assert ("known-site.invalid" in text) == (mode == "visible"), name
        if mode == "hidden":
            assert re.search(r"site-\d+", text), name
            assert "perf-site.invalid" not in text and "novel-site.invalid" not in text
    if mode == "visible":
        assert sum(b"novel-site.invalid" in payload for payload in members.values()) == 6
    settings = json.loads(members["summary.txt"].split(b"Settings:", 1)[1])
    assert settings["memberName"] is True and settings["personalBlockFilters"] is True
    assert settings["downloadLocations"] == 1 and settings["siteSearchAddresses"] == 1
    assert settings["websiteAppearance"] == "dark"
    assert settings["perfHidesSiteNames"] == (mode == "hidden")
    print(f"PASS R06 {mode} diagnostics retained safe options and counts while withholding member name, download folder, filters, search and new-tab addresses.")
    assert (b"perf-site.invalid" in members["perf/perf.json"]) == (mode == "visible")
    print(f"PASS R06 {mode} diagnostics contained 10 expected files. Standard URLs, credentials, home directory, SSO, stored tab and profile markers removed or absent.")
    for label, marker in [("JSON-escaped URL path", b"ESCAPED_PATH"), ("JSON-escaped query", b"ESCAPED_QUERY"),
                          ("query before a fragment", b"MULTI_QUERY"), ("free-text query", b"FREE_QUERY"),
                          ("free-text profile name", b"FREE_PROFILE")]:
        present = sum(marker in content for content in members.values())
        assert not present, f"{mode} diagnostics leaked {label}"
        print(f"PASS R06 {mode} diagnostics removed synthetic {label}.")

# These checks cover source routing only. The test binary never starts Chromium,
# drives Task Manager, writes to the pasteboard, or restores a real sidebar.
app = Path("Sources/Cra/App/AppDelegate.swift").read_text()
help_text = Path("Sources/Cra/App/PiHelp.swift").read_text()
restore = Path("Sources/Cra/UI/Onboarding/ArcSidebarRestore.swift").read_text()
perf = Path("Sources/Cra/Perf/PerfRecorder.swift").read_text()
diag = Path("Sources/Cra/Services/Diagnostics.swift").read_text()
info = app.split("private func appInfo()", 1)[1].split("\n    }", 1)[0]
assert 'copy(appInfo())' in app and 'PiHelp().identification' in info
assert "chromiumVersion()" in info and "operatingSystemVersion" in info
identity = next(line for line in help_text.splitlines() if "var identification:" in line)
assert "version" in identity and "build" in identity
assert not any(item in info + identity for item in ["URL(", "NSFullUserName", "NSHomeDirectory", "store.", "profile"])
tasks = app.split("private func openTaskManager()", 1)[1].split("\n    }", 1)[0]
assert 'runChromeCommand("IDC_TASK_MANAGER")' in tasks
assert not any(item in tasks for item in [".title", ".currentURL", "URLSession"])
restore_logs = [ln for ln in restore.splitlines() if "CraLog." in ln]
assert len(restore_logs) == 1
assert re.findall(r"\\\(([\w.]+)\)", restore_logs[0]) == ["result.spaces", "result.tabs"]
perf_export = perf.split("static func exportFiles(", 1)[1].split("\n    }", 1)[0]
assert "done(out, sites)" in perf_export and "PerfRecorder.exportFiles" in diag
assert "URLSession" not in diag + perf_export and "DiagnosticsRedaction.redact" in diag
assert "Review the files for private information before sharing" in diag
print("PASS R06 Source checks covered Copy App Info, Task Manager, sidebar restore logging, performance export and the diagnostics warning.")
