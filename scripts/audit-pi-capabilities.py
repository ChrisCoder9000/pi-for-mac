#!/usr/bin/env python3
"""Read Pi's packaged signatures, entitlements and permission text without launching it."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

APP_ID = "local.pi.desktop"
CONTAINER = "iCloud.local.pi.desktop"  # CraCore CloudSync.containerID
HOST = "Contents/MacOS/Pi"
# Mach-O header magics including universal binaries. Only arm64 is supported in Pi.
MAGICS = {bytes.fromhex(m) for m in "feedface cefaedfe feedfacf cffaedfe cafebabe bebafeca cafebabf bfbafeca".split()}
# MacUsageDescriptions.required and Pi's browser import prompt.
USAGE = {"NS" + role + "UsageDescription" for role in (
    "Camera", "Microphone", "AudioCapture", "Location", "BluetoothAlways", "LocalNetwork", "AppData")}
DEV_ID = ("anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
          "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def tool(name, *args):
    result = subprocess.run(["/usr/bin/" + name, *args], capture_output=True)
    require(result.returncode == 0, f"{name} failed for {args[-1]}: {result.stderr.decode(errors='replace').strip()}")
    return result


def inspect(path, relative, adhoc):
    requirement = [] if adhoc else ["-R=" + DEV_ID]
    tool("codesign", "--verify", "--strict", *requirement, path)
    arch = tool("lipo", "-archs", path).stdout.decode().split()
    require(arch == ["arm64"], f"Unsupported slices {arch} in {relative}")
    signed = tool("codesign", "-d", "--verbose=4", "--entitlements", "-", "--xml", path)
    details = signed.stderr.decode(errors="replace").splitlines()
    fields = dict(line.split("=", 1) for line in details if "=" in line)
    flags = re.search(r" flags=(0x[0-9a-fA-F]+)", fields.get("CodeDirectory v", ""))
    require(flags and fields.get("Identifier") and fields.get("CDHash"), f"Missing signature details in {relative}")
    runtime = bool(int(flags[1], 16) & 0x10000)
    team = fields.get("TeamIdentifier")
    if adhoc:
        require(fields.get("Signature") == "adhoc" and team in (None, "not set"), f"Expected ad hoc signing on {relative}")
        team = None
    else:
        require(runtime and fields.get("Timestamp") and team and team != "not set", f"Incomplete Developer ID signing on {relative}")
    claims = plistlib.loads(signed.stdout) if signed.stdout else {}
    require(not any(k in claims for k in ("get-task-allow", "com.apple.security.get-task-allow")),
            f"Debugging entitlement on {relative}")
    return dict(path=relative, architecture=arch[0], identifier=fields["Identifier"], team=team,
                authorities=[line[10:] for line in details if line.startswith("Authority=")],
                cdHash=fields["CDHash"], timestamp=fields.get("Timestamp"), runtime=runtime,
                appSandbox=claims.get("com.apple.security.app-sandbox") is True,
                entitlements=claims, ticket=fields.get("Notarization Ticket"))


def strings(value):
    if isinstance(value, str):
        return [value]
    return [v for v in value if isinstance(v, str)] if isinstance(value, list) else []


def capabilities(host, usage):
    claims = host["entitlements"]
    containers = strings(claims.get("com.apple.developer.icloud-container-identifiers"))
    services = strings(claims.get("com.apple.developer.icloud-services"))
    return dict(browserPasskeys=claims.get("com.apple.developer.web-browser.public-key-credential") is True,
                keychainGroups=strings(claims.get("keychain-access-groups")),
                cloudKitContainer=CONTAINER, hasCloudKitContainer=CONTAINER in containers,
                cloudKitSigned=CONTAINER in containers and any(s in services for s in ("CloudKit", "*")),
                pushEnvironment=claims.get("com.apple.developer.aps-environment"),
                hasDocumentsContainer=CONTAINER in strings(claims.get("com.apple.developer.ubiquity-container-identifiers")),
                appleEventsEntitlement=claims.get("com.apple.security.automation.apple-events") is True,
                appleEventsUsageText=bool(usage.get("NSAppleEventsUsageDescription")))


def inventory(root, adhoc=False, expected_team=None):
    root = root.resolve(strict=True)
    require(root.is_dir(), f"No app at {root}")
    tool("codesign", "--verify", "--deep", "--strict", root)
    binaries, bundles = [], {}
    for folder, dirs, names in os.walk(root, onerror=raise_error):
        dirs.sort()
        for name in sorted(names):
            path = Path(folder) / name
            if path.is_symlink() or not path.is_file():
                continue
            relative = str(path.relative_to(root))
            if name == "Info.plist":
                info = plistlib.loads(path.read_bytes())
                bundles[relative] = dict(identifier=info.get("CFBundleIdentifier"),
                    version=info.get("CFBundleShortVersionString"), build=info.get("CFBundleVersion"),
                    executable=info.get("CFBundleExecutable"),
                    usage={k: v for k, v in info.items() if k.endswith("UsageDescription")})
            with path.open("rb") as f:
                if f.read(4) in MAGICS:
                    binaries.append(inspect(path, relative, adhoc))
    metadata = bundles.get("Contents/Info.plist", {})
    host = next((b for b in binaries if b["path"] == HOST), None)
    require(host and metadata.get("identifier") == host["identifier"] == APP_ID and metadata["executable"] == "Pi",
            "Pi executable or identifier mismatch")
    team = expected_team or host["team"]
    require(all(b["team"] == team for b in binaries), "Unexpected signing team in bundle")
    usage = metadata["usage"]
    missing = sorted(key for key in USAGE if not isinstance(usage.get(key), str) or not usage[key].strip())
    require(not missing, f"Missing Pi permission descriptions: {missing}")
    counts = dict(machO=len(binaries), bundlePlists=len(bundles), usageDescriptions=len(usage),
                  runtime=sum(b["runtime"] for b in binaries), timestamps=sum(bool(b["timestamp"]) for b in binaries),
                  appSandbox=sum(b["appSandbox"] for b in binaries))
    return dict(version=metadata["version"], build=metadata["build"], team=team,
                provisioningProfile=(root / "Contents/embedded.provisionprofile").is_file(),
                summary=counts, capabilities=capabilities(host, usage), binaries=binaries, bundles=bundles)


def raise_error(error):
    raise error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("signed", type=Path, help="Developer ID build of Pi.app")
    parser.add_argument("--team", help="expected Apple Developer Team ID")
    parser.add_argument("--adhoc", type=Path, help="optional locally built ad hoc Pi.app")
    args = parser.parse_args()
    if args.team is not None and not re.fullmatch(r"[A-Z0-9]{10}", args.team):
        parser.error("--team requires a 10-character Apple Developer Team ID")
    signed = inventory(args.signed, expected_team=args.team)
    report = {"developerID": signed}
    if args.adhoc:
        local = inventory(args.adhoc, adhoc=True)
        report["adHoc"] = local
        def by_path(build):
            return {b["path"]: b for b in build["binaries"]}
        a, b = by_path(signed), by_path(local)
        common = sorted(a.keys() & b.keys())
        report["comparison"] = dict(onlyDeveloperID=sorted(a.keys() - b.keys()), onlyAdHoc=sorted(b.keys() - a.keys()),
            changedIdentifiers=[p for p in common if a[p]["identifier"] != b[p]["identifier"]],
            changedEntitlements=[p for p in common if a[p]["entitlements"] != b[p]["entitlements"]],
            sameUsageText=signed["bundles"]["Contents/Info.plist"]["usage"] == local["bundles"]["Contents/Info.plist"]["usage"])
    print(json.dumps(report, indent=2, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        sys.exit(f"Pi capability audit failed: {error}")
