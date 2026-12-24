import CraCore
import Testing

/// The Cra menu has Arc's rows: Share Cra right under Settings…, where Arc's app menu has Share Arc, above Set as
/// Default Browser (Arc 1.170, read over Accessibility).
struct AppMenuTests {
    @Test func shareCraSitsWhereArcsShareArcDoes() {
        let first = AppMenu.sections[0]
        #expect(Array(first.prefix(3)) == ["settings", "shareCra", "setDefaultBrowser"])
        #expect(AppMenu.sections.flatMap { $0 }.filter { $0 == "shareCra" }.count == 1, "one Share Cra row")
        #expect(ShareCra.menuTitle == "Share Cra")
    }

    /// Pi splits recovery from Notes, AI and updates. Compare complete arrays so
    /// duplicate rows, missing actions and accidental reordering fail the test.
    @Test func piRecoveryAndUpdatesAreDistinct() {
        #expect(AppMenu.sections == [
            ["settings", "shareCra", "setDefaultBrowser", "clearBrowsingData"],
            ["arcSidebarRestore", "piExportSpaces", "piUndoSidebarRestore", "piShortcutImport", "importData"],
            ["piAI", "piNotes", "checkForUpdates"]
        ])
        #expect(AppMenu.servicesAfterSection == 2)
        let actions = AppMenu.sections.flatMap { $0 }
        #expect(Set(actions).count == actions.count)
    }
}

/// Services ▸ follows Check for Updates…, as in Arc 1.178.2's app menu (read over
/// Accessibility). The app registers it as AppKit's Services menu (scenario services-menu).
struct AppMenuServicesTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/2205"))
    func servicesEndsTheUpdatesSection() {
        #expect(AppMenu.sections[AppMenu.servicesAfterSection].last == "checkForUpdates")
        #expect(AppMenu.servicesTitle == "Services")
    }
}
