# Local viewer links

Use a viewer link to open a saved Note or Easel summary in another browser **on the same Mac**. Anyone on this Mac with the address can read the published title and text, including link parameters. Opening the link requires no Pi account. A viewer cannot edit the document.

For a fixed copy that works without a running viewer, choose **Export → Review Snapshot…**. That flow can include selected pictures in an HTML file. The optional viewer below publishes text only. It leaves snapshots, local revision history and private iCloud invitations independent.

## Start the viewer

1. Open a regular Pi window in the profile that owns the copy. In **Shared Documents**, select a saved copy, then choose **Viewer Link → Set Up Local Viewer…**. Copy the folder path.
2. On this Mac, open Terminal in the Pi source folder. Use Python 3.10 or later. Run the command below with the path you copied. The example uses the default profile.
3. Keep the Terminal process running. In Pi, choose **Viewer Link → Check Viewer Status**. The status should read **Viewer ready**.

```sh
python3 -I scripts/pi-viewer.py "$HOME/Library/Application Support/Pi/ViewerLinks-Default"
```

The service only listens on 127.0.0.1. The default port is 51357. Each profile has its own private folder. Use a distinct port, such as `--port 51358`, if running a second profile. Choose a stable port because the published address includes it. Only one process can serve a given folder. If a port is busy the attempted startup leaves any existing host running.

Pi never starts this service automatically. If it is unavailable before your first publication, you can still use the local exports.

## Publish, update and revoke

- **Review & Publish…** shows the exact text to share. Review query parameters, invitation links and personal information. Pictures, drawings, layout, history and account details are omitted. Only the owner can publish a saved revision without pending changes or conflicts.
- **Copy Viewer Link…** reviews the published version before placing the address on your clipboard. Use the link on this Mac only. The address contains a secret that grants read access and may be retained by clipboard tools or browser history.
- Saving edits leaves the published text alone. Choose **Review Update…** to replace it behind the same link. Recipients can refresh the page to see the last published revision.
- **Revoke Link…** removes the published file and stops future reads, even if the viewer is currently stopped. Publishing again creates a fresh link. Revocation cannot recall copies, backups or content already displayed. Revoke before removing the local document.
- To pause, press Control-C in Terminal. A refresh while stopped clears the displayed text and shows an unavailable message. Restart on the same port to restore any unrevoked links. A tab that remains open can continue displaying an earlier version until refreshed.

## Storage and privacy

Pi stores each publication as a private, unencrypted file in the viewer folder. Keep the folder out of shared or synchronized storage. Its owner can inspect or replace those files. Use the viewer on a Mac you trust. Open a link only when you know your viewer is running on its expected port. A different local program could occupy the port while the viewer is stopped.

The read-only service serves a small viewer shell. The browser uses the secret from the URL fragment for a same-origin request with no cookies. The service disables request logging and sends no-store responses. It provides no HTTP operation for updating or deleting a publication. Pi writes the local file directly after review. The only supported audience is link holders on the same Mac. There is no remote endpoint, contact list, online presence indicator or delivery receipt.

## Verify with synthetic data

```sh
bash Tests/PiAcceptance/pi16-viewer/run.sh --host-only
bash Tests/PiAcceptance/pi16-viewer/run.sh
```

The first command exercises the native review, copy, update and revocation actions against a temporary viewer. The second adds two separate signed-out browser contexts. It requires Node.js 20 or later, playwright-core and installed Chromium and WebKit. Set `PLAYWRIGHT_BROWSERS_PATH` to an absolute test cache or supply the executables in `PI_CHROMIUM_EXECUTABLE` and `PI_WEBKIT_EXECUTABLE`. The harness uses temporary profile data, simulated confirmation buttons and a test clipboard. It stops its reader after the checks.
