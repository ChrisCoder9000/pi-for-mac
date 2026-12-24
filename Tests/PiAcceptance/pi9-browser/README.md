# Concurrent downloads in two profiles

After building Pi, run the following from the source directory in an isolated test account.

```sh
bash Tests/PiAcceptance/pi9-browser/route.sh
CRA_APP="$PWD/build/Pi.app" bash Tests/PiAcceptance/pi9-browser/run.sh
```

The first check compiles the application's transfer index and tests IDs near zero and the upper bound, repeated callbacks, stale selections, private browsing and mixed browser engines. The browser check uses a temporary test home, a named test pasteboard, and a loopback server. Set `PI_BROWSER_ROOT` to an existing scratch folder to store its logs. Each run prints the path containing `transfers.json`. A successful scenario launch alone does not establish that the saved files matched.

The server holds two distinct 256 KiB files with identical names at 25 percent until the scenario releases each response. Two fresh profiles both use the same Chromium download ID. The test checks the rows and ensures that stale pause, resume and cancel requests cannot reach an arbitrary profile. The profile's own Downloads tab must open from the row menu. After one response completes, the second should respond to pause and resume. The cancellation variant stops that response. After restarting, the test compares the exact files, their profile ownership, request count and Library history.

The installed Chromium bridge accepts only a numeric ID when selecting a transfer. During a collision Pi suppresses the ambiguous global commands. For ordinary profiles Pi offers the owning profile's Downloads tab instead. No normal history page is opened for a private transfer. The browser assertions verify which tab opens. They do not operate controls inside Chromium's own Downloads page.
