#!/usr/bin/env python3
"""Exercise the actual Chromium download observer and bridge with in-memory doubles."""
from pathlib import Path
import re
import subprocess
import tempfile

here = Path(__file__).resolve().parent
engine = here.parents[2] / 'engine/chromium'
source = (engine / 'cra/downloads.mm').read_text()
bridge = (engine / 'cra/bridge.mm').read_text()
report = bridge[bridge.index('void ReportDownload('):].split('\n}', 1)[0] + '\n}'
agent = bridge.split('#pragma mark Agent downloads', 1)[1].split('// Chrome keys the setting', 1)[0]
control = bridge[bridge.index('+ (BOOL)controlDownload:'):].split('\n}', 1)[0] + '\n}'
if 'item->GetId()' in report + agent:
    raise SystemExit('A raw manager ID escaped into a bridge callback.')
unit = (here / 'Checks.mm.in').read_text()
unit = unit.replace('@REPORT@', report).replace('@AGENT@', agent).replace('@CONTROL@', control)
with tempfile.TemporaryDirectory(prefix='pi-download-') as name:
    root = Path(name)
    # The fixture defines the Chromium types. Include the real implementation
    # directly, leaving only its Chromium SDK header paths stubbed.
    for header in re.findall(r'#include "((?:base|chrome|components|content)/[^"]+)"', source):
        target = root / header
        target.parent.mkdir(parents=True, exist_ok=True)
        target.touch()
    test = root / 'test.mm'
    test.write_text(unit)
    binary = root / 'check'
    subprocess.run(['xcrun', 'clang++', '-std=c++20', '-Wall', '-Werror', '-fobjc-arc',
                    '-framework', 'Foundation', '-I', root, '-I', engine, test, '-o', binary], check=True)
    subprocess.run([binary], check=True)
