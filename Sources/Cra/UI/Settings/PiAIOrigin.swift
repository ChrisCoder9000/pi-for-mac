import AppKit
import CraEngine

extension PiAIOrigin {
    static func current(bar: CommandBarController? = nil) -> Self? {
        guard let app = NSApp.delegate as? AppDelegate, let owner = app.main,
              bar == nil || bar === owner.commandBar,
              !(NSApp.keyWindow?.windowController is LittleWindowController) else { return nil }
        return capture(owner)
    }

    /// The same URL can be loaded in two tabs, profiles or revisions.
    /// Capture the runtime and focus revisions as well as the owning window.
    static func capture(_ owner: MainWindowController, fromPage: Bool = false) -> Self? {
        guard !owner.isIncognito, !owner.store.isIncognito(space: owner.focusedSpaceID),
              owner.app.main === owner, owner.window?.isVisible == true else { return nil }
        guard let browsers = owner.browsers else { return nil }
        let page = browsers.findPageContext()
        guard page?.incognito != true, page != nil || (browsers.visibleTabID == nil && owner.selectedTabID == nil),
              !fromPage || (page != nil && browsers.askOnPageContext() == page) else { return nil }
        let space = owner.focusedSpaceID
        let profile = owner.store.profilePath(space: space)
        let revision = browsers.askOnPageFocusRevision
        let valid: @MainActor () -> Bool = { [weak owner] in
            guard let owner, owner.app.main === owner, owner.window?.isVisible == true,
                  !owner.isIncognito, owner.focusedSpaceID == space, !owner.store.isIncognito(space: space),
                  owner.store.profilePath(space: space) == profile,
                  owner.browsers.askOnPageFocusRevision == revision,
                  owner.browsers.findPageContext() == page else { return false }
            if fromPage {
                return owner.store.settings.askOnPage && owner.browsers.askOnPageContext() == page
            }
            return page != nil || (owner.browsers.visibleTabID == nil && owner.selectedTabID == nil)
        }
        let label = fromPage ? "Ask on Page" : (page == nil ? "Current Space" : "Current tab")
        var source = Self(label: label, isCurrent: valid)
        guard let page, let url = URL(string: page.url), let scheme = url.scheme?.lowercased(),
              ["https","http"].contains(scheme), url.host != nil else { return source }
        source.readSelection = { [weak owner] done in
            guard valid(), let browser = owner?.currentBrowser else { done(nil); return }
            // Read only a user-selected text range in a non-editable document.
            let expression = #"""
            (() => {
                const s = getSelection();
                if (!s || s.isCollapsed || s.rangeCount !== 1) return '';
                const r = s.getRangeAt(0);
                const blocked = n => !n || n.isContentEditable || n.closest('input,textarea,select,[hidden],[inert],[aria-hidden=true]');
                const element = n => n.nodeType === 1 ? n : n.parentElement;
                if (blocked(element(r.startContainer)) || blocked(element(r.endContainer))
                    || blocked(document.activeElement) || !r.getClientRects().length) return '';
                const t = s.toString();
                return t.length <= 32000 ? t : '';
            })()
            """#
            guard let data = try? JSONSerialization.data(withJSONObject: ["expression": expression, "returnByValue": true]),
                  let params = String(data: data, encoding: .utf8) else { done(nil); return }
            browser.evaluate(inIsolatedWorld: PageScript.world, params: params) { result, error in
                DispatchQueue.main.async {
                    guard valid(), error == nil, let result,
                          let object = try? JSONSerialization.jsonObject(with: Data(result.utf8)) as? [String: Any],
                          let payload = object["result"] as? [String: Any] else { done(nil); return }
                    done(payload["value"] as? String)
                }
            }
        }
        return source
    }
}
