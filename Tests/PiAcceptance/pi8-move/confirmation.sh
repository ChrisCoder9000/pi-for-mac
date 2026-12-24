#!/bin/bash
# Extract the exact production menu builder, NSMenuItem action, confirmation
# and reload decision. Substitute only window presentation and the page sink.
set -euo pipefail
cd "$(dirname "$0")/../../.."
mkdir -p build
tmp="$(mktemp -d "$PWD/build/pi8-change.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" CFFIXED_USER_HOME="$tmp/home" TMPDIR="$tmp/"
mkdir "$HOME"
export PI_DATA_DIR="$tmp/data" CRA_DATA_DIR="$tmp/data"
source scripts/harness-cracore.sh
python3 -I - "$tmp/Probe.swift" <<'PY'
from pathlib import Path
import sys
ui=Path('Sources/Cra/UI')
s=(ui/'Windows/LittleWindowController+Profile.swift').read_text()
m=(ui/'Sidebar/List/SpaceColumnView.swift').read_text()
builder=m[m.index('enum MenuItems {'):m.index('    @discardableResult\n    static func add(_ menu: NSMenu, space:')]
body=s[s.index('    func showProfileMenu'):s.index("    /// "+chr(96)+"cra://debug?littleProfile=")]
body=body[:body.index('        menu.popUp')]+'        self.captured = menu\n    }\n'+body[body.index('    static let bypassProfileDialogKey'):]
reload=s[s.index('    @discardableResult\n    private func reload(inProfile'):s.index('    /// A new page at')]
Path(sys.argv[1]).write_text('''import AppKit
import CraCore
@MainActor
'''+builder+'''
}
struct DialogAction {
 var title: String
 init(_ title: String){ self.title=title }
 static let cancel=DialogAction("Cancel")
}
@MainActor final class AppDialog {
 static var next: AppDialog?
 var isSuppressed=false
 var finish: ((NSApplication.ModalResponse)->Void)?
 init(title:String,message:String,actions:[DialogAction],suppressionTitle:String){
  precondition(title.contains("Work") && actions.map { $0.title } == ["Change Profile","Cancel"])
 }
 func present(over:NSWindow,_ completion:@escaping(NSApplication.ModalResponse)->Void){
  precondition(Self.next == nil); Self.next=self;finish=completion
 }
 static func choose(_ answer:NSApplication.ModalResponse){
  let active=Self.next!;active.finish!(answer);Self.next=nil
 }
}
@MainActor final class Probe {
 struct State { var profileID:UUID?;var containerID:UUID?=UUID() }
 struct Profiles {
  var saved=[String]()
  mutating func remember(_ id:UUID?,for address:String){saved.append(address)}
 }
 struct Prefs { var siteProfiles=Profiles() }
 struct Store {
  var prefs=Prefs()
  var profiles=[(id:UUID(),name:"Work")]
  func profileName(_ id:UUID?) -> String {id == nil ? "Home":"Work"}
 }
 struct Fixture {var canGoBack=false}
 var browser:Fixture?=Fixture()
 var state=State(),store=Store()
 var window:NSWindow?=NSWindow(contentRect:.init(x:0,y:0,width:400,height:200),styleMask:.borderless,backing:.buffered,defer:true)
 var captured:NSMenu?
 var openedURL:String?="https://redirect.invalid/start"
 var currentURL="https://landing.invalid/end"
 var loads=[String]()
 func refreshTarget(){}
 func replacePage(at address:String){loads.append(address)}
'''+body+reload+'''
}
@main @MainActor enum Check {
 static func main(){
  _=NSApplication.shared
  for back in [false,true] {
   let p=Probe()
   p.browser?.canGoBack=back
   p.showProfileMenu(from:NSView())
   let menu=p.captured!
   precondition(menu.items.map { $0.title } == ["Home","Work"] && menu.item(at:0)?.state == .on)
   menu.performActionForItem(at:0)
   precondition(AppDialog.next == nil)
   menu.performActionForItem(at:1)
   precondition(AppDialog.next != nil && p.loads.isEmpty)
   AppDialog.next?.isSuppressed=true
   AppDialog.choose(.alertSecondButtonReturn)
   precondition(p.loads.isEmpty && p.store.prefs.siteProfiles.saved.isEmpty && p.state.profileID == nil && p.state.containerID != nil)
   menu.performActionForItem(at:1)
   precondition(AppDialog.next != nil && p.loads.isEmpty)
   AppDialog.choose(.alertFirstButtonReturn)
   precondition(p.state.profileID == p.store.profiles[0].id && p.state.containerID == nil)
   precondition(p.loads == [back ? p.currentURL:p.openedURL!] && p.store.prefs.siteProfiles.saved == p.loads)
   print("PASS NSMenu action + cancel with suppression + confirm + reload decision",back ? "after navigation":"after redirect")
  }
 }
}
''')
PY
xcrun swiftc -swift-version 5 -parse-as-library "${CRACORE[@]}" "$tmp/Probe.swift" -o "$tmp/probe"
"$tmp/probe"
