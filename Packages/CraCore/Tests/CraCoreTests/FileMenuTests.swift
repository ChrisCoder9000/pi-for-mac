import CraCore
import Testing

/// Check Pi’s Notes rows alongside New Profile and New Easel. Close Tab appears only
/// while a tab is selected. Share stays at the head of the last group (GitHub #279).
struct FileMenuTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/279"), arguments: [true, false])
    func piSectionsIncludeNoteAndSplitNote(tabSelected: Bool) {
        #expect(FileMenu.shown(tabSelected: tabSelected) == [
            ["newTab", "newWindow", "newBlankWindow", "newIncognitoWindow", "newLittleWindow", "reopenClosedTab"],
            ["editURL"],
            ["newProfile", "piNewNote", "piNewNoteSplit", "newEasel"],
            tabSelected ? ["closeWindow", "closeTab"] : ["closeWindow"],
            ["share", "capturePage", "captureFullPage", "capturePortrait", "savePageAs", "installApp", "print"],
        ])
    }

    /// ⌘W (Close Tab) closes what is in front. With a tab, the command bar first (#497), then the tab.
    /// A window with no tab, the bar over it or not, closes as a whole, as a new incognito window does
    /// in Arc at once (#644): Close Tab is hidden there, so ⌘W is the window's.
    @Test(.bug("https://github.com/crabrowser/cra/issues/644"))
    func closeTabClosesWhatIsInFront() {
        #expect(FileMenu.closeTab(commandBarOpen: true, tabSelected: true) == .commandBar)
        #expect(FileMenu.closeTab(commandBarOpen: false, tabSelected: true) == .tab)
        #expect(FileMenu.closeTab(commandBarOpen: true, tabSelected: false) == .window)
        #expect(FileMenu.closeTab(commandBarOpen: false, tabSelected: false) == .window)
    }

    /// Victor, 5 Dec 2026: on a new tab's home page ⌘W took two presses, the first closing only the page's search. The
    /// bar there is the page's own search field, not a bar over the tab, so ⌘W closes the tab at once.
    @Test func closeTabOnTheHomePagesSearchClosesTheTabAtOnce() {
        #expect(FileMenu.closeTab(commandBarOpen: true, tabSelected: true, barInPage: true) == .tab)
        #expect(FileMenu.closeTab(commandBarOpen: true, tabSelected: true, barInPage: false) == .commandBar)
        #expect(FileMenu.closeTab(commandBarOpen: true, tabSelected: false, barInPage: true) == .window)
    }

    @Test func spaceAndFolderLiveElsewhere() {
        // Arc: Spaces ▸ New Space…, Tabs ▸ New Folder….
        #expect(!FileMenu.sections.joined().contains("newSpace"))
        #expect(!FileMenu.sections.joined().contains("newFolder"))
    }
}
