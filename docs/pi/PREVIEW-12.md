# Pi Preview 12

Local development build 0.1.0-pi.12 for Apple silicon. These changes first shipped publicly in [Preview 13](PREVIEW-13.md).

## Review a first sync

In Settings → Sync, choose a folder containing a Pi bundle from another test Mac. Compare the local, incoming and merged counts for Spaces, tabs, Easels and custom shortcut actions. **Merge Both** preserves independent Spaces. Shared IDs are reconciled, so merged counts can be smaller than the sum. Incoming edits to shared items and incoming nondefault settings take priority. For a shortcut action edited on both sides, the receiving Mac keeps its assignment, including an explicit clear or priority. This rule applies to the first merge. Later syncs use the existing sync rules.

Pi checks both snapshots again before it applies the choice. If data changed, read the updated review and decide again. A missing or incomplete bundle does not authorize an overwrite. **Cancel** stops pairing. **Replace** opens a second confirmation and can discard work on one side.

Full sync includes all regular Spaces and supported settings in both directions. The choices in **Selected folder copies** apply only to that separate one-way export. Keep the folder private. URLs and shared content may contain sensitive information.

Changed pictures are prepared as a batch on local disk. A complete manifest is published last. A provider can still expose individual files during publication. Receivers verify the hashes before applying a bundle. Keep backups because a full disk or provider failure can leave individual files to recover on retry.

## Choose what Pi reads from Arc

On the wide welcome sheet with a sidebar available, press Shift-Command-I to open Import from Another Browser. The shortcut accepts uppercase and lowercase events and ignores held repeats. Return still previews the sidebar.

In Import from Another Browser, pick Arc. **Sidebar Only** starts with Spaces, tabs, Favorites and themes. Seven optional switches cover the archive, Command Bar choices, preferences, routing, icons, extensions and sign-in profile discovery. **Select All** enables those switches. **Preview Arc** loads the chosen sources. The next steps let you choose what to bring over, including history by profile. Return to the Arc card to change the preview.

Preferences and routing share a settings file. Icon, extension and sign-in discovery can examine multiple profiles. Sign-in discovery lists candidate profiles and does not authorize credential transfer. Other browsers still use their own discovery flows. First-run pin suggestions reuse approved recent pages or the imported export instead of rescanning history.

## Before testing

Use a disposable macOS account and synthetic data. This development build uses a local signature and has no notarization or independent security update feed. Chromium still shares the upstream Cra Safe Storage identity. Avoid personal credentials, real sessions and confidential browsing. The [offline identity check](STORAGE-CHECK.md) compares embedded names without accessing the Keychain. Production readiness still requires a coordinated engine rebuild and migration tests.

See [local build and verification](../../LOCAL-BUILD.md#preview-12).
