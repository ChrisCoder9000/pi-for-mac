"""Only synthetic metadata. Never signs a binary or contacts a credential store."""
from datetime import datetime
import uuid
from fixture_entitlements import entitlements

token = str(uuid.uuid4())
team = "AAAAA00000"
full = team + ".local.pi.fixture.keys." + token
wildcard = team + ".*"
identifier = "com.apple.application-identifier"
team_key = "com.apple.developer.team-identifier"
groups = "keychain-access-groups"
claims = {identifier: wildcard, team_key: team, groups: [wildcard], "unrelated": True}
profile = {"ApplicationIdentifierPrefix": [team], "TeamIdentifier": [team],
           "ExpirationDate": datetime(2099, 1, 1), "Entitlements": claims}


def denied(candidate, name=token):
    try:
        entitlements(candidate, name)
    except ValueError:
        return
    raise AssertionError("Unexpected fixture entitlement")


assert entitlements(profile, token) == {identifier: full, team_key: team, groups: [full]}
narrow = {**claims, identifier: team + ".local.pi.fixture.keys.*", groups: []}
assert entitlements({**profile, "Entitlements": narrow}, token) == {identifier: full, team_key: team}
denied(profile, "local.pi.desktop")
denied({**profile, "ExpirationDate": datetime(2000, 1, 1)})
denied({**profile, "TeamIdentifier": ["BBBBB00000"]})
denied({**profile, "ApplicationIdentifierPrefix": ["BBBBB00000"]})
denied({**profile, "Entitlements": {**claims, identifier: team + ".local.pi.desktop"}})
denied({**profile, "Entitlements": {**claims, groups: [team + ".local.pi.desktop"]}})
print("PASS two synthetic profile grants and six invalid namespace, identity or expiration scenarios")
