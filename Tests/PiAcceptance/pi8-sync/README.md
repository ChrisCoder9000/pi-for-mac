# S06 simultaneous Note and visual Boost edits

On macOS, use Xcode's Swift compiler and the extracted Pi source directory. Run this from the directory containing this file.

```sh
bash run.sh /absolute/path/to/extracted/pi
```

If this folder lives at `Tests/PiAcceptance/pi8-sync` inside the extracted source tree, run `bash Tests/PiAcceptance/pi8-sync/run.sh` from the source root. The first run may build the shared CraCore test library in the source tree's build cache. Per-run profiles, documents and the executable use a disposable directory.

Two tasks use separate profile stores in one process. They edit Notes and visual Boosts from identical starting IDs. Pi serializes writes on the main actor. The fixture assembles version 1 document archives directly, then exercises the production reader and the file-private restore actions. It uses the project’s recovery bridge for browser dependencies and small JSON file writes. No real cloud, browser sessions, AppKit windows or user data are involved. This checks manual recovery from competing snapshots. It does not exercise automatic two-way folder synchronization.

The final checks reject incomplete restores even if an action bypasses row selection. They also verify that the original stays editable, a duplicate ID does not block the valid sibling, conflicting filenames do not select an arbitrary image, and retry saves the exact bytes reviewed. The Preview 8 failure is now a required assertion.

For the publishing and keyboard checks, run these from the source root.

```sh
bash scripts/test-pi-selected-sync.sh
bash scripts/test-pi-shortcuts.sh
```

The first checks all 255 nonempty category combinations. It verifies an explicit shortcut clear and compares the complete published folder byte for byte before and after a required Note image goes missing. The second checks conflicts and restart persistence in the shortcut importer.
