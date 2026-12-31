/* global browser */

let data = { watches: [] };
let sortKey = "title";
let sortAscending = true;
let compareWatch = null;
const selectedIds = new Set();

const tbody = document.getElementById("watches");
const status = document.getElementById("status");
const comparison = document.getElementById("comparison");
const olderSelect = document.getElementById("older");
const newerSelect = document.getElementById("newer");
const diffElement = document.getElementById("diff");

function dateLabel(value) {
  if (!value) return "—";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "—";
  const pad = number => String(number).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())} ` +
    `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`;
}

function textCell(value) {
  const cell = document.createElement("td");
  cell.textContent = value;
  return cell;
}

function render() {
  tbody.replaceChildren();
  const watches = [...data.watches].sort((a, b) => {
    const av = a[sortKey] || "";
    const bv = b[sortKey] || "";
    return (String(av).localeCompare(String(bv), undefined, { numeric: true }) || a.url.localeCompare(b.url)) * (sortAscending ? 1 : -1);
  });
  for (const watch of watches) {
    const row = document.createElement("tr");
    const selectCell = document.createElement("td");
    const checkbox = document.createElement("input");
    checkbox.type = "checkbox";
    checkbox.checked = selectedIds.has(watch.id);
    checkbox.setAttribute("aria-label", `Select ${watch.title}`);
    checkbox.addEventListener("change", () => {
      if (checkbox.checked) selectedIds.add(watch.id);
      else selectedIds.delete(watch.id);
      updateSelectionControls();
    });
    selectCell.append(checkbox);
    const urlCell = document.createElement("td");
    const link = document.createElement("a");
    link.href = watch.url;
    link.textContent = watch.url;
    link.title = watch.url;
    urlCell.append(link);
    row.append(selectCell, urlCell, textCell(watch.title), textCell(dateLabel(watch.lastCheckedAt)), textCell(dateLabel(watch.lastChangedAt)), textCell(String(watch.snapshots.length)));

    const actions = document.createElement("td");
    const compareButton = document.createElement("button");
    compareButton.textContent = "Compare";
    compareButton.disabled = watch.snapshots.length < 2;
    compareButton.addEventListener("click", () => openComparison(watch));
    const recheckButton = document.createElement("button");
    recheckButton.textContent = "Recheck";
    recheckButton.addEventListener("click", () => runRecheck(watch.id));
    const deleteButton = document.createElement("button");
    deleteButton.textContent = "Remove";
    deleteButton.className = "danger";
    deleteButton.addEventListener("click", () => removeWatch(watch.id));
    actions.append(compareButton, recheckButton, deleteButton);
    row.append(actions);
    tbody.append(row);
  }
  updateSelectionControls();
}

function updateSelectionControls() {
  document.getElementById("recheck-selected").disabled = selectedIds.size === 0;
  const all = document.getElementById("select-all");
  all.checked = data.watches.length > 0 && selectedIds.size === data.watches.length;
  all.indeterminate = selectedIds.size > 0 && !all.checked;
}

function unifiedDiff(oldText, newText) {
  const a = oldText.split("\n");
  const b = newText.split("\n");
  let prefix = 0;
  while (prefix < a.length && prefix < b.length && a[prefix] === b[prefix]) prefix++;
  let suffix = 0;
  while (suffix < a.length - prefix && suffix < b.length - prefix && a[a.length - 1 - suffix] === b[b.length - 1 - suffix]) suffix++;
  const out = ["--- older snapshot", "+++ newer snapshot", "@@ changed section @@"];
  if (prefix > 0) out.push(" " + a[prefix - 1]);
  for (const line of a.slice(prefix, a.length - suffix)) out.push("-" + line);
  for (const line of b.slice(prefix, b.length - suffix)) out.push("+" + line);
  if (suffix > 0) out.push(" " + a[a.length - suffix]);
  return out.join("\n");
}

function renderDiff() {
  if (!compareWatch || olderSelect.selectedIndex < 0 || newerSelect.selectedIndex < 0) return;
  const older = compareWatch.snapshots[Number(olderSelect.value)];
  const newer = compareWatch.snapshots[Number(newerSelect.value)];
  diffElement.textContent = unifiedDiff(older.text, newer.text);
}

function openComparison(watch) {
  compareWatch = watch;
  document.getElementById("compare-title").textContent = `— ${watch.title}`;
  const options = watch.snapshots.map((snapshot, index) => {
    const option = document.createElement("option");
    option.value = String(index);
    option.textContent = `${dateLabel(snapshot.capturedAt)}${snapshot.changed ? " (changed)" : " (same)"}`;
    return option;
  });
  olderSelect.replaceChildren(...options.map(option => option.cloneNode(true)));
  newerSelect.replaceChildren(...options.map(option => option.cloneNode(true)));
  olderSelect.selectedIndex = Math.max(0, options.length - 2);
  newerSelect.selectedIndex = options.length - 1;
  comparison.hidden = false;
  renderDiff();
  comparison.scrollIntoView({ behavior: "smooth", block: "start" });
}

async function refresh() {
  data = await browser.runtime.sendMessage({ type: "get-data" });
  render();
}

async function runRecheck(id) {
  status.textContent = "Rechecking in a background Firefox tab…";
  try {
    await browser.runtime.sendMessage({ type: "recheck", id });
    status.textContent = "Recheck saved.";
    await refresh();
  } catch (error) {
    status.textContent = error.message || String(error);
  }
}

async function removeWatch(id) {
  if (!window.confirm("Remove this page from the watch list? Existing JSON exports remain in Downloads.")) return;
  data = await browser.runtime.sendMessage({ type: "delete-watch", id });
  selectedIds.delete(id);
  if (compareWatch && compareWatch.id === id) comparison.hidden = true;
  render();
}

document.querySelectorAll("[data-sort]").forEach(button => button.addEventListener("click", () => {
  const next = button.dataset.sort;
  if (sortKey === next) sortAscending = !sortAscending;
  else { sortKey = next; sortAscending = true; }
  render();
}));
document.getElementById("select-all").addEventListener("change", event => {
  if (event.target.checked) data.watches.forEach(watch => selectedIds.add(watch.id));
  else selectedIds.clear();
  render();
});
document.getElementById("recheck-selected").addEventListener("click", async () => {
  const ids = [...selectedIds];
  for (let index = 0; index < ids.length; index++) {
    status.textContent = `Rechecking ${index + 1} of ${ids.length}…`;
    try {
      await browser.runtime.sendMessage({ type: "recheck", id: ids[index] });
    } catch (error) {
      status.textContent = `Stopped: ${error.message || error}`;
      await refresh();
      return;
    }
  }
  status.textContent = `Rechecked ${ids.length} page${ids.length === 1 ? "" : "s"}.`;
  await refresh();
});
olderSelect.addEventListener("change", renderDiff);
newerSelect.addEventListener("change", renderDiff);
refresh().catch(error => { status.textContent = error.message || String(error); });
