/* global browser */

const status = document.getElementById("status");
document.getElementById("capture").addEventListener("click", async () => {
  status.textContent = "Saving snapshot…";
  try {
    const result = await browser.runtime.sendMessage({ type: "capture-active" });
    status.textContent = `Saved ${result.watch.snapshots.length} snapshot${result.watch.snapshots.length === 1 ? "" : "s"}.`;
  } catch (error) {
    status.textContent = error.message || String(error);
  }
});

document.getElementById("dashboard").addEventListener("click", () => {
  browser.runtime.sendMessage({ type: "open-dashboard" });
  window.close();
});
