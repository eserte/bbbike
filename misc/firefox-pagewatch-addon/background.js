/* global browser */

const STORAGE_KEY = "pageWatchData";
const EXPORT_DIR = "page-watch";

function emptyData() {
  return { watches: [] };
}

async function loadData() {
  const saved = await browser.storage.local.get(STORAGE_KEY);
  return saved[STORAGE_KEY] || emptyData();
}

async function saveData(data) {
  await browser.storage.local.set({ [STORAGE_KEY]: data });
}

function watchId(url) {
  let hash = 2166136261;
  for (const char of url) {
    hash ^= char.charCodeAt(0);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0).toString(16).padStart(8, "0");
}

function safeFilename(value) {
  return value.replace(/[^a-zA-Z0-9._-]+/g, "_").replace(/^\.+|\.+$/g, "") || "page";
}

function timestamp(date) {
  return date.toISOString().replace(/[:.]/g, "-");
}

function normalizedUrl(value) {
  try {
    const url = new URL(value);
    url.hash = "";
    return url.href;
  } catch (_) {
    return null;
  }
}

async function updateWatchedIndicator(tabId) {
  try {
    let tab;
    if (tabId !== undefined) tab = await browser.tabs.get(tabId);
    else {
      const activeTabs = await browser.tabs.query({ active: true, lastFocusedWindow: true });
      tab = activeTabs[0];
    }
    const currentUrl = tab && normalizedUrl(tab.url);
    let watched = false;
    if (currentUrl && /^https?:/.test(currentUrl)) {
      const data = await loadData();
      watched = data.watches.some(item => normalizedUrl(item.url) === currentUrl);
    }
    await browser.browserAction.setBadgeText({ tabId: tab && tab.id, text: watched ? "●" : "" });
    await browser.browserAction.setBadgeBackgroundColor({ tabId: tab && tab.id, color: "#238636" });
    await browser.browserAction.setTitle({
      tabId: tab && tab.id,
      title: watched ? "Page Watch — this page is watched" : "Page Watch"
    });
  } catch (_) {
    // Restricted/internal pages may not be readable. Keep the indicator clear.
    try { await browser.browserAction.setBadgeText({ text: "" }); } catch (_) {}
  }
}

async function exportSnapshot(watch, snapshot) {
  const payload = JSON.stringify({
    format: "page-watch-snapshot-v1",
    watch: { id: watch.id, url: watch.url, title: watch.title },
    capturedAt: snapshot.capturedAt,
    changed: snapshot.changed,
    text: snapshot.text
  }, null, 2);
  const blobUrl = URL.createObjectURL(new Blob([payload], { type: "application/json" }));
  try {
    await browser.downloads.download({
      url: blobUrl,
      filename: `${EXPORT_DIR}/${watch.id}_${timestamp(new Date(snapshot.capturedAt))}.json`,
      conflictAction: "uniquify",
      saveAs: false
    });
  } finally {
    // Let Firefox finish consuming the Blob URL before revoking it.
    setTimeout(() => URL.revokeObjectURL(blobUrl), 60000);
  }
}

async function recordCapture({ url, title, text }) {
  const cleanUrl = new URL(url);
  cleanUrl.hash = "";
  const canonicalUrl = cleanUrl.href;
  const id = watchId(canonicalUrl);
  const data = await loadData();
  let watch = data.watches.find(item => item.id === id && item.url === canonicalUrl);
  if (!watch) {
    watch = { id, url: canonicalUrl, title: title || canonicalUrl, createdAt: new Date().toISOString(), lastCheckedAt: null, lastChangedAt: null, snapshots: [] };
    data.watches.push(watch);
  }

  const previous = watch.snapshots.length ? watch.snapshots[watch.snapshots.length - 1] : null;
  const capturedAt = new Date().toISOString();
  const changed = !previous || previous.text !== text;
  const snapshot = { capturedAt, changed, text };
  watch.title = title || watch.title;
  watch.lastCheckedAt = capturedAt;
  if (changed) watch.lastChangedAt = capturedAt;
  watch.snapshots.push(snapshot);
  await saveData(data);
  await exportSnapshot(watch, snapshot);
  return { watch, snapshot };
}

async function captureTab(tabId) {
  const results = await browser.tabs.executeScript(tabId, {
    code: `(() => ({ url: location.href, title: document.title || location.hostname, text: document.body ? document.body.innerText : "" }))()`
  });
  if (!results || !results[0] || !results[0].url) throw new Error("Could not read page text. This page may be restricted by Firefox.");
  return recordCapture(results[0]);
}

async function waitForTab(tabId, timeoutMs = 45000) {
  const started = Date.now();
  while (Date.now() - started < timeoutMs) {
    let tab;
    try { tab = await browser.tabs.get(tabId); } catch (_) { throw new Error("The recheck tab was closed."); }
    if (tab.status === "complete") return;
    await new Promise(resolve => setTimeout(resolve, 300));
  }
  throw new Error("Timed out waiting for the page to load.");
}

async function recheck(id) {
  const data = await loadData();
  const watch = data.watches.find(item => item.id === id);
  if (!watch) throw new Error("Watch was removed.");
  const tab = await browser.tabs.create({ url: watch.url, active: false });
  try {
    await waitForTab(tab.id);
    // Give client-rendered pages a short settling period after navigation.
    await new Promise(resolve => setTimeout(resolve, 1500));
    const result = await captureTab(tab.id);
    return result.watch;
  } finally {
    await browser.tabs.remove(tab.id).catch(() => {});
  }
}

browser.runtime.onMessage.addListener((message) => {
  if (message.type === "capture-active") {
    return browser.tabs.query({ active: true, currentWindow: true }).then(tabs => {
      if (!tabs[0]) throw new Error("No active tab.");
      return captureTab(tabs[0].id);
    });
  }
  if (message.type === "get-data") return loadData();
  if (message.type === "recheck") return recheck(message.id);
  if (message.type === "delete-watch") {
    return loadData().then(data => {
      data.watches = data.watches.filter(item => item.id !== message.id);
      return saveData(data).then(() => data);
    });
  }
  if (message.type === "open-dashboard") {
    return browser.tabs.create({ url: browser.runtime.getURL("dashboard.html") });
  }
  return undefined;
});

browser.tabs.onActivated.addListener(({ tabId }) => updateWatchedIndicator(tabId));
browser.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url || changeInfo.status === "complete") updateWatchedIndicator(tabId);
});
browser.windows.onFocusChanged.addListener(windowId => {
  if (windowId !== browser.windows.WINDOW_ID_NONE) updateWatchedIndicator();
});
browser.storage.onChanged.addListener((changes, areaName) => {
  if (areaName === "local" && changes[STORAGE_KEY]) updateWatchedIndicator();
});
updateWatchedIndicator();
