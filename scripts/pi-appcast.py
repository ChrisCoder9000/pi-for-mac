#!/usr/bin/env python3
"""Build a signed Pi feed from an already packaged release. Never upload anything."""
import argparse
import base64
import email.utils
import hashlib
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
import zipfile


ROOT = Path(__file__).resolve().parents[1]
SIGN = ROOT / "vendor/sparkle/bin/sign_update"
SITE = "https://pi-browser.chrisss.me"
GITHUB = "https://github.com/ChrisCoder9000/pi-for-mac/releases/download"
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def app_metadata(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    require(app.name == "Pi.app" and info.get("CFBundleIdentifier") == "local.pi.desktop"
            and info.get("CFBundleExecutable") == "Pi", "Expected local.pi.desktop Pi.app")
    require(info.get("SUFeedURL") == f"{SITE}/updates/arm64.xml", "Wrong Pi feed URL")
    require(info.get("SURequireSignedFeed") is True, "Pi must require a signed feed")
    require(info.get("SUVerifyUpdateBeforeExtraction") is True
            and info.get("SUAllowsKeyRotationBeforeExtraction") is False,
            "Pi must verify with its pinned key before extraction")
    require(len(base64.b64decode(info["SUPublicEDKey"], validate=True)) == 32, "Invalid SUPublicEDKey")
    require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-pi\.[0-9]+", info["CFBundleShortVersionString"]),
            "Expected a Pi preview version")
    require(re.fullmatch(r"[1-9][0-9]*", info["CFBundleVersion"]), "Expected a numeric build")
    require(re.fullmatch(r"[0-9]+(\.[0-9]+){1,2}", info["LSMinimumSystemVersion"]),
            "Invalid minimum macOS version")
    notes = (app / "Contents/Resources/PiChangelog.txt").read_text(encoding="utf-8").strip()
    require(notes and len(notes.encode("utf-8")) <= 16384, "Missing or oversized Pi changelog")
    subprocess.run(["/usr/bin/lipo", app / "Contents/MacOS/Pi", "-verify_arch", "arm64"], check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", app], check=True)
    return info, notes


def check_url(url, archive, version):
    name = archive.name
    require(re.fullmatch(r"[A-Za-z0-9_-][A-Za-z0-9._-]*\.(dmg|zip)", name), "Expected a Pi DMG or ZIP")
    require(url == f"{GITHUB}/v{version}/{name}" or
            re.fullmatch(re.escape(SITE) + r"/(?:[A-Za-z0-9_-][A-Za-z0-9._-]*/)*" + re.escape(name), url),
            "Expected a matching Pi site or versioned Pi GitHub release URL")


def digest(stream):
    checksum = hashlib.sha256()
    for chunk in iter(lambda: stream.read(1024 * 1024), b""):
        checksum.update(chunk)
    return checksum.digest()


def manifest(app):
    """Include every file, executable bit and framework symlink without following links."""
    require(app.is_dir() and not app.is_symlink(), "Missing Pi.app in archive")
    entries = {}
    for path in app.rglob("*"):
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            require(path.resolve(strict=True).is_relative_to(app), "Link points outside Pi.app")
            value = os.fsencode(os.readlink(path))
        elif stat.S_ISDIR(mode):
            value = None
        else:
            require(stat.S_ISREG(mode), f"Invalid file {path}")
            with path.open("rb") as stream:
                value = digest(stream)
        entries[str(path.relative_to(app.parent))] = (stat.S_IFMT(mode), mode & 0o111, value)
    return entries


def verify_zip(archive, expected):
    # Compare directly, without extracting zip entries or following their symlinks.
    with zipfile.ZipFile(archive) as package:
        seen = set()
        for entry in package.infolist():
            name = entry.filename.rstrip("/")
            require(name not in seen, f"Duplicate ZIP entry {name}")
            seen.add(name)
            if name in ("Pi.app", "__MACOSX") and entry.is_dir():
                continue
            mode = entry.external_attr >> 16
            # ditto stores AppleDouble metadata either alongside or under __MACOSX.
            original = Path(name.removeprefix("__MACOSX/"))
            if entry.is_dir() and name.startswith("__MACOSX/") and (
                    str(original) == "Pi.app" or str(original) in expected):
                continue
            if original.name.startswith("._") and stat.S_ISREG(mode):
                target = str(original.with_name(original.name[2:]))
                if target == "Pi.app" or target in expected:
                    with package.open(entry) as stream:
                        require(stream.read(4) == b"\x00\x05\x16\x07", "Invalid AppleDouble metadata")
                    continue
            require(name in expected and stat.S_IFMT(mode) == expected[name][0], f"Unexpected ZIP entry {name}")
            with package.open(entry) as stream:
                if stat.S_ISLNK(mode):
                    value = stream.read(4097)
                else:
                    value = None if entry.is_dir() else digest(stream)
            require((stat.S_IFMT(mode), mode & 0o111, value) == expected[name], f"ZIP differs at {name}")
        require(expected.keys() <= seen, "ZIP is missing Pi files")


def verify_archive(archive, app):
    expected = manifest(app)
    if archive.suffix == ".zip":
        verify_zip(archive, expected)
        return
    with tempfile.TemporaryDirectory() as mount:
        volume = Path(mount).resolve()
        subprocess.run(["/usr/bin/hdiutil", "attach", "-readonly", "-nobrowse", "-noautoopen",
                        "-quiet", "-mountpoint", volume, archive], check=True)
        try:
            require({p.name for p in volume.iterdir() if p.suffix.lower() in (".app", ".pkg", ".mpkg")}
                    == {"Pi.app"}, "Expected a single Pi.app on the disk image")
            require(manifest(volume / "Pi.app") == expected, "DMG differs from Pi.app")
        finally:
            subprocess.run(["/usr/bin/hdiutil", "detach", "-quiet", volume], check=True)


def xml_bytes(info, notes, url, size, signature, *, experimental=False, preview=None):
    ET.register_namespace("sparkle", SPARKLE)
    sparkle = "{" + SPARKLE + "}"
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Pi for Mac"
    ET.SubElement(channel, "link").text = SITE + "/"
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "Pi " + info["CFBundleShortVersionString"]
    ET.SubElement(item, "pubDate").text = email.utils.formatdate(usegmt=True)
    if experimental:
        ET.SubElement(item, sparkle + "channel").text = "experimental"
    ET.SubElement(item, sparkle + "version").text = info["CFBundleVersion"]
    ET.SubElement(item, sparkle + "shortVersionString").text = info["CFBundleShortVersionString"]
    ET.SubElement(item, sparkle + "minimumSystemVersion").text = info["LSMinimumSystemVersion"]
    ET.SubElement(item, "description", {sparkle + "descriptionFormat": "plain-text"}).text = notes
    ET.SubElement(item, "enclosure", {sparkle + "edSignature": signature},
                  url=url, type="application/octet-stream", length=str(size))
    if preview is not None:
        channel.append(preview)
    ET.indent(rss)
    return ET.tostring(rss, encoding="utf-8", xml_declaration=True) + b"\n"


# Verify with the public key in the shipped app, independently of the signing account.
VERIFY = """
import Foundation
import CryptoKit
let args = CommandLine.arguments
let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: args[1])!)
for i in stride(from: 2, to: args.count, by: 2) {
    let bytes = try Data(contentsOf: URL(fileURLWithPath: args[i]), options: .mappedIfSafe)
    guard let signature = Data(base64Encoded: args[i+1]), key.isValidSignature(signature, for: bytes)
        else { exit(1) }
}
"""


def preserved_preview(path, info):
    """Retain the signed default release so a test release cannot hide it."""
    require(path.is_file() and path.stat().st_size <= 256 * 1024, "Expected a small signed Preview feed")
    data = path.read_bytes()
    trailer = re.search(rb"<!-- sparkle-signatures:\nedSignature: (\S+)\nlength: (\d+)\n-->\n?\Z", data)
    require(trailer and int(trailer[2]) == trailer.start(), "Missing Preview feed signature")
    payload = data[:trailer.start()]
    with tempfile.TemporaryDirectory() as tmp:
        unsigned = Path(tmp) / "preview"
        unsigned.write_bytes(payload)
        result = subprocess.run(["/usr/bin/xcrun", "swift", "-e", VERIFY, info["SUPublicEDKey"],
                                 unsigned, trailer[1].decode("ascii")])
        require(result.returncode == 0, "Invalid Preview feed signature")
    sparkle = "{" + SPARKLE + "}"
    items = [item for item in ET.fromstring(payload).findall("./channel/item")
             if item.find(sparkle + "channel") is None]
    require(len(items) == 1, "Expected one default Preview release")
    item = items[0]
    build = item.findtext(sparkle + "version", "")
    require(build.isdecimal() and int(build) < int(info["CFBundleVersion"]),
            "Experimental build must be newer than Preview")
    archive = item.find("enclosure")
    require(archive is not None and archive.get(sparkle + "edSignature"), "Missing Preview archive signature")
    url = archive.get("url", "")
    check_url(url, Path(url), item.findtext(sparkle + "shortVersionString"))
    return item


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path, required=True)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--url", required=True, help="HTTPS download URL ending with the archive name")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--key-file", type=Path, help="Explicit Sparkle private key file instead of Keychain")
    parser.add_argument("--experimental-with-preview", type=Path, metavar="SIGNED_XML",
                        help="Tag the new release experimental and retain the signed default Preview item")
    args = parser.parse_args()
    app, archive, output = (p.resolve() for p in (args.app, args.archive, args.output))
    require(output.suffix == ".xml" and not output.is_relative_to(app) and not args.output.is_symlink(),
            "Choose an XML output file outside Pi.app")
    signer = [SIGN, "--account", "local.pi.desktop.updates"]
    if args.key_file:
        key = args.key_file.resolve(strict=True)
        require(key != output and not key.is_relative_to(app), "Keep the signing key outside Pi.app and the feed")
        signer = [SIGN, "--ed-key-file", key]
    info, notes = app_metadata(app)
    version = info["CFBundleShortVersionString"]
    check_url(args.url, archive, version)
    previous = args.experimental_with_preview
    preview = preserved_preview(previous, info) if previous is not None else None
    with archive.open("rb") as stream:
        original = digest(stream)
    verify_archive(archive, app)
    signature = subprocess.check_output([*signer, "-p", archive], text=True).strip()
    xml = xml_bytes(info, notes, args.url, archive.stat().st_size, signature,
                    experimental=preview is not None, preview=preview)
    ET.fromstring(xml)  # Reject invalid XML characters before signing.
    output.parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        feed = Path(tmp) / "arm64.xml"
        unsigned = Path(tmp) / "payload"
        unsigned.write_bytes(xml)
        feed.write_bytes(xml)
        subprocess.run([*signer, "--disable-signing-warning", feed], stdout=subprocess.DEVNULL, check=True)
        data = feed.read_bytes()
        trailer = re.fullmatch(rb"<!-- sparkle-signatures:\nedSignature: (\S+)\nlength: (\d+)\n-->\n?",
                               data[len(xml):])
        require(data.startswith(xml) and trailer and int(trailer[2]) == len(xml), "Unexpected feed signature")
        result = subprocess.run(["/usr/bin/xcrun", "swift", "-e", VERIFY, info["SUPublicEDKey"],
                                 archive, signature, unsigned, trailer[1].decode("ascii")])
        require(result.returncode == 0, "Signatures did not verify against Pi.app SUPublicEDKey")
        # hdiutil may update checksum attributes even for a read-only mount.
        with archive.open("rb") as stream:
            require(digest(stream) == original, "Archive changed during signing")
        feed.replace(output)
    print(f"Verified signed Pi {version} feed for build {info['CFBundleVersion']} at {output}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError,
            plistlib.InvalidFileException, ET.ParseError, zipfile.BadZipFile) as error:
        sys.exit(f"Pi appcast failed: {error}")
