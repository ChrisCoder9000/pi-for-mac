# S04 first-pair folder sync

Run from the Pi source root on macOS with Xcode's Swift compiler.

```sh
bash Tests/PiAcceptance/pi12-sync/run.sh
```

A standalone copy of this folder also accepts `bash run.sh /absolute/path/to/Pi`. The script uses the production store harness's compiler inputs and shared CraCore build cache. It creates two disposable app homes, a local provider folder and a test executable. The script removes these on exit.

Studio publishes two generations of a sidebar with an Easel picture. Laptop brings its own Spaces, web tabs, private Note, shortcut choices and download location. Each launch uses a new process. The fixture checks cancellation, an unanswered preview across relaunch, revised data on either side, malformed shortcuts, an incomplete publication and a failed picture transfer. The service logs a picture error during that deliberate interruption.

After approval, the fixture verifies the saved identity of each Space and tab, the shortcut conflict outcome, the picture bytes and all published hashes. Both devices poll the merged bundle again after restart. A duplicate write fails the test.

This exercises the folder service below the Settings UI. All URLs are synthetic. No browser windows, accounts or network providers are required.

A final pairing starts with identical Spaces and changes one shortcut. The test checks the new manifest’s parent, verifies that preparing the picture leaves the old manifest untouched and checks all published bytes after three additional polls. The other process must receive the new shortcut without duplicating any Space.

## Selective two-way sync

The same command exercises every subset of four categories. The empty selection is refused. Selecting all four follows the original full-folder protocol above. The other fourteen choices each run in a separate disposable pair of app homes. Each pair launches six fresh processes.

1. Studio publishes only the selected files. The test verifies the exact category set, attachment references and hashes.
2. Laptop reviews the merge. It cannot replace either side. An interruption during picture transfer leaves the preview open, then a retry merges once.
3. Studio receives the result and preserves its own Spaces, private rows and unselected files.
4. Laptop reopens the same manifest and polls repeatedly. Neither side should duplicate data or publish a new revision.
5. Laptop changes all excluded categories, verifies the provider is byte-identical, then changes all included categories.
6. Studio receives only the approved edits. A copied sync approval cannot authorize another Mac.

The Easels-only case also loses the second source image halfway through local staging, supplies a manifest with the wrong category set and delays a provider image until after its manifest. Each case must leave the previous data intact. The intentional transfer failures log diagnostic messages.

The suite holds outbound and inbound work while sync is disabled, switches to a settings-only folder during a pending send and disables sync after local staging. No delayed copy may install an image or publish a manifest. Two conflicting pictures have the expected file name but different PNG pixels. One already exists and the other arrives during staging. Both local originals and the provider copy must survive. A local PNG matching the provider after sanitization keeps its private metadata. The shortcuts-only check also verifies that an unreadable overrides file cannot publish a reset.

Use the same choices on both Macs. Pi keeps a distinct stream under `Pi/Two-way-<mask>` for each partial selection. Spaces, tabs, Favorites and profile names share one switch. The other switches control browser settings, keyboard shortcuts and Easels with pictures. Choosing a different stream leaves the previous folder intact. This suite simulates a local provider and does not establish how a remote service resolves simultaneous changes.

Run `bash Tests/PiAcceptance/pi12-ui/run.sh` separately to test all sixteen checkbox combinations and render the pairing review in light and dark appearances.
