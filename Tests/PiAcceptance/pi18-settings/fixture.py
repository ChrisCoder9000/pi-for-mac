"""Use the existing offscreen keyboard harness with individual production sheet bodies."""
from pathlib import Path
import re
ui=Path("Sources/Cra/UI/Settings")
s=Path("Tests/PiAcceptance/pi14-settings/Check.in").read_text()
s=s.replace('@Observable final class SidebarStore { let memberFullName = "Mira Sample" }', '''@Observable final class SidebarStore {
    let memberFullName = "Mira Sample"
    var settings = AppSettings()
    var orderedSpaces: [Space] = []
    var quickActions = QuickActions()
    func allTabs() -> [SidebarItem] { [] }
    func isIncognito(item id: UUID) -> Bool { false }
    func saveQuickAction(alias:String, action:QuickAction, replacing:String?) -> String? { fatalError() }
    func removeQuickAction(_ name:String) { fatalError() }
}
struct CodeEditor: View { @Binding var text:String; var body: some View { TextEditor(text:$text) } }
enum SpaceMenuIcon { static func image(for space:Space) -> NSImage? { nil } }
enum ExtensionStore { struct Entry { var name:String; var profiles:[String]? } }
let sheetNames = ["sites", "light", "routes", "aliases", "profiles"]
''')
s=s.replace('["Alpha", "Beta"]', 'sheetNames').replace('name == "Alpha"', 'name != "profiles"').replace('name == "Beta"', 'name == "profiles"')
s=s.replace("let store = SidebarStore()",'''let lang = CommandLine.arguments[1]
        let folder = URL(fileURLWithPath: "resources/l10n")
        let catalog = L10nLaunch.catalog(folder: folder, platform: "mac", preferred: [lang], environment: [:], previewDefault: nil)
        verify(catalog.language == lang && catalog.rejected.isEmpty, "Invalid catalog")
        L10n.install(catalog)
        let store = SidebarStore()
        print("PASS locale", lang, L10n.tr("Settings…"))''')
s=s.replace("state.presented = name",'''let view: AnyView
            switch name {
            case "sites": view = AnyView(KeepActiveSitesView().environment(store))
            case "light": view = AnyView(KeepActiveSitesView(list: \\.lightWebsiteList, copy: .keptLight).environment(store))
            case "routes": view = AnyView(AirTrafficControlView().environment(store))
            case "aliases": view = AnyView(QuickActionsView().environment(store))
            default: view = AnyView(ShareAcrossProfilesSheet(entry: .init(name:"Araştırma ve Geliştirme", profiles:["B"]), home:"A", profiles:[("A","Kişisel"), ("B","İş ve Araştırma Ekibi"), ("C","Belgeler")]) { _ in fatalError() })
            }
            let host = NSHostingView(rootView:view)
            sheet.contentView = host
            let ideal = host.fittingSize
            verify(ideal.width >= 300 && ideal.width <= 684 && ideal.height > 100 && ideal.height < 630, "sheet bounds \\(name) \\(ideal)")
            sheet.setContentSize(ideal)
            state.presented = name''')
s=s.replace('verify(win.attachedSheet === sheet, "offscreen sheet was not attached")','''verify(win.attachedSheet === sheet, "offscreen sheet was not attached")
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { fatalError() }
            host.cacheDisplay(in:host.bounds,to:rep)
            let url = URL(fileURLWithPath:CommandLine.arguments[2]).appendingPathComponent(lang+"-"+name+".png")
            try! rep.representation(using:.png,properties:[:])!.write(to:url)
            print("PASS sheet", lang, name, ideal, host.bounds)
            fflush(stdout)''')
s=s.replace('Research and Engineering Team on Advanced Imaging', 'Kişisel Araştırma ve Geliştirme Mühendisliği Bölümü').replace('12 Spaces','12 Alan')
s=s.replace('let short = NSHostingView', '''let translated = SettingsIndex.entries.first { $0.title == "Translate with Google" }!.detail
        let pins = SettingsIndex.entries.first { $0.title == "Open pinned tabs in Today" }!.detail
        let sync = CloudSyncAvailability.documents.switchDetail
        let cloud = CloudSyncAvailability.cloudKit.switchDetail
        verify(sync.contains("iCloud") && cloud.contains("Drive"), "Sync scope missing")
        verify(CloudSyncAvailability.unavailable("Sign in.").switchDetail == "Sign in.", "availability copy lost")
        verify(translated.contains("on-device first") && translated.contains("asks before sending"), "Consent details missing")
        verify(pins.contains("without changing the pin"), "Pin behavior missing")
        if lang == "tr" {
            verify(L10n.lookup(translated).contains("Google için izin ister"), "Google permission missing")
            verify(L10n.lookup(pins) != pins, "Pinned detail translation missing")
        } else {
            verify(cloud.contains("iCloud Drive on or off"), "CloudKit detail missing")
            verify(sync == "Syncs Macs on this iCloud account.", "Drive detail missing")
        }
        let short = NSHostingView''')

print(s)
window=(ui/"SettingsWindowController.swift").read_text()
for key in ["extension SettingsTab {","final class SettingsWindow: NSWindow {","struct SettingsTabBar: View {","private struct SettingsTabButton: View {","private struct SettingsSelectedTab: ViewModifier {","final class SettingsNavigation {","struct PiProfileLabel: View {"]:
    text=(ui/"ProfilesPane.swift").read_text() if 'ProfileLabel' in key else window
    if key=='final class SettingsNavigation {': print('@MainActor @Observable')
    print(re.search("^"+re.escape(key)+r".*?^\}",text,re.M|re.S).group())
