#!/usr/bin/env python3
"""Regenerate the incompatible update case with the crx3 0.0.4 test dependency."""
import json
import os
from pathlib import Path
import tempfile

from crx3 import creator, verifier

tests = Path(__file__).resolve().parents[2]
scenario = tests / "Scenarios" / "pi-extension-future-version.scenario"
text = scenario.read_text()
previous = text.split("pinExtension=", 1)[1].splitlines()[0]
assert len(previous) == 32 and set(previous) <= set("abcdefghijklmnop")
os.umask(0o077)
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    extension = root / "extension"
    extension.mkdir()
    key = str(root / "pair.pem")
    creator.create_private_key_file(key)
    ids = set()
    for version in (1, 2):
        manifest = {
            "manifest_version": 3,
            "name": "Pi Compatibility Fixture" if version == 1 else "Pi Future Fixture",
            "version": f"{version}.0",
            "permissions": ["storage"] if version == 1 else ["storage", "tabs"],
            "action": {"default_title": "Pi Compatibility Fixture"},
            "options_ui": {"page": "options.html", "open_in_tab": True},
            "minimum_chrome_version": "100" if version == 1 else "999",
        }
        (extension / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        (extension / "options.html").write_text(
            f'<!doctype html><title>Compatibility v{version}</title><p>Fixture {version}</p>', encoding="utf-8"
        )
        package = str(root / f"PiCompatibility{version}.crx")
        creator.create_crx_file(str(extension), key, package)
        result, header = verifier.verify(package)
        assert result == verifier.VerifierResult.OK_FULL
        ids.add(header.crx_id)
    assert len(ids) == 1
    identifier = ids.pop()
    for version in (1, 2):
        name = f"PiCompatibility{version}.crx"
        (tests / "Fixtures" / name).write_bytes((root / name).read_bytes())
    scenario.write_text(text.replace(previous, identifier))
    print("Verified both signatures and updated the test ID", identifier)
