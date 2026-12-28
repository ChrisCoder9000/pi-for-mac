# Empty inbox comparison

Run `Tests/PiAcceptance/pi21-mail/run.sh` from the Pi checkout on macOS with Xcode and Python 3. This renders a synthetic inbox with zero messages. It compiles the SwiftUI inbox view and style without the provider or hover panel. The test process uses a disposable home, blocks outbound IP traffic and opens no windows. Open and compose actions fail the test if invoked.

The reference is the archived English dark-mode capture in `docs/screenshots/arc-gmail-preview-empty.png`. At 2× its 480 × 128 px card starts 24 px from both top and left. The harness checks the card dimensions at 1× and 2×. Only the 2× image has a visual reference.

The renderer and reference are converted to sRGB. For each of the message and leaf regions the harness reports pixels differing by more than eight levels in any channel. It permits up to 3% in the message region and 6% in the leaf region to accommodate rasterization. Each edge of the foreground bounding boxes must be within one pixel. The message's 80th percentile foreground green channel must be within three levels. The reference is a neutral gray.

The test excludes the desktop, shadow and shared card material. It does not measure live Gmail, an authenticated session, Outlook, appearance changes or other locales.
