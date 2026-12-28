// Copyright (c) 2026 Ali Razavi. All rights reserved. Owned and controlled solely by Ali Razavi: no licence check, no remote control, no backdoor. Terms: see the LICENSE file.
// Pagelight: a small, fast PDF reader and form filler built on Apple's PDFKit. Clickable links, search, thumbnails, zoom, print, remembers your page. Writing on pages is in writing.swift.
import AppKit
import PDFKit
import UniformTypeIdentifiers

// MARK: - Document

@objc(PDFDoc)
final class PDFDoc: NSDocument, PDFDocumentDelegate {
    var pdf: PDFDocument?
    var writer: WritingView? { (windowControllers.first as? ReaderWindowController)?.pdfView }

    override class var autosavesInPlace: Bool { false }
    override class var readableTypes: [String] { ["com.adobe.pdf"] }
    override class func isNativeType(_ type: String) -> Bool { true }
    override class var writableTypes: [String] { ["com.adobe.pdf"] }

    override func read(from url: URL, ofType typeName: String) throws {
        guard let d = PDFDocument(url: url) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError,
                          userInfo: [NSLocalizedDescriptionKey: "This file could not be opened as a PDF."])
        }
        d.delegate = self
        pdf = d
    }
    // Text written earlier with Pagelight stays editable when the file is opened again.
    func `class`(forAnnotationType type: String) -> AnyClass {
        type.replacingOccurrences(of: "/", with: "") == "FreeText" ? Mark.self : PDFAnnotation.self
    }

    // MARK: Saving

    static let savedTag = "local.pagelight.saved"
    /// The first save of a file that Pagelight did not write goes to a new copy, so the blank form stays blank.
    var needsCopy: Bool {
        guard let path = fileURL?.path else { return true }
        return getxattr(path, Self.savedTag, nil, 0, 0, 0) < 0
    }
    override var isDocumentEdited: Bool { super.isDocumentEdited || (writer?.hasPendingText ?? false) }

    func finishTyping() {
        writer?.commit()
        // Ends typing in a real form field, so its value is stored.
        if let w = writer, let f = w.window?.firstResponder as? NSView, f !== w, f.isDescendant(of: w) { w.window?.makeFirstResponder(w) }
    }
    override func data(ofType typeName: String) throws -> Data {
        guard let pdf, let data = Mark.saved(pdf) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                          userInfo: [NSLocalizedDescriptionKey: "This PDF could not be saved."])
        }
        return data
    }
    override func save(withDelegate d: Any?, didSave sel: Selector?, contextInfo c: UnsafeMutableRawPointer?) {
        finishTyping()
        if needsCopy { runModalSavePanel(for: .saveAsOperation, delegate: d, didSave: sel, contextInfo: c) }
        else { super.save(withDelegate: d, didSave: sel, contextInfo: c) }
    }
    override func saveAs(_ sender: Any?) { finishTyping(); super.saveAs(sender) }
    override func prepareSavePanel(_ panel: NSSavePanel) -> Bool {
        if needsCopy, let url = fileURL { panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + " filled.pdf" }
        return true
    }
    override func save(to url: URL, ofType t: String, for op: NSDocument.SaveOperationType, completionHandler done: @escaping (Error?) -> Void) {
        super.save(to: url, ofType: t, for: op) { err in
            if err == nil, op == .saveOperation || op == .saveAsOperation { _ = setxattr(url.path, Self.savedTag, "1", 1, 0, 0) }
            done(err)
        }
    }
    override func canClose(withDelegate d: Any, shouldClose sel: Selector?, contextInfo c: UnsafeMutableRawPointer?) {
        finishTyping()
        super.canClose(withDelegate: d, shouldClose: sel, contextInfo: c)
    }
    /// A copy for sending: everything written becomes part of the page and can no longer be edited.
    @objc func exportFinal(_ s: Any?) {
        finishTyping()
        guard let pdf, let win = windowForSheet else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? "Document") + " final.pdf"
        panel.beginSheetModal(for: win) { r in
            guard r == .OK, let url = panel.url else { return }
            let ok = flattened(pdf)
            do {
                guard let ok else { throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError) }
                try ok.write(to: url, options: .atomic)
            } catch { self.presentError(error) }
        }
    }

    override func makeWindowControllers() {
        addWindowController(ReaderWindowController(doc: self))
    }

    override func printDocument(_ s: Any?) { finishTyping(); super.printDocument(s) }
    override func printOperation(withSettings printSettings: [NSPrintInfo.AttributeKey: Any]) throws -> NSPrintOperation {
        guard let pdf, let op = pdf.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadUnknownError)
        }
        return op
    }
}

