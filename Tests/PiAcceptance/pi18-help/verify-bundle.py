"""Cross-check prompts and private pasteboard readouts on the actual test build."""
from pathlib import Path
import plistlib
import subprocess
import sys

app = Path(sys.argv[1]) / "Contents"
info = plistlib.loads((app / "Info.plist").read_bytes())
version = f"Pi {info['CFBundleShortVersionString']} ({info['CFBundleVersion']})"
for locale in ("en", "tr"):
    log = Path("build/scenarios") / f"pi18-help-{locale}" / "stdout.log"
    assert f"pasteboard info: {version}\n" in log.read_text(), locale
catalog = app / "Resources/tr.lproj/InfoPlist.strings"
localized = plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", catalog]))
prompts = {key: value for key, value in info.items() if key.endswith("UsageDescription")}
assert len(prompts) >= 7 and set(prompts) <= set(localized)
for key, english in prompts.items():
    turkish = localized[key]
    assert english and turkish and english != turkish, key
    assert "Cra" not in english + turkish, key
print(f"PASS {version}, English and Turkish version readouts and {len(prompts)} permission descriptions")
