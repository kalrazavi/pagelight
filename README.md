# Pagelight: lightweight PDF reader and form filler for Mac

Copyright (c) 2026 Ali Razavi. All rights reserved. Owned and controlled solely by Ali Razavi. Terms: see LICENSE.

**A small, fast PDF reader and form filler for the Mac.** Built on Apple's own PDFKit: no accounts, no internet use, about a thousand lines of Swift.

<p><img src="preview/fill_a_form.png" width="720" alt="Pagelight with a sample workshop form: typed text sits on the printed lines and three printed boxes are ticked"></p>

## Why I built it

The PDF reader I had was very slow, just to show a file. I only need three things from a PDF app: open quickly, let me click links and search, and let me fill in a form. Pagelight does those and nothing else.

## What it does

- Clickable links: web/e-mail links open in your browser/mail app; links inside the PDF jump to the page. Back/Forward (Cmd+[ / Cmd+]) returns after a jump.
- Search as you type (Cmd+F), Enter = next match, Shift+Enter = previous, Cmd+G / Shift+Cmd+G.
- Page box: type a page number and press Enter. Remembers the page you left off on.
- Thumbnails sidebar (Option+Cmd+T), zoom (Cmd + / Cmd - / Cmd 9 fit / Cmd 0 actual size), continuous / single / two-page views (Cmd 1/2/3), rotate (Cmd L / Cmd R), full screen, print, copy text, tabs.
- Write text (Cmd+T): click anywhere and type; text sits on a printed line if there is one just below. Click elsewhere to finish, Return for a new line. Drag to move, arrow keys to nudge, double-click to edit, Delete to remove, A/A buttons for size, Cmd+Z to undo.
- Tick boxes (Shift+Cmd+X): click a printed box to put an X in it, click again to remove it. Real fillable fields in a PDF also work, with no tool needed.
- Save (Cmd+S): the first save of a form makes a new "... filled.pdf", so the blank stays blank; after that it saves in place and the text stays editable. Export Final Copy (Shift+Cmd+E) makes a copy whose text is part of the page (links are not kept).

<p><img src="preview/thumbnails.png" width="720" alt="The same sample form with the page thumbnails open on the left"></p>

## Build

`./build.sh` (needs only the Swift command line tools) → installs `/Applications/Pagelight.app`. `./build.sh --no-install` only builds. Reader code: `src/main.swift`; writing code: `src/writing.swift`.

Version history: [the changelog below](#changelog).

## About the author

Built by **Ali Razavi**, an AI implementation and customer success specialist working with voice AI and AI agents. More of my apps are on [my GitHub profile](https://github.com/kalrazavi), and you can find me on [LinkedIn](https://www.linkedin.com/in/ali-razavi-k/).

## Changelog
Every version of Pagelight and every problem I found and had fixed. I used each build on my own PDFs, found what was wrong, worked out what it should do instead, and had it fixed. Each entry lists what I noticed, why it happened, and what changed.

Dates are when the change went live on my Mac. The code came to GitHub on 12 Dec 2026 in one piece (`2dfd24b`), so the earlier versions have no commits of their own.

---

### v1.1.1 · 28 Dec 2026 · Opening a file from the app itself

#### Fixed
- **Pagelight quit instead of opening the file.**
  Noticed: starting Pagelight on its own and choosing a PDF in its Open window closed the app. Opening a PDF from Finder worked.
  Cause: v1.0.1 made Pagelight quit when its last window closes, and the Open window counted as that last window.
  Fix: it now waits until the chosen file is on screen. If a file cannot be opened, it says why.

#### Added
- Pictures of the app in the README.

### v1.1 · 12 Dec 2026 · Filling in forms
`2dfd24b`

#### Added
- **Write on a PDF.**
  Noticed: I had a form to fill in and Pagelight could only read.
  Change: a Text tool (Cmd+T): click anywhere and type. The text sits on a printed line if there is one just below. Drag to move, arrow keys to nudge, double-click to edit, two buttons for size, Cmd+Z to undo.
- **Tick boxes.**
  Change: a second tool (Shift+Cmd+X) puts an X in a printed box and snaps to the box, so the X sits in the middle. Click again to remove it. Real fillable fields in a PDF work without any tool.
- **The blank form stays blank.**
  Change: the first save of a form makes a new "... filled.pdf" next to it. After that it saves in place and the text stays editable.
- **Export Final Copy** (Shift+Cmd+E) makes a copy whose text is part of the page.

#### Fixed
- **Text landed in the wrong place in the final copy.**
  Noticed: in the exported copy the typed text sat away from where I had put it.
  Cause: PDFKit's own option for burning writing into the page misplaces text.
  Fix: Pagelight now redraws each page itself for the final copy.
- **A rebuild could throw away unsaved writing.**
  Cause: the build script stopped the running app outright.
  Fix: it now asks Pagelight to quit, so the unsaved-changes warning appears first.

#### Not tested yet
- How the filled PDFs look in other vendors' readers, printing, and password-protected PDFs.

### v1.0.1 · 26 Nov 2026 · No leftover Dock icon
#### Changed
- **Pagelight quits when the last PDF window closes.**
  Noticed: after closing a PDF the app stayed in the Dock with nothing open.
  Change: closing the last window quits the app, and so does cancelling the Open panel at launch.

### v1.0 · 23 Nov 2026 · First version
#### Added
- A PDF reader that opens quickly: clickable links (web links open in the browser, links inside the PDF jump to the page), Back and Forward after a jump, search as you type, a page box, thumbnails, zoom, continuous / single / two-page views, rotate, print, tabs. It remembers the page I left off on in each file.

#### Fixed
- **The thumbnails sidebar took half the window.**
  Cause: the split view I first used divided the window in two equal halves.
  Fix: the sidebar is now a fixed 170 points wide.
