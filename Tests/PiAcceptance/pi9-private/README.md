# Private window regression checks

Run from the Pi root. The test creates a fresh access-restricted directory, a generated offline ZIP, a small local HTML page and an empty Arc source. The browser and its private profile receive only loopback URLs. The address bar displays search URLs without following them.

```sh
suite=Tests/PiAcceptance/pi9-private
CRA_APP="$PWD/build/Pi.app" PI_TEST_ROOT="$PWD/build/check-private" \
  bash "$suite/browser.sh"
```

Use the directory printed after “Private test results in” as the value of `work`.

```sh
bash "$suite/bookmarks.sh" "$work"
python3 -IS "$suite/verify.py" "$work"
```

The runner uses the in-app Markdown exporter while private browsing is open, after closing the private window, and after restarting Pi. It records the saved sidebar each time. The native harness runs the bookmark HTML serializer against these copies with the store’s child and tab traversal methods. This checks the serializer without opening a save panel. A second launch opens a different page so the pinned control appears as a possible tab switch in the normal command bar. The final check reads only the test profiles, including the normal History database in read-only mode. If the download test ran separately, pass its output directory as a second argument to verify.py.

The test does not exercise a live save panel, cloud sync, actual user profiles or the wording of a private download notice.
