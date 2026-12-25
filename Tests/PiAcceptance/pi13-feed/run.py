#!/usr/bin/env python3
"""Exercise the real Sparkle tools using disposable files. Never consult Keychain."""
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile


ROOT = Path(__file__).resolve().parents[3]
SCRIPT = ROOT / "scripts/pi-appcast.py"
SIGN = ROOT / "vendor/sparkle/bin/sign_update"
SITE = "https://pi-browser.chrisss.me/updates"
SPARKLE = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
NOTES = "Test <only> & π\nNever load <script> or ]]> as markup."


class PiFeed(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.work = Path(temp.name).resolve()
        cls.app = cls.work / "Pi source/Pi.app"
        cls.key = cls.work / "test.key"
        cls.wrong = cls.work / "other.key"
        cls.output = cls.work / "output/arm64.xml"
        cls.archive = cls.work / "Pi.zip"
        cls.plist = cls.app / "Contents/Info.plist"
        cls.notes = cls.app / "Contents/Resources/PiChangelog.txt"
        cls.notes.parent.mkdir(parents=True)
        cls.notes.write_text(NOTES + "\n", encoding="utf-8")
        (cls.notes.parent / "Link").symlink_to(cls.notes.name)
        exe = cls.app / "Contents/MacOS/Pi"
        exe.parent.mkdir()
        subprocess.run(["xcrun", "clang", "-arch", "arm64", "-x", "c", "-", "-o", exe],
                       input=b"int main(void) {return 0;}", check=True)
        public = subprocess.check_output(["xcrun", "swift", "-e", """
            import CryptoKit
            import Foundation
            for file in CommandLine.arguments.dropFirst() {
                let key = Curve25519.Signing.PrivateKey()
                try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath:file))
                print(key.publicKey.rawRepresentation.base64EncodedString())
            }
            """, cls.key, cls.wrong], text=True).splitlines()[0]
        cls.info = {
            "CFBundleName": "Pi", "CFBundleIdentifier": "local.pi.desktop",
            "CFBundleExecutable": "Pi", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "0.1.0-pi.13", "CFBundleVersion": "123456",
            "LSMinimumSystemVersion": "14.0", "SUFeedURL": SITE + "/arm64.xml",
            "SURequireSignedFeed": True, "SUPublicEDKey": public,
            "SUVerifyUpdateBeforeExtraction": True, "SUAllowsKeyRotationBeforeExtraction": False,
        }
        cls.plist.write_bytes(plistlib.dumps(cls.info))
        subprocess.run(["codesign", "--force", "--sign", "-", cls.app], check=True)
        subprocess.run(["ditto", "-c", "-k", "--keepParent", cls.app, cls.archive], check=True)

    def publish(self, *, archive=None, url=None, key=None, app=None, error=None, previous=None):
        archive = archive or self.archive
        before = self.output.read_bytes() if self.output.exists() else None
        result = subprocess.run([sys.executable, SCRIPT, "--app", app or self.app, "--archive", archive,
                                 "--output", self.output, "--url", url or f"{SITE}/{archive.name}",
                                 "--key-file", key or self.key,
                                 *(["--experimental-with-preview", previous] if previous else [])], capture_output=True, text=True)
        if error:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
            self.assertEqual(self.output.read_bytes() if self.output.exists() else None, before)
            return
        self.assertEqual(result.returncode, 0, result.stderr)
        self.verify(self.output)
        item = ET.parse(self.output).find("channel/item")
        self.assertEqual(item.findtext(SPARKLE + "version"), "123456")
        self.assertEqual(item.findtext(SPARKLE + "shortVersionString"), "0.1.0-pi.13")
        self.assertEqual(item.findtext(SPARKLE + "minimumSystemVersion"), "14.0")
        self.assertEqual(item.findtext("description"), NOTES)
        self.assertEqual(item.find("description").get(SPARKLE + "descriptionFormat"), "plain-text")
        enclosure = item.find("enclosure")
        self.assertEqual(enclosure.get("url"), url or f"{SITE}/{archive.name}")
        self.assertEqual(int(enclosure.get("length")), archive.stat().st_size)
        signature = enclosure.get(SPARKLE + "edSignature")
        self.verify(archive, signature)
        return signature

    def verify(self, file, *signatures, valid=True):
        result = subprocess.run([SIGN, "--ed-key-file", self.key, "--verify", file, *signatures],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, valid, result.stderr)

    def test_signed_zip_and_feed_detect_edits(self):
        signature = self.publish(url="https://github.com/ChrisCoder9000/pi-for-mac/releases/"
                                     "download/v0.1.0-pi.13/Pi.zip")
        bad = self.work / "edited.zip"
        bad.write_bytes(self.archive.read_bytes() + b"x")
        self.verify(bad, signature, valid=False)
        edited = self.work / "edited.xml"
        edited.write_bytes(self.output.read_bytes().replace(b"123456", b"123457"))
        self.verify(edited, valid=False)

    def test_experimental_keeps_signed_default(self):
        self.publish()
        previous = self.work / "prior.xml"
        payload = self.output.read_bytes().split(b"<!-- sparkle-signatures:")[0]
        previous.write_bytes(self.output.read_bytes())
        self.publish(previous=previous, error="newer than Preview")
        previous.write_bytes(self.output.read_bytes().replace(b"123456", b"123455"))
        self.publish(previous=previous, error="Invalid Preview feed signature")
        previous.write_bytes(payload.replace(b"123456", b"123455"))
        subprocess.run([SIGN, "--ed-key-file", self.key, "--disable-signing-warning", previous],
                       stdout=subprocess.DEVNULL, check=True)
        self.publish(previous=previous)
        new, default = ET.parse(self.output).findall("channel/item")
        self.assertEqual(new.findtext(SPARKLE + "channel"), "experimental")
        self.assertIsNone(default.find(SPARKLE + "channel"))
        self.assertEqual(default.findtext(SPARKLE + "version"), "123455")
        self.assertEqual(default.find("enclosure").attrib, ET.parse(previous).find("channel/item/enclosure").attrib)

    def test_signed_dmg(self):
        dmg = self.work / "Pi.dmg"
        subprocess.run(["hdiutil", "create", "-quiet", "-format", "UDZO", "-fs", "HFS+",
                        "-srcfolder", self.app.parent, dmg], check=True)
        self.publish(archive=dmg)

    def test_wrong_signer_preserves_previous_feed(self):
        self.publish()
        self.publish(key=self.wrong, error="SUPublicEDKey")

    def test_wrong_archive(self):
        stale = self.work / "stale.zip"
        with zipfile.ZipFile(self.archive) as source, zipfile.ZipFile(stale, "w") as target:
            for entry in source.infolist():
                data = source.read(entry)
                if entry.filename.endswith("PiChangelog.txt"):
                    data += b"extra"
                target.writestr(entry, data)
        self.publish(archive=stale, error="ZIP differs")
        with zipfile.ZipFile(stale, "w") as target:
            target.writestr("Another.app/Contents/Info.plist", b"")
        self.publish(archive=stale, error="Unexpected ZIP entry")

    def test_disabled_or_misdirected_profile(self):
        app = self.work / "invalid/Pi.app"
        plist = app / "Contents/Info.plist"
        plist.parent.mkdir(parents=True)
        for field, value, message in [
            ("CFBundleIdentifier", "other.browser", "local.pi.desktop"),
            ("SUFeedURL", "https://example.com/arm64.xml", "Wrong Pi feed URL"),
            ("SURequireSignedFeed", False, "signed feed"),
            ("SUVerifyUpdateBeforeExtraction", False, "before extraction"),
            ("SUAllowsKeyRotationBeforeExtraction", True, "before extraction"),
            ("SUPublicEDKey", "", "SUPublicEDKey"),
            ("CFBundleVersion", "1.2", "numeric build"),
            ("CFBundleShortVersionString", "0.0.0-dev", "preview version"),
        ]:
            with self.subTest(field=field):
                plist.write_bytes(plistlib.dumps({**self.info, field: value}))
                self.publish(app=app, error=message)

    def test_wrong_url(self):
        for url in ["http://pi-browser.chrisss.me/Pi.zip", SITE + "/../Pi.zip",
                    SITE + "/other.zip", "https://pi-browser.chrisss.me.example.com/Pi.zip",
                    "https://github.com/ChrisCoder9000/pi-for-mac/releases/download/v0.1.0-pi.11/Pi.zip"]:
            with self.subTest(url=url):
                self.publish(url=url, error="release URL")


if __name__ == "__main__":
    os.umask(0o077)
    unittest.main(verbosity=2)
