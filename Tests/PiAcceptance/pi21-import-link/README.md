# Sidebar and browser history checkpoint

From the repository root, run the focused store checks on macOS with Xcode tools.

~~~sh
CRA_SWIFTC_JOBS=2 CRA_CRACORE_BUILD_JOBS=2 bash Tests/PiAcceptance/pi21-import-link/run.sh
~~~

The harness uses Pi’s sidebar journal, archive, SQLite preview, history queue and a controlled engine callback. It operates inside a disposable home and never launches a browser. Each interrupted run exits at one write boundary. A fresh process attempts recovery twice, then two more processes check that undo left no duplicate Spaces, archive entries or history jobs.

| Interruption | Sidebar state | Browser history on launch |
| --- | --- | --- |
| Private staging finished | Original sidebar with a pending journal | Discard the unpublished file |
| Sidebar, archive and receipt saved | Pending recovery, undo available | Discard the unpublished file |
| Sidebar journal finalized | Verified sidebar with an undo receipt | Discard the unpublished file |
| Queue file published | Verified sidebar with an undo receipt | Dispatch one job to the reviewed profile |

The additional cases exercise low storage, an unavailable queue, a changed mapping, a damaged file after sidebar persistence and undo around three engine states. A different profile’s deferred job must remain untouched. Replacing the source after preview cannot change the approved rows.

This path covers an existing Pi installation with a sidebar, Favorites or archive selection and one reviewed browser-history totals file up to 16 MiB. All affected profile destinations must already exist. Other history categories, suggestions, settings, credentials, extension installs and first-run imports retain their independent behavior. Undo stops future batches, and pages already received by Chromium can remain.
