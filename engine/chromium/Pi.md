# Building the Pi test engine on macOS

Use this path to build the Live Folder redirect change from source. The local browser build normally uses a pinned binary. Its Chromium version alone cannot identify the redirect implementation.

## Read-only checks

From the repository root, run the preflight with the intended build volume and an existing checkout of [depot_tools](https://chromium.googlesource.com/chromium/src/+/main/docs/mac_build_instructions.md). The defaults are `~/pi-chromium.noindex` and `$DEPOT_TOOLS` or `~/cef-build.noindex/depot_tools`. Use a separate, initially empty workspace. The default action reads prerequisites and leaves the workspace untouched.

For the Preview 21 workspace, depot_tools was installed under `work/pi21/depot_tools`. From the Pi repository use the following export in the same shell as the commands below. On another machine set it to the absolute path of that machine's checkout.

```sh
export DEPOT_TOOLS="$(cd ../../../work/pi21/depot_tools && pwd -P)"
```

```sh
python3 -IBS scripts/pi-chromium.py --root "$HOME/pi-chromium.noindex"
python3 -IBS scripts/test-pi-chromium.py
```

The project's estimate for one CPU is about 45 GB for the checkout and engine. Leave additional room for the host, temporary output and any depot_tools cache. Use Xcode and its macOS SDK. The offline checks compile the bridge method and redirect callback with local Objective-C++ test doubles. They verify link failure with an old fetch object, loader disposal and asynchronous response delivery. They do not prove network behavior.

## Build and verify

```sh
python3 -uIBS scripts/pi-chromium.py rebuild --root "$HOME/pi-chromium.noindex"
```

When the Python wrapper in depot_tools lacks its interpreter, the builder runs `ensure_bootstrap` and checks that the interpreter is available before starting the sync. This also covers a resumed build with a fresh depot_tools checkout. The read-only preflight never bootstraps tools.

The initial sync downloads the pinned Chromium tag and its dependencies. Later runs reuse the dedicated checkout. The command applies the Pi layer, checks the staged bridge bytes, generates the native build and compiles Chromium. It then builds an ad hoc Pi app in a new `host-*` directory within that workspace. It does not install, publish or replace the vendor engine. The printed host directory contains the app at `build/Pi.app`.

### Resuming a build

Only run one build at a time in each workspace. Wait for any active sync, hooks or compile to exit. If a stage stopped, restore sufficient free space and rerun the same `rebuild` command with the same root and depot_tools. Leave the existing checkout and output in place.

The fresh 45 GB estimate applies until Git has the pinned source commit and its Chromium entry point in a workspace marked for this tag with the expected origin. An empty repository or a temporary pack alone cannot resume a Git transfer. If the source tag is available but the `.cra-tag` completion stamp is missing, the builder reruns sync and hooks, reusing completed Git objects. An interrupted pack transfer may restart from its beginning. After a successful sync, the builder checks the tag and reuses the native output directory.

The builder checks free space before and after each long stage and every three seconds during the stage. Below the 6 GiB reserve it stops its own stage and exits with status 71. It never removes files to make room. The reserve protects the system and does not guarantee enough capacity to finish.

On a busy Mac, set `CRA_CHROMIUM_JOBS=5` in the environment to limit simultaneous compiler processes. `CRA_SWIFT_JOBS` controls the later app build independently. Pi requests the fetch, downloads and bridge objects first, then reuses them when building Chrome. The first step alone cannot qualify a framework for use.

### Verifying the result

The final gate checks for the engine selector, compares the framework UUID with the compiled output, verifies the app signature and runs the full loopback transport test in a disposable profile. A redirect to `/login` must reach the caller as an empty HTTP 302 response without a request to that path. The lifecycle-only option skips this assertion and does not qualify as a rebuild check. The same gate checks equal Chromium download IDs in separate profiles. It covers successful transfers, cancellation in both profile orders, immediate quit and readback of file contents, owners and database rows.

To repeat verification, use the actual path printed during the build.

```sh
python3 -uIBS scripts/pi-chromium.py verify --root "$HOME/pi-chromium.noindex" --app "$PI_APP"
```

## Maintaining the pinned engine

The Pi release maintainer owns the engine check before each preview and when a new desktop Chromium update appears. Record the date, release channel, candidate revision and decision in the release notes. The local checkout does not schedule an automatic check.

1. Run `bash scripts/check-engine-update.sh --check` with network access. Review the upstream release notes and compare the affected branches with Pi’s patch series. If the check fails or an upstream source is unavailable, record that uncertainty and investigate before distributing the build. A higher version alone does not demonstrate coverage.
2. Keep the last working checkout intact. Evaluate the new reference in a separate branch and set a new, empty `--root`. Update the tag in `scripts/build-chromium.sh`, review the local layer and replay the patch series. Check API changes in redirects, profiles and download observers. Update the version, release and both architecture digests in `scripts/fetch-engine.sh` only from corresponding verified artifacts. Check both pins before declaring a replacement build ready.
3. Run the offline tests below. The first uses archived release data. The second uses local Git tags to rehearse a pin change. Neither contacts a live release service or compiles a successor revision.

   ```sh
   python3 -IBS Tests/test_engine_security.py
   python3 -IBS scripts/test-pi-chromium.py
   ```

4. Run preflight and rebuild with the new root and the intended depot tools. Save the tag, source commit, patch set, GN arguments, framework UUID and full verification log. Compare the candidate bundle to the same build with the [local component audit](../../Tests/PiAcceptance/pi18-components/README.md). Exercise the browser fixtures with fresh profiles and a disposable copy of a previous test profile before changing the distribution channel.
5. On a regression, hold the candidate and keep the previous checkout and signed artifacts available. Reproduce in a temporary profile. Review any data format changes before testing a return to the previous engine. Avoid opening a migrated personal profile with an older engine.

The [pinned SimpleURLLoader contract](https://github.com/chromium/chromium/blob/159.0.8154.113/services/network/public/cpp/simple_url_loader.h#L156-L165) permits the callback to dispose of the loader. Its [redirect implementation](https://github.com/chromium/chromium/blob/159.0.8154.113/services/network/public/cpp/simple_url_loader.cc#L2064-L2078) checks the loader lifetime before following another hop. The Swift host decides separately whether a destination has approval.
