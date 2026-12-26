# Pi update rehearsal

Build Pi Preview 13 or newer with `bash build-local.sh`, then run this on a Mac with a graphical login.

```sh
python3 -I -S Tests/PiAcceptance/pi13-update/run.py --case all
```

The default case is `auto`. Running all cases exercises eight paths on Preview 13 and adds two channel checks on Preview 14 and newer. Each case starts with a fresh temporary copy of `build/Pi.app` and a synthetic newer version built from the same executable. The runner reads the current version and build from the app. It increments both the preview number and the numeric build for the test release. A Preview 13 build exercises a synthetic update to 14. A Preview 14 build exercises a synthetic update to 15. The script does not publish a release or replace an installed browser.

| Case | What it checks |
| --- | --- |
| `auto` | A scheduled check downloads the update. The sidebar opens a review with notes. Remind Me Later dismisses it. Reopening offers Install and Relaunch. |
| `quit` | The same staged update installs when the browser quits. Pi stays closed until opened again. |
| `notify` | With automatic downloads off, the offer and notes appear before any archive request. A manual check after deferring lets the user download, install and relaunch. |
| `disabled` | With scheduled checks off, an overdue check stays quiet at launch. A manual check still finds the release. |
| `reject-feed` | An appcast signed with the wrong key produces an error before any archive request. |
| `reject-archive` | A signed feed with an archive signed by a different key fails to install. |
| `feed-unavailable` | HTTP 503 leaves a scheduled check quiet. A manual check shows an error. |
| `archive-interrupted` | The server advertises the complete signed ZIP and cuts the response short. The download reports an error. |
| `channel-default` | With the standard preferences, a signed experimental release stays hidden during a scheduled check. Checking manually reports that Pi is current. |
| `channel-opt-in` | With `pi.update.experimental` enabled, the experimental offer and its notes appear. Both channel checks disable automatic downloads and verify that Pi makes no archive request. |

Both network failure cases verify the previous signed app, profile and Space IDs, update and browser preferences, and the same open tab after restarting.

The installation cases verify the incoming version, numeric build, bundle identifier, code signature, retained tab ID, automatic changelog, reopening the notes, the up-to-date state and a further launch without a repeated popup. The checks use Pi's command file, updater actions and SwiftUI click targets inside the fixture. They do not send clicks to other apps.

## Isolation

The script generates disposable signing keys with CryptoKit, creates a ZIP with ditto, serializes the feed with the release script and signs both files with the bundled Sparkle tools. A loopback server serves only the two signed files. Each app has its own temporary home and browser profile, with test URL handlers removed. Browser preferences use the reserved `local.pi.desktop.updatetest` domain. The test refuses a preexisting domain and removes its own preferences afterward. Run the cases sequentially.

Use `--prepare-only` to validate temporary signatures and packaging without launching the browser or changing preferences. Only the complete runs exercise the installed Sparkle framework. The fixtures do not test notarization, a public CDN or an actual published update.

## Upgrade across distinct builds

To check persisted windows, profiles, tabs and default browser handlers through an upgrade from Preview 16 to Preview 17, pass the saved Preview 16 bundle to the separate profile rehearsal. It launches each build on the same disposable profile.

```sh
bash Tests/PiAcceptance/pi6-upgrade/run.sh "/absolute/path/to/Pi Preview 16 Release/Pi.app"
```
