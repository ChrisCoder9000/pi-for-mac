# S32 device-only provider credential fixture

`python3 -B Tests/PiAcceptance/pi17-keychain/check_profile.py` exercises synthetic grant, expiry and namespace checks entirely offline. `bash Tests/PiAcceptance/pi9-privacy/run.sh` checks application behavior against an in-memory substitute and scans test exports and logs. Neither command needs a signing identity.

The optional device test uses a real Mac Keychain with fake values and a fresh `local.pi.fixture.keys.<UUID>` service on each run. It never uses the production identifier. Set `PI_TEST_IDENTITY` to an authorized signing identity. For a positive test, also set `PI_TEST_PROFILE` to a matching macOS profile granting the generated fixture identifier, such as a suitable wildcard profile. The script embeds that profile only in the temporary fixture. It requests the generated application identifier and its team, plus the same single fixture group when a group grant exists. No wildcard or browser group is requested in the resulting entitlements.

```sh
bash Tests/PiAcceptance/pi17-keychain/run.sh
env -u PI_TEST_PROFILE bash Tests/PiAcceptance/pi17-keychain/run.sh --expect-denied
```

The positive run checks an empty service, stores three independent synthetic keys, restarts the fixture to rotate one and remove another, checks all three on another launch, then removes all markers and confirms the service is empty. The denial run exercises the missing-entitlement path. No provider connection is attempted. A device run still requires macOS to validate the signature, profile and access group. Passing the offline script alone does not demonstrate device persistence.
