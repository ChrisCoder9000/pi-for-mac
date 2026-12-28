"""Check which actions actually present each tested help topic."""
from pathlib import Path
import plistlib
import re
import subprocess
import sys

folder=Path(sys.argv[1])
with open("resources/Info.plist", "rb") as f:
    info=plistlib.load(f)
for key in ("CFBundleURLTypes", "CFBundleDocumentTypes", "NSServices", "NSPrincipalClass", "NSUserActivityTypes", "NSDockTilePlugIn"):
    info.pop(key, None)
info.update(LSUIElement=True, CFBundleName="Pi", CFBundleDisplayName="Pi", CFBundleExecutable="Pi",
            CFBundleIdentifier="local.pi.desktop", CFBundleShortVersionString="0.1.0-pi.18", CFBundleVersion="101")
(folder/"Info.plist").write_bytes(plistlib.dumps(info))
prompts={k: v for k,v in info.items() if k.endswith("UsageDescription")}
raw=subprocess.check_output(["plutil","-convert","xml1","-o","-",folder/"Resources/tr.lproj/InfoPlist.strings"])
tr=plistlib.loads(raw)
assert len(prompts)>=7 and tr.keys()==prompts.keys()
for key,text in prompts.items():
    assert text and tr[key] and text != tr[key]
    assert all("Cra" not in label and "crabrowser.app" not in label for label in (text,tr[key]))
print(f"PASS system prompts, {len(prompts)} in English and Turkish including browser folder access")

src=Path("Sources/Cra")
for path,action,number in [
    ('UI/Windows/MainWindowController.swift','searchPrivacy',1),
    ('UI/Windows/LittleWindowController.swift','searchPrivacy',1),
    ('UI/Windows/MainWindowController+Extensions.swift','protectedMedia',2),
    ('UI/Settings/AgentsPane.swift','agents',1),
    ('UI/Updates/UpdateBanner.swift','reporting',1),
]:
    data=(src/path).read_text()
    assert data.count(f'PiHelp.Topic.{action}.show()')==number,path
    assert 'crabrowser.app/' not in data and 'github.com/crabrowser/cra/blob/main/docs' not in data,path

delegate=(src/'App/AppDelegate.swift').read_text()
for route in ['L10n.tr("About Pi")','L10n.tr("Hide Pi")','L10n.tr("Quit Pi")','PiHelp().title',
              'perform("essentialShortcuts")','item("releaseNotes")','L10n.tr("Export Diagnostics…")']:
    assert route in delegate,route
assert not re.search(r'https?://|URLSession|NSWorkspace', (src/'App/PiHelp.swift').read_text())
print("PASS six secondary help routes, primary Help and app menu source bindings")
