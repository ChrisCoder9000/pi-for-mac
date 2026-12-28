# Diagnostics page collection and Task Manager

Run `bash Tests/PiAcceptance/pi19-diagnostics/run.sh` from the repository root on macOS. The check compiles the current page collector, probe script and response parser, host tracker and Task Manager command body with synthetic windows and Chromium responses. It uses no app instance, browser profile or external connection.

The fixture fails if a private page is evaluated, a private address or page title is read, a delayed or duplicate reply changes the ordering of results, or a failed command skips the available fallback page. One synthetic renderer stays silent to exercise the production three-second timeout.

The native Chromium Task Manager window, task termination, JavaScript execution in a live renderer and helper network activity require independent checks. Run `bash Tests/PiAcceptance/pi17-diagnostics/run.sh` separately for the AppKit review controls, exported ZIP contents and performance files.