// MARK: - Window

final class ReaderWindowController: NSWindowController, NSToolbarDelegate, PDFViewDelegate, NSSearchFieldDelegate, NSTextFieldDelegate, NSWindowDelegate {
    let pdfView = WritingView()
    var textBtn: NSButton?, checkBtn: NSButton?
    let thumbs = PDFThumbnailView()
    let split = NSStackView()
    let pageField = NSTextField()
    let pageTotal = NSTextField(labelWithString: "/ 0")
    let search = NSSearchField()
    var lastFind: PDFSelection?
    var lastQuery = ""
    weak var pdfDoc: PDFDoc?

    init(doc: PDFDoc) {
        pdfDoc = doc
        let frame = NSScreen.main.map { s -> NSRect in
            let v = s.visibleFrame
            let h = v.height * 0.9, w = min(v.width * 0.8, h * 0.85 + 180)
            return NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h)
        } ?? NSRect(x: 100, y: 100, width: 900, height: 1000)
        let win = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.minSize = NSSize(width: 420, height: 320)
        win.tabbingMode = .preferred
        super.init(window: win)
        win.delegate = self
        build(doc: doc)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build(doc: PDFDoc) {
        guard let win = window else { return }
        pdfView.document = doc.pdf
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = NSColor.windowBackgroundColor
        pdfView.delegate = self
        pdfView.pdfDoc = doc
        pdfView.onToolChange = { [weak self] in self?.showTool() }
        pdfView.watch()

        thumbs.pdfView = pdfView
        thumbs.thumbnailSize = NSSize(width: 110, height: 140)
        thumbs.backgroundColor = NSColor.underPageBackgroundColor
        thumbs.translatesAutoresizingMaskIntoConstraints = false
        thumbs.widthAnchor.constraint(equalToConstant: 170).isActive = true

        split.orientation = .horizontal
        split.spacing = 0
        split.distribution = .fill
        split.addArrangedSubview(thumbs)
        split.addArrangedSubview(pdfView)
        pdfView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        win.contentView = split
        thumbs.isHidden = !UserDefaults.standard.bool(forKey: "showThumbs")

        let tb = NSToolbar(identifier: "reader")
        tb.delegate = self
        tb.displayMode = .iconOnly
        win.toolbar = tb
        win.toolbarStyle = .unified

        pageField.alignment = .right
        pageField.delegate = self
        pageField.target = self
        pageField.action = #selector(goToTypedPage)
        pageField.widthAnchor.constraint(equalToConstant: 46).isActive = true
        pageTotal.textColor = .secondaryLabelColor

        search.placeholderString = "Search"
        search.sendsWholeSearchString = false  // search live while typing; Enter = next match, Shift+Enter = previous
        search.target = self
        search.action = #selector(runSearch)
        search.delegate = self
        search.widthAnchor.constraint(equalToConstant: 190).isActive = true

        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: pdfView)

