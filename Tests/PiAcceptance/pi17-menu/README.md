# Read-only Arc menu comparison

On a Mac with Arc 1.177.0 installed in Applications, run `bash Tests/PiAcceptance/pi17-menu/run.sh`. The test reads the version metadata and the English MainMenu.nib. It never starts Arc or opens a browser profile. Pi stores the test settings in a temporary directory.

The parser reads only the keyed menu items. The action map links titles to Pi commands independently of their shortcuts. The harness constructs synthetic US ANSI key events and checks which action Pi resolves, including every secondary registry chord. Native AppKit menu rows use the production constructors with recording targets. No key is posted to another process.

The comparison identifies the duplicate ⇧⌘N assignment in Arc’s menu and the two optional classic Note bindings in Pi. A static menu cannot establish runtime precedence, physical keyboard behavior, personalized shortcut storage or full browser command behavior. Run `bash Tests/PiAcceptance/pi10-keys/run.sh` separately to test remaps with hidden and visible menu items.
