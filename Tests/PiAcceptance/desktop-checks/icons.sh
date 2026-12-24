#!/bin/bash
set -euo pipefail
out="$(cd "$(dirname "$0")" && pwd)"
cd "$out/../../.."
sandbox="$(mktemp -d "$out/icons.XXXXXXXX")"
trap 'rm -rf "$sandbox"' EXIT
export HOME="$sandbox/home" CFFIXED_USER_HOME="$sandbox/home"
mkdir "$HOME"
source scripts/harness-cracore.sh
manager=Sources/Cra/Services/AppIconManager.swift
grep -q 'static let gridBody:' "$manager"
{
# Retain the production initializer, picker, PNG preprocessing, upload, removal,
# selection, stored choice, Auto routing and appearance callback. Intercept
# only the OS presentation, distributed notifications and registration.
sed -n '1,150p;188,215p;234,265p;290,343p;413,415p;505,560p;603,613p' "$manager" |
sed -e '/private var iconStyleObserver/d' -e 's/Bundle\.main\.url(/Probe.resources.url(/g' -e '/^    private func setDockImage()/,$!b' |
awk '/private func setDockImage/ { dock = 1 } /static let gridBody/ && dock {print "    }"} {print}'
cat <<'EOF'
enum AppPaths {
 static func file(_ path:String) -> URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"]!).appendingPathComponent(path) }
}
enum CraLog { static func note(_ text:String) { print(text) } }
extension AppIconManager {
 private func applyToBundle() { precondition(AppIconBundle.change(bundleHasFinderIcon:false) == .none) }
 private func notifyDockTile() { }
 private static func layeredBundle(for id:String) -> URL? { nil }
 private static func drawnByMacOS(_ url:URL) -> NSImage? { nil }
}
@main @MainActor enum Probe {
 static let resources = Bundle(path:"build/Pi.app")!
 static func main() throws {
    let a = AppIconManager.shared
    let png = AppPaths.file("AppIcon.png")
    let mode = CommandLine.arguments[1]
    let id = "segments-auto"
    switch mode {
    case "upload":
        precondition(a.selectedID == "segments")
        let path = AppPaths.file("source.png")
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:128,pixelsHigh:64,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        for x in 0..<128 { for y in 0..<64 { let i = y * bitmap.bytesPerRow + x * 4
              let pixels = bitmap.bitmapData!
              pixels[i] = 0; pixels[i+1] = (x+y)%4 == 0 ? 0 : 255
              pixels[i+2] = 255; pixels[i+3] = 255 } }
        try bitmap.representation(using:.png,properties:[:])!.write(to:path)
        try a.setCustom(from:path)
        precondition(a.selectedID == "custom" && a.dockImage != nil && a.picture(for:"custom") != nil)
        let data = try Data(contentsOf:png)
        let image = NSBitmapImageRep(data:data)!
        precondition(image.pixelsWide == 512 && image.pixelsHigh == 512)
        let centre = image.colorAt(x:256,y:256)!.alphaComponent
        let corner = image.colorAt(x:0,y:0)!.alphaComponent
        print("PNG alpha center", centre, "corner", corner)
        fflush(stdout)
        precondition(centre > 0.99, "centre blank")
        precondition(corner < 0.01,"opaque corner")
        try Data("invalid".utf8).write(to:path)
        do { try a.setCustom(from:path); fatalError() } catch {}
        precondition((try? Data(contentsOf:png)) == data)
    case "restart":
        precondition(a.selectedID == "custom" && a.customImage != nil)
        a.select("candy")
        precondition(a.selectedID == "candy" && a.customImage != nil && a.dockImage != nil)
    case "preset":
        precondition(a.selectedID == "candy" && a.customImage != nil)
        a.select(id)
        precondition(a.picture(for:id) != nil)
        for dark in [false,true,false] {
            a.systemDarkForTest = dark
            a.systemAppearanceChanged()
            let expected = dark ? "midnight" : "segments"
            precondition(a.shownID == expected)
            precondition((a.dockImage != nil) == dark)
            precondition(AppIconBundle.plugInIcon(picked:id,defaultID:"segments",systemIsDark:dark) == (dark ? "midnight" : nil))
            precondition(a.image(for:id) != nil)
        }
    case "auto":
        precondition(a.selectedID == id)
        a.removeCustom()
        precondition(a.customImage == nil && a.selectedID == id && !FileManager.default.fileExists(atPath:png.path))
        let choices=Array(AppIconComposition.ids) + AppIconManager.readyMade.map(\.id)
        for p in choices { precondition(a.picture(for:p) != nil, p) }
        print("PASS",choices.count,"picker images")
        UserDefaults.standard.removeObject(forKey:"appIcon")
    default: fatalError()
    }
    precondition(UserDefaults.standard.synchronize())
    print("PASS",mode,a.selectedID)
 }
}
EOF
} >"$sandbox/Check.swift"
probe="$sandbox/IconsProbe-$(basename "$sandbox")"
swiftc -parse-as-library -swift-version 5 "${CRACORE[@]}" "$sandbox/Check.swift" -o "$probe"
for mode in upload restart preset auto; do "$probe" "$mode"; done
