# S21 · Shared document activity and revision history

Open **Shared Documents**, select a private iCloud copy and choose **Refresh Access & Edits**. **People** lists the last checked roles and outstanding invitations. **History** shows saved revisions and their authors. Restoring a revision creates a new local revision. The current version remains in history. Pi requires a separate review before sending.

On a CloudKit-enabled build, an owner or editor can choose **Share Activity…** and confirm. A viewer can choose **Check Activity…** to see recent activity without publishing any. Pi checks only the selected share every 20 seconds while connected. The indicator covers the last minute. Someone may still have access after leaving the document. **Stop Activity**, switching documents, closing or minimizing the window, leaving Pi, starting another sharing operation or a failed check ends the session. Reopening the document requires fresh approval.

Each private share uses its own zone. The CloudKit schema needs a child record type named `PiPresence` with a String field named `pulse`. One record per writer uses an opaque participant ID and a random pulse value. Pi reads the server modification time and checks both creator and last writer against the accepted roster. Record metadata can remain on the service after the indicator expires. No revision text, pictures or pending edits are included. The activity check never queues or sends a revision.

## Local verification

Run from the root of the Pi repository on macOS.

```sh
bash Tests/PiAcceptance/pi8-presence/run.sh
bash Tests/PiAcceptance/pi9-presence/run.sh
bash Tests/PiAcceptance/tooling-checks/check-share.sh
bash scripts/test-pi-shared-documents.sh
```

The first harness uses separate temporary libraries and a clock-controlled service. It exercises confirmation, participant disconnect, a stalled poll, selection changes, read-only access and revocation. A second client saves an edit while the first restores an earlier revision. Both versions must survive a restart and explicit resolution.

The second harness keeps activity disabled and checks access expiry, regrant and cancellation. The third runs the production adapter against in-memory CloudKit records, including altered author metadata and a detached marker. The final harness builds the real CloudKit adapter and exercises local storage and conflict handling.

## Remaining live test

The published Preview 17 binary lacks the CloudKit entitlement. Use a provisioned build with a private test container, deployed schema and two authorized test accounts. Share a disposable Note and an Easel. Confirm that activity starts only with consent, each account sees only other writers on the current document, and switching to the other copy clears the list. Disconnect one client and confirm expiry within a minute of the last server timestamp. Downgrade to viewer and then revoke access during polling. Restore a revision while the other account edits and verify that both changes remain available after reconnecting.
