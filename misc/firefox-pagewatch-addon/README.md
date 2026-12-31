# Page Watch Firefox add-on

Page Watch saves the rendered plain text of a page loaded in Firefox. It keeps
watch metadata and full snapshot history in Firefox extension storage, and
exports every capture as an individual JSON file below
`Downloads/page-watch/`. Each JSON file contains the URL, title, capture time,
whether the text changed from the prior capture, and the complete text.

## Install for local development

1. Open `about:debugging#/runtime/this-firefox` in Firefox.
2. Choose **Load Temporary Add-on…** and select `manifest.json` from this
   directory.
3. Use the Page Watch toolbar button to save the currently open page, then
   choose **Open watch list** to review snapshots, compare two versions, or
recheck a page. A green toolbar badge marks the active URL when it is already
in the watch list; URL fragments are ignored for this check.

Temporary add-ons are removed when Firefox restarts; load the manifest again
after a restart.

## First-version behavior and limits

- Captures `document.body.innerText` after the page is already loaded. It does
  not save HTML, images, or other page assets.
- Recheck opens the saved URL in an inactive tab in this Firefox profile,
  waits for navigation and a short render delay, captures the text, then closes
  the tab. Pages with delayed rendering may need a longer delay in a later
  version.
- A watch is identified by its URL with the fragment removed. Query parameters
  are preserved.
- Compare currently shows a compact line-oriented diff around the first and
  last changed lines.
- JSON export names use the stable watch ID and UTC capture time. The browser
  may append a suffix if a filename already exists.
- Firefox controls the Downloads root. Arbitrary destination directories,
  scheduled background checks, and selector-based capture are not implemented
  yet. Bulk recheck runs selected watches sequentially in inactive tabs.
- Extension storage is the working history store; Downloads JSON exports are
  portable backups. Removing a watch removes it from the add-on but does not
  delete exported files.
