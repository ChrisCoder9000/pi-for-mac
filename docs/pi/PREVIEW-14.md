# Pi for Mac · Preview 14

## Get this update

Preview 13 can install this build directly. Open Pi from Applications and choose **Pi → Check for Updates…** or wait for the sidebar notification. Review the changelog, choose **Download** if offered, then **Install and Relaunch**. Save forms and finish downloads before restarting. You can also let a downloaded update install on normal quit. See **Help → Release Notes** to reopen the notes offline.

If you’re coming from Preview 12 or earlier, quit Pi first and install the new DMG once. Keep backups. Use a disposable macOS account with sample data. This Apple silicon build requires macOS 14 or later. It is ad hoc signed and has no Apple notarization. Leave macOS protections enabled. The engine retains the upstream Cra Safe Storage identity and receives Chromium changes through new builds.

## Choose what to read

When importing from Dia or a Chromium browser, start with the source profiles and categories. Pi uses directory metadata and Local State to list profiles. You can leave bookmarks, tabs, site icons, extensions and sign-in discovery out of the preview. Dia also has an archive choice. History and search preferences have separate controls. Review the preview before applying changes.

Older Dia files may hold data shared across profiles. Encrypted tabs still require the existing authorization step. The test matrix uses synthetic profiles and covers 64 Chromium and 128 Dia combinations. It does not establish recovery of every protected credential, extension or app-specific preference.

## Move around Settings

Use **Control-Tab** and **Control-Shift-Tab** to move between sections. With the toolbar focused, Left and Right also work. Closing a supported sheet brings focus back to its button. Long profile names wrap. Search includes the current Browser diagnostics and Updates controls.

In **Settings → General → Updates**, Preview is the default. Experimental also accepts early builds marked experimental on the same signed Pi feed. Switching back affects future offers and never downgrades an installation. No experimental build is needed for Preview 14. Checks and background downloads remain separate settings on each Mac.

## Share a text excerpt

Open **Shared Documents…**, choose a saved Note or Easel copy and use **Export → Review Text Link…**. Edit the excerpt to remove private content. Confirm before copying. Anyone with the link can read, change or forward its contents. It can’t be revoked. Keep passwords, private addresses and tokens out of these links. Automatic warnings catch only some sensitive text.

The read-only website displays the text without active markup, embedded images or the Easel layout. The text is encoded in the URL fragment. It stays out of normal HTTP requests, but is visible to the viewer code, browser history and any service where you paste the link. Treat it as public. A link contains up to 8,192 bytes including its address. If it’s too long, save the edited text as HTML or export the original separately.

To keep your own copy, choose **Shared Documents… → New Copy… → From a Pi Link…** and review the excerpt. Saving creates an independent local text Note. The original, its history and any sharing permissions stay separate.

The viewer uses an unpadded base64url UTF-8 JSON object after `https://pi-browser.chrisss.me/view/#v1=`. Only kind, title and text are present. Kind is Note or Easel. A single-line title can contain up to 1,024 UTF-8 bytes.

## Verification scope

The update rehearsal runs in isolated copies of the browser with a loopback server and throwaway keys. [Test instructions](../../Tests/PiAcceptance/pi13-update/README.md) describe the checks. Identity, distribution, motion and data recovery still need separate testing. Pi remains an independent developer preview with differences from Arc.
