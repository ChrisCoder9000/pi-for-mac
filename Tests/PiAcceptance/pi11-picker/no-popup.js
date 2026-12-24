// Fixture action with no popup. Serial writes keep duplicate presses visible.
let pending = Promise.resolve();
chrome.action.onClicked.addListener(() => {
    pending = pending.then(async () => {
        const {piActionCount = 0} = await chrome.storage.local.get("piActionCount");
        await chrome.storage.local.set({piActionCount: piActionCount + 1});
    });
});
