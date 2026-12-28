# Live Folder compatibility checks

Run `bash Tests/PiAcceptance/pi21-live/run.sh` on macOS. It compiles the production plugin runner, request store and refresh manager against a stand-in for an older engine. A temporary profile and two loopback HTTP listeners exercise the bundled GitHub and RSS plugins. The older bridge must receive no authenticated fetch. The RSS fixture tests reviewed redirects, credentials, response limits and revocation during a request.

The separate `pi20-live/transport.py` test exercises the actual Chromium framework. It must pass without `--lifecycle-only` before authenticated refresh can be considered verified.
