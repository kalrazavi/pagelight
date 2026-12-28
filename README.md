# Pagelight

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

Version history: [CHANGELOG.md](CHANGELOG.md).
