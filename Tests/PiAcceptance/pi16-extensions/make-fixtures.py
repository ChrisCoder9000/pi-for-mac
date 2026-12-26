#!/usr/bin/env python3
"""Regenerate these offline test packages with Chrome and an ephemeral signing key."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

chrome = os.environ.get("CHROME_APP_EXECUTABLE", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
out = Path(__file__).resolve().parents[2] / "Fixtures"
os.umask(0o077)
with tempfile.TemporaryDirectory() as work:
    root = Path(work)
    extension = root / "PiTest"
    extension.mkdir()
    key = extension.with_suffix(".pem")
    env = dict(os.environ, HOME=work, CFFIXED_USER_HOME=work)
    for version in (1, 2):
        manifest = {
            "manifest_version": 3,
            "name": "Pi Version Fixture",
            "version": f"{version}.0",
            "permissions": ["storage"],
            "action": {"default_title": "Pi Version Fixture"},
            "options_ui": {"page": "options.html", "open_in_tab": True},
        }
        (extension / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")
        (extension / "options.html").write_text(
            f'<!doctype html><title>Pi options v{version}</title><p>Fixture {version}</p>', encoding="utf-8"
        )
        args = [chrome, "--disable-background-networking", "--no-first-run",
                f"--user-data-dir={root / 'home'}", f"--pack-extension={extension}"]
        if key.exists():
            args.append(f"--pack-extension-key={key}")
        subprocess.run(args, cwd=work, env=env, check=True, timeout=25)
        extension.with_suffix(".crx").replace(root / f"PiVersion{version}.crx")
        if version == 1:
            public = subprocess.check_output(["openssl", "pkey", "-in", str(key), "-pubout", "-outform", "DER"])
            identifier = hashlib.sha256(public).hexdigest()[:32]
            fixture_id = "".join(chr(ord("a") + int(c, 16)) for c in identifier)
    scenario = out.parent / "Scenarios" / "pi-extension-update.scenario"
    text = scenario.read_text()
    old_id = text.split("pinExtension=", 1)[1].splitlines()[0]
    assert len(old_id) == 32 and set(old_id) <= set("abcdefghijklmnop")
    for version in (1, 2):
        name = f"PiVersion{version}.crx"
        (out / name).write_bytes((root / name).read_bytes())
    scenario.write_text(text.replace(old_id, fixture_id))
    print("Updated the two local extension packages and their test ID", fixture_id)
