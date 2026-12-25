# Preview 12 browser checks

Run the integration cases against the Apple silicon build from the repository root.

~~~sh
bash Tests/PiAcceptance/pi12-browser/run.sh
bash Tests/PiAcceptance/pi12-browser/run.sh pi12-welcome-upper pi12-welcome-lower
bash Tests/PiAcceptance/pi12-browser/run.sh sync-title-blink pi12-sync-unapproved
~~~

The script copies scenarios and fixtures into a separate test directory. Each case uses a fresh test home and the synthetic browser profiles. The host resolver allows loopback, and Chromium background networking is disabled by a command-line flag. The printed folder contains the scenario logs. Keep the fixture port available while a scenario is running.

Pi opens its own welcome sheet before the browser list. Two cases send Shift-Command-I to the sheet using an uppercase or lowercase event. A third chooses Start Empty and opens the import command. Every path checks the original ordering assertions and the import window capture. These are synthetic inputs to a background app.

The Arc sidebar case starts with a full source preview and narrows it. Selecting every category at the later step must leave the archive empty. The test then clears the selection, chooses the pins of one Space, checks that a review is required and confirms the fixture import. The separate pi12-import test traces what the readers open.

The original title-change scenario predates Pi’s per-device sync consent. Its approved run uses a temporary test device and a matching test-only state file. The unapproved run uses the original state file, with zero writes required. Both use a local directory in place of iCloud.
