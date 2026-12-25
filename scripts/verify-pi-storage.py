"""Check service strings in the packaged Pi host and engine without running either."""
import argparse
import mmap
from pathlib import Path
import plistlib
import sys


EXPECTED = {"preview": "Cra Safe Storage", "production": "Pi Safe Storage"}
# Importers and other Chromium components also carry unrelated service names.
KNOWN = {*EXPECTED.values(), "Chromium Safe Storage", "Chrome Safe Storage"}


def bundle_file(app, relative):
    path = (app / "Contents" / relative).resolve(strict=True)
    if app not in path.parents or not path.is_file():
        raise ValueError(f"{relative} must be a regular file inside the app")
    return path


def service_marker(path, role):
    with path.open("rb") as binary, mmap.mmap(binary.fileno(), 0, access=mmap.ACCESS_READ) as data:
        found = set()
        for service in KNOWN:
            literal = service.encode("ascii") + b"\0"
            if data[:len(literal)] == literal or data.find(b"\0" + literal) >= 0:
                found.add(service)
    if len(found) != 1:
        raise ValueError(f"expected one known service in {role}, found {sorted(found)}")
    return found.pop()


def verify(app, policy):
    app = app.resolve(strict=True)
    with bundle_file(app, "Info.plist").open("rb") as info:
        metadata = plistlib.load(info)
    if not isinstance(metadata, dict) or metadata.get("CFBundleExecutable") != "Pi":
        raise ValueError("expected CFBundleExecutable to be Pi")
    host = service_marker(bundle_file(app, "MacOS/Pi"), "host")
    framework = bundle_file(app, "Frameworks/Cra Framework.framework/Cra Framework")
    engine = service_marker(framework, "engine")
    if host != engine:
        raise ValueError(f"marker mismatch (host: {host}, engine: {engine})")
    if host != EXPECTED[policy]:
        raise ValueError(f"{policy} requires {EXPECTED[policy]}, found {host}")
    print(f"PASS — {policy} storage markers match in host and engine ({host})")
    if policy == "preview":
        print("Warning: this preview shares the Cra service name. Use a disposable test account.",
              file=sys.stderr)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--policy", choices=EXPECTED, required=True)
    parser.add_argument("app", type=Path)
    args = parser.parse_args()
    try:
        verify(args.app, args.policy)
    except (OSError, RuntimeError, ValueError, plistlib.InvalidFileException) as error:
        sys.exit(f"Pi storage check failed: {error}")
