# Network preference checks

Open **Settings → Privacy → Connection security**. The DNS menu applies to the whole browser. Choose **Use System DNS (Default)** to clear a custom provider. A managed setting is read-only. If Chromium cannot supply its preference, the menu is replaced by **Try Again**. An unfamiliar mode stays untouched.

**Proxy extensions** shows the extension requesting the proxy for the current Space’s regular profile. If multiple extensions are eligible, Pi shows the one with precedence. It omits proxy addresses and configuration scripts. This indicator cannot tell you whether macOS, a device policy or a separate networking tool overrides that request.

## Run locally

```sh
bash Tests/PiAcceptance/pi16-network/run.sh
bash scripts/test-dns-provider-menu.sh
python3 -IS scripts/settings-index.py --check
```

The first command compiles the production DNS controller, menu, Settings rows and proxy precedence rules with an in-memory preference engine and synthetic profile data. The AppKit window stays offscreen. The test binary checks for unexpected Chromium or network dependencies before running. PNGs go in `build/pi16-network` unless you pass another output directory.

The checks exercise rejected and unconfirmed provider writes, changing policies, retry, reset, invalid templates, unknown modes and profile-specific extension ownership. They also validate the new strings in six language catalogs. The tests do not send a DNS query, measure provider uptime, install a system policy or change network settings.