        // Return to the page you left off on.
        if let url = doc.fileURL, let pdf = doc.pdf,
           let saved = (UserDefaults.standard.dictionary(forKey: "lastPage") as? [String: Int])?[url.path],
           saved > 0, saved < pdf.pageCount, let page = pdf.page(at: saved) {
            DispatchQueue.main.async { self.pdfView.go(to: page) }
        }
        pageChanged()
    }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String { displayName }

    // MARK: Links

    func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        // Web, mail and file links open in their usual app. Links inside the PDF are handled by PDFKit itself.
        NSWorkspace.shared.open(url)
    }

    // MARK: Pages

    @objc func pageChanged() {
        guard let pdf = pdfView.document else { return }
        let idx = pdfView.currentPage.map { pdf.index(for: $0) } ?? 0
        if window?.firstResponder != pageField.currentEditor() { pageField.stringValue = "\(idx + 1)" }
        pageTotal.stringValue = "/ \(pdf.pageCount)"
        if let url = pdfDoc?.fileURL {
            var d = (UserDefaults.standard.dictionary(forKey: "lastPage") as? [String: Int]) ?? [:]
            d[url.path] = idx
            if d.count > 300 { d.removeAll() }
            UserDefaults.standard.set(d, forKey: "lastPage")
        }
    }

    @objc func goToTypedPage() {
        guard let pdf = pdfView.document, let n = Int(pageField.stringValue.trimmingCharacters(in: .whitespaces)) else { pageChanged(); return }
        let i = max(1, min(pdf.pageCount, n)) - 1
        if let p = pdf.page(at: i) { pdfView.go(to: p) }
        window?.makeFirstResponder(pdfView)
        pageChanged()
    }

    @objc func goToPage(_ s: Any?) {
        window?.makeFirstResponder(pageField)
        pageField.selectText(nil)
    }

    // MARK: Search

    @objc func runSearch() {
        let q = search.stringValue
        guard let pdf = pdfView.document else { return }
        if q.isEmpty { pdfView.highlightedSelections = nil; lastFind = nil; lastQuery = ""; return }
        if q != lastQuery {
            lastQuery = q; lastFind = nil
            let all = pdf.findString(q, withOptions: [.caseInsensitive, .diacriticInsensitive])
            all.forEach { $0.color = NSColor.systemYellow.withAlphaComponent(0.55) }
            pdfView.highlightedSelections = all
            if all.isEmpty { NSSound.beep(); return }
        }
        findStep(backwards: NSEvent.modifierFlags.contains(.shift))
    }

    func findStep(backwards: Bool) {
        guard let pdf = pdfView.document, !lastQuery.isEmpty else { return }
        var opts: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if backwards { opts.insert(.backwards) }
        var next = pdf.findString(lastQuery, fromSelection: lastFind, withOptions: opts)
        if next == nil { next = pdf.findString(lastQuery, fromSelection: nil, withOptions: opts) } // wrap around
        guard let sel = next else { NSSound.beep(); return }
        lastFind = sel
        sel.color = NSColor.systemOrange
        pdfView.setCurrentSelection(sel, animate: false)
        pdfView.go(to: sel)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if control === search, sel == #selector(NSResponder.cancelOperation(_:)) {
            search.stringValue = ""; runSearch(); window?.makeFirstResponder(pdfView); return true
        }
        return false
    }

    @objc func performFindPanelAction(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? 1
        switch tag {
        case 2: lastQuery.isEmpty ? focusSearch() : findStep(backwards: false)
        case 3: lastQuery.isEmpty ? focusSearch() : findStep(backwards: true)
        default: focusSearch()
        }
    }
    func focusSearch() { window?.makeFirstResponder(search); search.selectText(nil) }

    // MARK: Writing

    func windowWillReturnUndoManager(_ w: NSWindow) -> UndoManager? { pdfDoc?.undoManager }
    func showTool() {
        textBtn?.state = pdfView.tool == .text ? .on : .off
        checkBtn?.state = pdfView.tool == .check ? .on : .off
    }
    @objc func textTool(_ s: Any?) { pdfView.tool = pdfView.tool == .text ? .none : .text; showTool() }
    @objc func checkTool(_ s: Any?) { pdfView.tool = pdfView.tool == .check ? .none : .check; showTool() }
    @objc func biggerText(_ s: Any?) { pdfView.resizeText(by: 1) }
    @objc func smallerText(_ s: Any?) { pdfView.resizeText(by: -1) }
    @objc func deleteMark(_ s: Any?) { pdfView.deleteSelected() }
    @objc func saveFromToolbar(_ s: Any?) { pdfDoc?.save(s) }

    // MARK: View actions

    @objc func toggleThumbs(_ s: Any?) {
        thumbs.isHidden.toggle()
        UserDefaults.standard.set(!thumbs.isHidden, forKey: "showThumbs")
    }
    @objc func zoomIn(_ s: Any?) { pdfView.zoomIn(s) }
    @objc func zoomOut(_ s: Any?) { pdfView.zoomOut(s) }
    @objc func zoomFit(_ s: Any?) { pdfView.autoScales = true }
    @objc func actualSize(_ s: Any?) { pdfView.autoScales = false; pdfView.scaleFactor = 1 }
    @objc func setContinuous(_ s: Any?) { pdfView.displayMode = .singlePageContinuous }
    @objc func setSingle(_ s: Any?) { pdfView.displayMode = .singlePage }
    @objc func setTwoUp(_ s: Any?) { pdfView.displayMode = .twoUpContinuous }
    @objc func goBackLink(_ s: Any?) { if pdfView.canGoBack { pdfView.goBack(s) } }
    @objc func goForwardLink(_ s: Any?) { if pdfView.canGoForward { pdfView.goForward(s) } }
    @objc func nextPage(_ s: Any?) { pdfView.goToNextPage(s) }
    @objc func prevPage(_ s: Any?) { pdfView.goToPreviousPage(s) }
    @objc func firstPage(_ s: Any?) { pdfView.goToFirstPage(s) }
    @objc func lastPage(_ s: Any?) { pdfView.goToLastPage(s) }
    @objc func rotateRight(_ s: Any?) { rotate(90) }
    @objc func rotateLeft(_ s: Any?) { rotate(-90) }
    func rotate(_ by: Int) {
        guard let pdf = pdfView.document else { return }
        pdfView.commit(); pdfView.select(nil)
        let cur = pdfView.currentPage
        for i in 0..<pdf.pageCount { if let p = pdf.page(at: i) { p.rotation = (p.rotation + by + 360) % 360 } }
        pdfView.layoutDocumentView()
        if let cur { pdfView.go(to: cur) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(textTool(_:)): item.state = pdfView.tool == .text ? .on : .off; return true
        case #selector(checkTool(_:)): item.state = pdfView.tool == .check ? .on : .off; return true
        case #selector(deleteMark(_:)): return pdfView.selected != nil
        case #selector(goBackLink(_:)): return pdfView.canGoBack
        case #selector(goForwardLink(_:)): return pdfView.canGoForward
        case #selector(toggleThumbs(_:)): item.title = thumbs.isHidden ? "Show Thumbnails" : "Hide Thumbnails"; return true
        case #selector(setContinuous(_:)): item.state = pdfView.displayMode == .singlePageContinuous ? .on : .off; return true
        case #selector(setSingle(_:)): item.state = pdfView.displayMode == .singlePage ? .on : .off; return true
        case #selector(setTwoUp(_:)): item.state = pdfView.displayMode == .twoUpContinuous ? .on : .off; return true
        default: return true
        }
    }

    // MARK: Toolbar

    static let ids: [NSToolbarItem.Identifier] = [.init("thumbs"), .init("nav"), .flexibleSpace, .init("page"), .flexibleSpace, .init("write"), .init("save"), .init("zoom"), .init("search")]
    func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Self.ids }
    func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { Self.ids }

    func toolbar(_ t: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar f: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: id)
        func btn(_ sym: String, _ tip: String, _ sel: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: sym, accessibilityDescription: tip)!, target: self, action: sel)
            b.bezelStyle = .texturedRounded; b.toolTip = tip; return b
        }
        switch id.rawValue {
        case "thumbs":
            item.label = "Thumbnails"
            item.view = btn("sidebar.left", "Show or hide page thumbnails", #selector(toggleThumbs(_:)))
        case "nav":
            item.label = "Back / Forward"
            let s = NSStackView(views: [btn("chevron.left", "Back (after following a link)", #selector(goBackLink(_:))),
                                        btn("chevron.right", "Forward", #selector(goForwardLink(_:)))])
            s.spacing = 2; item.view = s
        case "page":
            item.label = "Page"
            let s = NSStackView(views: [pageField, pageTotal]); s.spacing = 4; item.view = s
        case "write":
            item.label = "Write"
            let t = btn("character.cursor.ibeam", "Write text: click anywhere on the page and type (Cmd T)", #selector(textTool(_:)))
            let c = btn("checkmark.square", "Tick boxes: click a box to put an X in it (Shift Cmd X)", #selector(checkTool(_:)))
            for b in [t, c] { b.setButtonType(.pushOnPushOff) }
            textBtn = t; checkBtn = c
            let s = NSStackView(views: [t, c, btn("textformat.size.smaller", "Smaller text", #selector(smallerText(_:))),
                                        btn("textformat.size.larger", "Bigger text", #selector(biggerText(_:)))])
            s.spacing = 2; item.view = s
            showTool()
        case "save":
            item.label = "Save"
            item.view = btn("square.and.arrow.down", "Save as PDF (Cmd S)", #selector(saveFromToolbar(_:)))
        case "zoom":
            item.label = "Zoom"
            let s = NSStackView(views: [btn("minus.magnifyingglass", "Zoom out", #selector(zoomOut(_:))),
                                        btn("arrow.up.left.and.arrow.down.right", "Fit to window", #selector(zoomFit(_:))),
                                        btn("plus.magnifyingglass", "Zoom in", #selector(zoomIn(_:)))])
            s.spacing = 2; item.view = s
        case "search":
            item.label = "Search"; item.view = search
        default: return nil
        }
        return item
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    // True from the start-up Open panel until its files are on screen. The panel counts as a window,
    // so without this its closing looked like "last window closed" and Pagelight quit before the file opened.
    private var choosing = false

    func applicationWillFinishLaunching(_ n: Notification) {
        _ = NSDocumentController.shared
        NSApp.mainMenu = buildMenu()
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let dc = NSDocumentController.shared
            guard dc.documents.isEmpty else { return }
            // Opened without a file: ask for one, and quit if the panel is cancelled.
            self.choosing = true
            dc.beginOpenPanel { urls in
                guard let urls = urls, !urls.isEmpty else {
                    self.choosing = false
                    if dc.documents.isEmpty { NSApp.terminate(nil) }
                    return
                }
                var left = urls.count
                for u in urls {
                    dc.openDocument(withContentsOf: u, display: true) { _, _, error in
                        if let error = error { NSApp.presentError(error) }
                        left -= 1
                        guard left == 0 else { return }
                        self.choosing = false
                        if dc.documents.isEmpty { NSApp.terminate(nil) }
                    }
                }
            }
        }
    }
    func applicationShouldOpenUntitledFile(_ s: NSApplication) -> Bool { false }
    // Quit when the last PDF window is closed, so the Dock icon does not linger.
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { !choosing }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool {
        if !v { NSDocumentController.shared.openDocument(nil) }
        return false
    }

    func buildMenu() -> NSMenu {
        let main = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let top = NSMenuItem(); let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }; top.submenu = m; main.addItem(top); return m
        }
        func it(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; i.tag = tag; return i
        }
        let sep = { NSMenuItem.separator() }

        _ = sub("Pagelight", [
            it("About Pagelight", #selector(NSApplication.orderFrontStandardAboutPanel(_:))), sep(),
            it("Hide Pagelight", #selector(NSApplication.hide(_:)), "h"),
            it("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            it("Show All", #selector(NSApplication.unhideAllApplications(_:))), sep(),
            it("Quit Pagelight", #selector(NSApplication.terminate(_:)), "q")])

        let recent = it("Open Recent", nil)
        let rm = NSMenu(title: "Open Recent")
        rm.addItem(it("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:))))
        recent.submenu = rm
        _ = sub("File", [
            it("Open…", #selector(NSDocumentController.openDocument(_:)), "o"), recent, sep(),
            it("Close", #selector(NSWindow.performClose(_:)), "w"),
            it("Save", #selector(NSDocument.save(_:)), "s"),
            it("Save As…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
            it("Export Final Copy…", #selector(PDFDoc.exportFinal(_:)), "e", [.command, .shift]), sep(),
            it("Show in Finder", #selector(AppDelegate.showInFinder(_:))),
            it("Print…", #selector(NSDocument.printDocument(_:)), "p")])

        _ = sub("Edit", [
            it("Undo", Selector(("undo:")), "z"),
            it("Redo", Selector(("redo:")), "z", [.command, .shift]), sep(),
            it("Cut", #selector(NSText.cut(_:)), "x"),
            it("Copy", #selector(NSText.copy(_:)), "c"),
            it("Paste", #selector(NSText.paste(_:)), "v"),
            it("Delete Text or Mark", #selector(ReaderWindowController.deleteMark(_:))),
            it("Select All", #selector(NSText.selectAll(_:)), "a"), sep(),
            it("Find…", #selector(ReaderWindowController.performFindPanelAction(_:)), "f", tag: 1),
            it("Find Next", #selector(ReaderWindowController.performFindPanelAction(_:)), "g", tag: 2),
            it("Find Previous", #selector(ReaderWindowController.performFindPanelAction(_:)), "g", [.command, .shift], tag: 3)])

        _ = sub("Write", [
            it("Write Text", #selector(ReaderWindowController.textTool(_:)), "t"),
            it("Tick Boxes", #selector(ReaderWindowController.checkTool(_:)), "x", [.command, .shift]), sep(),
            it("Bigger Text", #selector(ReaderWindowController.biggerText(_:)), ".", [.command, .shift]),
            it("Smaller Text", #selector(ReaderWindowController.smallerText(_:)), ",", [.command, .shift])])

        _ = sub("View", [
            it("Hide Thumbnails", #selector(ReaderWindowController.toggleThumbs(_:)), "t", [.command, .option]), sep(),
            it("Continuous Scroll", #selector(ReaderWindowController.setContinuous(_:)), "1"),
            it("Single Page", #selector(ReaderWindowController.setSingle(_:)), "2"),
            it("Two Pages", #selector(ReaderWindowController.setTwoUp(_:)), "3"), sep(),
            it("Zoom In", #selector(ReaderWindowController.zoomIn(_:)), "+"),
            it("Zoom In", #selector(ReaderWindowController.zoomIn(_:)), "="),
            it("Zoom Out", #selector(ReaderWindowController.zoomOut(_:)), "-"),
            it("Fit to Window", #selector(ReaderWindowController.zoomFit(_:)), "9"),
            it("Actual Size", #selector(ReaderWindowController.actualSize(_:)), "0"), sep(),
            it("Rotate Left", #selector(ReaderWindowController.rotateLeft(_:)), "l"),
            it("Rotate Right", #selector(ReaderWindowController.rotateRight(_:)), "r"), sep(),
            it("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        // second Zoom In item (Cmd =) stays working but hidden
        main.items.last?.submenu?.items.filter { $0.keyEquivalent == "=" }.forEach { $0.isHidden = true; $0.allowsKeyEquivalentWhenHidden = true }

        _ = sub("Go", [
            it("Back", #selector(ReaderWindowController.goBackLink(_:)), "["),
            it("Forward", #selector(ReaderWindowController.goForwardLink(_:)), "]"), sep(),
            it("Previous Page", #selector(ReaderWindowController.prevPage(_:)), String(Character(UnicodeScalar(NSUpArrowFunctionKey)!)), [.command, .option]),
            it("Next Page", #selector(ReaderWindowController.nextPage(_:)), String(Character(UnicodeScalar(NSDownArrowFunctionKey)!)), [.command, .option]),
            it("First Page", #selector(ReaderWindowController.firstPage(_:)), String(Character(UnicodeScalar(NSUpArrowFunctionKey)!))),
            it("Last Page", #selector(ReaderWindowController.lastPage(_:)), String(Character(UnicodeScalar(NSDownArrowFunctionKey)!))), sep(),
            it("Go to Page…", #selector(ReaderWindowController.goToPage(_:)), "l", [.command, .option])])

        let win = sub("Window", [
            it("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            it("Zoom", #selector(NSWindow.performZoom(_:))), sep(),
            it("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))])
        NSApp.windowsMenu = win
        return main
    }

    @objc func showInFinder(_ s: Any?) {
        if let url = NSDocumentController.shared.currentDocument?.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

// MARK: - Icon (build helper)

func renderIcon(to path: String) {
    let size: CGFloat = 1024
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let bg = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.13, green: 0.15, blue: 0.20, alpha: 1), ending: NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1))!.draw(in: bg, angle: -90)
    // page with folded corner
    let p = NSBezierPath()
    p.move(to: NSPoint(x: 300, y: 220)); p.line(to: NSPoint(x: 724, y: 220)); p.line(to: NSPoint(x: 724, y: 680))
    p.line(to: NSPoint(x: 584, y: 820)); p.line(to: NSPoint(x: 300, y: 820)); p.close()
    NSColor(white: 0.97, alpha: 1).setFill(); p.fill()
    let fold = NSBezierPath()
    fold.move(to: NSPoint(x: 584, y: 820)); fold.line(to: NSPoint(x: 584, y: 680)); fold.line(to: NSPoint(x: 724, y: 680)); fold.close()
    NSColor(white: 0.80, alpha: 1).setFill(); fold.fill()
    // text lines
    NSColor(white: 0.72, alpha: 1).setFill()
    for (i, w) in [220, 300, 260, 300].enumerated() {
        NSBezierPath(roundedRect: NSRect(x: 360, y: 700 - CGFloat(i) * 62, width: CGFloat(w), height: 26), xRadius: 13, yRadius: 13).fill()
    }
    // accent "link" line
    let coral = NSColor(red: 1.0, green: 0.45, blue: 0.36, alpha: 1)
    coral.setFill()
    NSBezierPath(roundedRect: NSRect(x: 360, y: 390, width: 200, height: 30), xRadius: 15, yRadius: 15).fill()
    NSBezierPath(roundedRect: NSRect(x: 360, y: 360, width: 200, height: 8), xRadius: 4, yRadius: 4).fill()
    NSColor(white: 0.72, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 360, y: 300, width: 300, height: 26), xRadius: 13, yRadius: 13).fill()
    img.unlockFocus()
    if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

// MARK: - Main

let args = CommandLine.arguments
if args.count >= 3, args[1] == "--icon" { renderIcon(to: args[2]); exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
