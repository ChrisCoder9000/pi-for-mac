# Spaces card fixture

Run `bash Tests/PiAcceptance/pi11-spaces/run.sh` from the repository root on macOS.
The harness compiles the production card’s hit testing, rename lifecycle, move
handle, preview order and drop logic. It uses an in-memory store and a
transparent test window that cannot activate the app. It sends test events
directly to the card and handle. The system drag session and icon editor are
intercepted.

Run **bash Tests/PiAcceptance/pi11-spaces/inactive.sh** with CRA_APP set to
the ad hoc Pi app for the live inactive-window regression. It copies the
existing scenario into a disposable home and uses a virtual display. The
background setting retains test storage and suppresses Pi self-activation.
All the original card events and assertions run, including the first click
on the image covering the icon button.

The native field editor checks full-title selection, including composed emoji,
a Return commit, Escape, focus loss and removing a card while typing. The
permutation checks include hidden Spaces. A physical drag still requires
foreground validation.
