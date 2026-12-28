"""Limit the positive test signature to a disposable Pi Keychain fixture ID."""
import datetime
import plistlib
import re
import sys
import uuid


def entitlements(profile, token):
    # The bundle and therefore its Keychain service are unique for every run.
    bundle = "local.pi.fixture.keys." + str(uuid.UUID(token))
    grants = profile["Entitlements"]
    team = grants["com.apple.developer.team-identifier"]
    if not re.fullmatch(r"[A-Z0-9]{10}", team) or team not in profile["TeamIdentifier"]:
        raise ValueError("unexpected team")
    if profile["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
        raise ValueError("expired fixture profile")
    identifier = grants["com.apple.application-identifier"]
    prefix, _, allowed = identifier.partition(".")
    if not re.fullmatch(r"[A-Z0-9]{10}", prefix) or prefix not in profile["ApplicationIdentifierPrefix"]:
        raise ValueError("unexpected app prefix")

    def permits(pattern, value):
        return pattern == value or (pattern.endswith("*") and value.startswith(pattern[:-1]))

    if not permits(allowed, bundle):
        raise ValueError("fixture bundle not granted")
    full = prefix + "." + bundle
    claims = {"com.apple.application-identifier": full, "com.apple.developer.team-identifier": team}
    groups = grants.get("keychain-access-groups", [])
    if groups:
        if not isinstance(groups, list) or not any(permits(item, full) for item in groups):
            raise ValueError("fixture group not granted")
        # Never request the wildcard itself, or any of the browser's groups.
        claims["keychain-access-groups"] = [full]
    return claims


if __name__ == "__main__":
    try:
        result = entitlements(plistlib.loads(sys.stdin.buffer.read()), sys.argv[1])
    except (ValueError, KeyError, TypeError, AttributeError, IndexError, plistlib.InvalidFileException):
        raise SystemExit("Use an unexpired macOS profile granting the generated local.pi.fixture.keys.* identifier.")
    sys.stdout.buffer.write(plistlib.dumps(result))
