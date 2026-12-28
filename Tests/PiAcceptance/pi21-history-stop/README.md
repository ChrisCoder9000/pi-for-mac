# Stop an active Chromium history import

Run on an idle Mac with an ad hoc local Pi build, an unlocked graphical session and existing Accessibility permission. The script creates and removes its own virtual display. Do not wrap it in another virtual display command or run it beside another Pi harness.

~~~sh
PI_TEST_ROOT=/path/to/scratch CRA_APP=/path/to/Pi.app \
  bash Tests/PiAcceptance/pi21-history-stop/run.sh
~~~

The checker creates a disposable home and both browser profiles. It seeds distinct prior visits at the same address, launches again with 180,003 synthetic history rows, selects **Stop…** on the pending job and chooses **Cancel**. Once a real Chromium search sees the first marker, it finds the active Default row, opens its native confirmation and chooses **Stop Import**. It checks the queue and opens the synthetic Chromium databases read-only after normal shutdown. The committed visits must be an exact prefix of the source after the existing URL is skipped. A cold launch waits through automatic retry, verifies the same prefix and checks both original profile records.

The button helper requires the expected executable, a child of the test parent and a window on the dedicated display. It never prompts for Accessibility permission, moves the pointer, sends global input or changes an installed Pi. All three launches must exit normally. A teardown timeout or a missing native confirmation fails the test. The cancellation boundary is a Chromium statement of up to 499 rows. Previously delivered pages may remain.
