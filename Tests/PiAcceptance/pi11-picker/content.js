
// Only the disposable fixture observes injection and local action counts.
document.documentElement.dataset.piFixtureInjected = "present";
chrome.storage.local.get("piActionCount").then(({piActionCount}) => {
    document.documentElement.dataset.piActionCount = String(piActionCount || 0);
});
chrome.storage.onChanged.addListener((changes, area) => {
    if (area === "local" && changes.piActionCount) {
        document.documentElement.dataset.piActionCount = String(changes.piActionCount.newValue);
    }
});
