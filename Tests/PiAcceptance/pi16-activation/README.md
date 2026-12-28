# Extension import and activation

Use a local ad hoc Pi app and a disposable test account. The harness keeps the entire fixture on this Mac, with synthetic user data and a loopback web page. It launches Pi in the background.

```sh
bash Tests/PiAcceptance/pi16-activation/run.sh
bash scripts/test-extension-store-migration.sh
bash scripts/test-extension-state.sh
```

By default the first command uses `build/Pi.app`. Set `CRA_APP` to an absolute path for another development bundle. Use `--stage-only` to skip browser launches.

## Approval and staging

The harness compiles the browser extension readers, store and import methods with a test adapter for the surrounding import panel and its profile choices. It uses a simulated runtime for this stage. The first source profile has disabled the extension, the second is approved and the third is explicitly excluded. Each copy carries a distinct marker to prove which folder supplied the installed package.

The checks cover changed paths, a changed key, unreadable preferences, differing manifests, both forms of disable reasons, a conflicting installation, failed same-scope replacement and cleanup. The approval flow keeps the original installation when an extension is already present. The replacement test separately exercises a malformed reinstall through the store. A failure during staging leaves the original package, assignments and toolbar file unchanged.

The keyless run checks the pin follows the destination Chromium ID. The keyed run uses the repository's KeptStateExtension. Both check pin order and profile isolation across a second read of the saved settings.

## Extension recovery

```sh
bash Tests/PiAcceptance/pi16-activation/run.sh --stage-only
```

This mode uses the isolated Swift harness without launching Pi. The keyless fixture exercises selective undo, a user-edited script, an identical reinstall, changed pins and scopes, failed removal and two packages pinned in reverse order. It recreates interruption states around publication, toolbar writes and removal, then checks the saved state from two fresh processes. These are reconstructed disk states. The harness does not force a crash in a running browser.

The recovery action in Import applies to new reviewed local copies only. Pi checks the package identity again after moving it outside the extension load directory. A changed package, assignment or pin can block rollback of that item. Forgetting the record preserves installed packages. A pending removal must finish before its staged copy can be forgotten. Chromium-owned data, other import categories and cloud settings are outside this action.

## Chromium activation

The test launches a local Pi build using the exact package, assignment and pin files written by the keyed run. It makes five launches with temporary data.

1. The fixture's background worker reports one install. Its script and alarm work and its rule list is enabled.
2. On restart the extension reports one startup and one total installation.
3. Another restart retains the same state and pin. The other profile shows no registration or page effects. The test disables the extension in the approved profile.
4. Disabled state survives restart. Re-enabling restores the pin and wakes the original worker. The test removes the package through the Settings store.
5. The final restart checks the extension, toolbar pin and page effects are absent.

This test exercises import methods and persisted data. It does not click through the onboarding panel, transfer account settings or sign-ins, or test a combined rollback across multiple import tools. The worker evidence applies to this specific test extension. In Settings, “Enabled” describes the engine's registration and enabled status.
