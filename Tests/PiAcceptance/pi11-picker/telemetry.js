// Test-only extension. Send a badge and tab context to the scenario's own loopback server.
(async () => {
    const { origin } = await chrome.storage.local.get("origin");
    if (!origin || !/^http:\/\/127\.0\.0\.1:[0-9]+$/.test(origin)) return;
    const [active] = await chrome.tabs.query({active: true, currentWindow: true});
    if (!active || active.incognito || !active.url || new URL(active.url).origin !== origin) return;
    const stage = new URL(active.url).searchParams.get("n");
    if (!["other", "returning", "visiting"].includes(stage)) return;
    const before = await chrome.action.getBadgeText({});
    if (stage === "other") await chrome.action.setBadgeText({text: "7"});
    const after = await chrome.action.getBadgeText({});
    const enabled = await chrome.extension.isAllowedIncognitoAccess();
    const marker = [stage, before || "none", after || "none", enabled, document.hasFocus()].join("-");
    await fetch(origin + "/page.html?n=picker-context-" + marker, {mode: "no-cors"});
})();
