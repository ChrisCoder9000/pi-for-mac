# Profile-scoped history and site data

Run from the repository root with an ad hoc local Pi build. Set `CRA_APP` to an absolute path for another local test bundle. On a Mac with multiple displays, `CRA_TEST_SCREEN` can name the display for the background windows.

```sh
bash Tests/PiAcceptance/pi16-clearing/run.sh
```

The optional `--core-only` argument runs the model checks without launching Pi. The browser cases also run individually.

```sh
python3 -IS Tests/PiAcceptance/pi16-clearing/profile.py --target Default
python3 -IS Tests/PiAcceptance/pi16-clearing/profile.py --target Work
```

Each case creates a disposable home, an independent copy of the two-profile sidebar fixture, synthetic autocomplete records and a local HTTP server. The two origins use `localhost` and `127.0.0.1` on a random port. All cookie values are test markers. No account is needed.

1. Visit both origins on both profiles, set four different cookie markers and block notifications on each. Give the same URL different page titles on each profile.
2. Reset one notification permission using Chromium's Settings page. Send its one-hour history deletion through the page's normal promise handler. Check the visible command-bar suggestions, then close Pi and open both Chromium History databases read-only. Check Pi's history and archive files separately.
3. Restart, confirm both profiles' cookies and permissions and recheck autocomplete. Clear site data on the chosen origin with Pi's page action. Restart once more and confirm the other three cookie markers survive.

The tests cover Chromium's stored origin choices. They do not request macOS notification access or use external signed-in services. Pi stores the last visit per profile and URL for autocomplete. The interval clear does not reconstruct older visits within the same profile. A legacy shared row with no attributable title keeps its URL in the command bar. Strict profile exports omit it until the profile records a fresh visit.

Related regression checks include late title updates after a profile clears its history, command-bar indexing and the browser manager.

```sh
bash scripts/test-store.sh
bash scripts/test-command-bar-index.sh
bash Tests/test-browser-manager.sh
```
