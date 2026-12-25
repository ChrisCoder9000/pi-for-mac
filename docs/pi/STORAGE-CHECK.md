# Pi Safe Storage packaging check

`scripts/package-pi.sh` checks the preview app before creating a disk image. The check runs
offline using Python's standard library. It reads the app's Info.plist and scans the Pi
executable and bundled Cra Framework binary without launching Pi, opening profiles or
accessing the Keychain.

Run either policy directly, or run the tests on disposable fixtures.

```sh
python3 scripts/verify-pi-storage.py --policy preview build/Pi.app
python3 scripts/verify-pi-storage.py --policy production build/Pi.app
python3 scripts/test-pi-storage.py
```

The preview policy requires `Cra Safe Storage` in both binaries and warns about the shared
service name. Use a disposable test account. The production policy requires
`Pi Safe Storage` in both and blocks Preview 11. Missing, mixed and stock Chrome or Chromium
markers fail the check. Repeated copies of the same name are allowed. The installer verifier
also compares the packaged app with the checked input byte for byte.

This is a check for known, NUL-delimited strings. It cannot establish which account or
service the running code selects. A compiler that inlines a string or a migration that
retains both names will require review. Independent storage still needs coordinated host
and engine changes, a signed build, and migration and isolation tests on disposable profiles.
