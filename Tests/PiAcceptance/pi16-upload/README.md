# Browser file inputs in two windows

Run on a signed-in test Mac with an ad hoc local Pi build. Set `CRA_APP` to an absolute path to the development app if it isn't at `build/Pi.app`.

```sh
bash Tests/PiAcceptance/pi16-upload/run.sh
```

The test creates a fresh browser home and two synthetic profiles. The two recipient pages are local HTML files with no upload endpoint and a policy blocking outside resources. It uses no Finder automation or physical clicks. The development app opens real native sheets and cancels them through Pi’s isolated test command file.

Each window has a different file tree with the same names. The sibling folders `Drafts` and `Drafts-old` both contain nested `same.txt` files with unique marker text. Chromium’s test protocol supplies only the chosen paths to the actual multiple-file and folder inputs. The page reads the files and reports the receiving window, trusted events, relative paths, count, contents, input focus and document focus. A cancellation must preserve other inputs. Every operation must leave the other window untouched.

The suite also cancels the File System Access file and directory pickers, then routes two files through Pi’s page drag handlers. A separate AppKit test checks cleanup of a stale file promise on a unique test pasteboard. It does not exercise clicking **Open** in the native chooser, physically dragging from Finder or receiving a promised file from another application.

For a foreground pass on the temporary test display, use the following command.

    PI_TEST_UPLOAD_FOCUS=1 bash scripts/virtual-display.sh 1728 1117 2 -- bash Tests/PiAcceptance/pi16-upload/run.sh

Before sampling focus, this variation selects the actual recipient window and clicks an empty location inside its synthetic page. It verifies the native front window and recipient DOM focus. Chromium can report DOM focus for two independent web views. All original assertions on the other page, native sheets, file contents and focus after cancel still apply. The default run keeps the prior background behavior.

To reproduce a chooser opened from a background window while its sibling is active, run this additional mode on the temporary display.

    PI_TEST_UPLOAD_FOCUS=1 PI_TEST_UPLOAD_SIBLING=1 bash scripts/virtual-display.sh 1728 1117 2 -- bash Tests/PiAcceptance/pi16-upload/run.sh

Before each cancellation, the harness moves the keyboard from the picker owner to the other synthetic page. It sends a click through Pi’s AppKit test event queue because a Chromium protocol click alone can leave both documents reporting focus. It requires the owner to have lost document focus before opening the sheet. Two consecutive native window observations must agree before and after cancellation. The harness does not reactivate the window on return. It still checks recipient, document focus, selected files and unchanged sibling state. File assignment and drops target the same recipients as in the foreground run.

The last mode requires a test session where macOS allows the isolated Pi process to take the keyboard. It uses the project’s front-app helper once, targeting the disposable child on the test display. It keeps `CRA_TEST_BACKGROUND=1` for isolated test storage and requests `PI_TEST_FOREGROUND=1` with matching temporary data directories. The test stops if the keyboard or document focus precondition fails. The foreground mode alone checks Chromium focus and Pi's front window and does not prove which app has the system keyboard.
