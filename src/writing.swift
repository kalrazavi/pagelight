// Copyright (c) 2026 Ali Razavi. All rights reserved. Owned and controlled solely by Ali Razavi: no licence check, no remote control, no backdoor. Terms: see the LICENSE file.
// Writing on PDFs: typed text and X marks. Each one is a standard PDF annotation, so other PDF apps show it too.
import AppKit
import PDFKit

// MARK: - Mark (one piece of typed text, or one X)

@objc(PagelightMark)
final class Mark: PDFAnnotation {
    // Everything lives in annotation keys (no stored properties), so it survives copying, saving and reopening.
    static let kindKey = PDFAnnotationKey(rawValue: "/PLKind")
    static let sizeKey = PDFAnnotationKey(rawValue: "/PLSize")
    static let angleKey = PDFAnnotationKey(rawValue: "/PLAngle")

    var kind: String? { (value(forAnnotationKey: Self.kindKey) as? String)?.replacingOccurrences(of: "/", with: "") }
    var isOurs: Bool { kind != nil }
    var isCheck: Bool { kind == "check" }
    var size: CGFloat { CGFloat((value(forAnnotationKey: Self.sizeKey) as? NSNumber)?.doubleValue ?? 11) }
    /// Rotation of the page when the text was placed, so it reads upright on rotated scans.
    var angle: Int { (value(forAnnotationKey: Self.angleKey) as? NSNumber)?.intValue ?? 0 }

    static func make(kind: String, text: String, size: CGFloat, angle: Int, bounds: NSRect) -> Mark {
        let m = Mark(bounds: bounds, forType: .freeText, withProperties: nil)
        m.setValue(kind, forAnnotationKey: kindKey)
        m.setValue(NSNumber(value: angle), forAnnotationKey: angleKey)
        m.color = .clear
        m.fontColor = .black
        m.shouldPrint = true
        m.shouldDisplay = true
        m.apply(text: text, size: size, bounds: bounds)
        return m
    }

    func apply(text: String, size: CGFloat, bounds b: NSRect) {
        setValue(NSNumber(value: Double(size)), forAnnotationKey: Self.sizeKey)
        font = Self.font(size)
        contents = text
        bounds = b
    }

    static func font(_ size: CGFloat) -> NSFont { NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size) }
    static let drawOpts: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    static func attributed(_ t: String, _ size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: t, attributes: [.font: font(size), .foregroundColor: NSColor.black])
    }
    static func measure(_ t: String, _ size: CGFloat, maxWidth: CGFloat) -> NSSize {
        let r = attributed(t.isEmpty ? " " : t, size).boundingRect(with: NSSize(width: maxWidth, height: 100_000), options: drawOpts)
        return NSSize(width: ceil(r.width) + 1, height: ceil(r.height))
    }

    // Directions on the page that look like "right" and "down" to the reader.
    static func axes(_ angle: Int) -> (right: CGVector, down: CGVector) {
        switch ((angle % 360) + 360) % 360 {
        case 90: return (CGVector(dx: 0, dy: 1), CGVector(dx: 1, dy: 0))
        case 180: return (CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1))
        case 270: return (CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0))
        default: return (CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1))
        }
    }
    static func rect(topLeft p: NSPoint, size s: NSSize, angle: Int) -> NSRect {
        let a = axes(angle)
        let q = NSPoint(x: p.x + a.right.dx * s.width + a.down.dx * s.height, y: p.y + a.right.dy * s.width + a.down.dy * s.height)
        return NSRect(x: min(p.x, q.x), y: min(p.y, q.y), width: abs(p.x - q.x), height: abs(p.y - q.y))
    }
    var topLeft: NSPoint {
        let b = bounds, a = Self.axes(angle)
        return NSPoint(x: a.right.dx + a.down.dx > 0 ? b.minX : b.maxX, y: a.right.dy + a.down.dy > 0 ? b.minY : b.maxY)
    }

    static let savingFlag = "pagelight.saving"
    static func saved(_ pdf: PDFDocument) -> Data? {
        Thread.current.threadDictionary[savingFlag] = true
        defer { Thread.current.threadDictionary.removeObject(forKey: savingFlag) }
        return pdf.dataRepresentation()
    }

    override func draw(with box: PDFDisplayBox, in ctx: CGContext) {
        guard isOurs else { super.draw(with: box, in: ctx); return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // On screen the page may be rotated or cropped; inside a saved file the mark is recorded in plain page coordinates.
        if Thread.current.threadDictionary[Self.savingFlag] == nil { page?.transform(ctx, for: box) }
        let p = topLeft, a = Self.axes(angle)
        ctx.concatenate(CGAffineTransform(a: a.right.dx, b: a.right.dy, c: -a.down.dx, d: -a.down.dy, tx: p.x, ty: p.y))
        let sideways = a.right.dx == 0
        let w = sideways ? bounds.height : bounds.width, h = sideways ? bounds.width : bounds.height
        if isCheck {
            let i = min(w, h) * 0.2
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
            ctx.setLineWidth(max(1, min(w, h) * 0.13)); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: i, y: -i)); ctx.addLine(to: CGPoint(x: w - i, y: -h + i))
            ctx.move(to: CGPoint(x: w - i, y: -i)); ctx.addLine(to: CGPoint(x: i, y: -h + i))
            ctx.strokePath()
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            Self.attributed(contents ?? "", size).draw(with: NSRect(x: 0, y: -h, width: w, height: h), options: Self.drawOpts)
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

// MARK: - Finding boxes and lines printed on the page

/// A small picture of the page around a click, used to centre an X in a printed tick box and to sit text on a printed line.
struct PagePatch {
    static let radius: CGFloat = 30, scale: CGFloat = 4
    let n = Int(radius * 2 * scale)
    var px: [UInt8]
    let origin: NSPoint

    init?(page: PDFPage, at p: NSPoint) {
        guard let ref = page.pageRef else { return nil }
        origin = NSPoint(x: p.x - Self.radius, y: p.y - Self.radius)
        px = [UInt8](repeating: 255, count: n * n)
        let n = self.n, origin = self.origin
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let c = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.scaleBy(x: Self.scale, y: Self.scale)
            c.translateBy(x: -origin.x, y: -origin.y)
            c.drawPDFPage(ref)
            return true
        }
        if !ok { return nil }
    }
    /// x to the right, y up, in patch pixels.
    func dark(_ x: Int, _ y: Int) -> Bool {
        guard x >= 0, y >= 0, x < n, y < n else { return false }
        return px[(n - 1 - y) * n + x] < 170
    }
    func printedBox() -> NSRect? {
        let c = n / 2, reach = Int(26 * Self.scale)
        func walk(_ dx: Int, _ dy: Int) -> Int? { (0..<reach).first { dark(c + dx * $0, c + dy * $0) } }
        guard let l = walk(-1, 0), let r = walk(1, 0), let d = walk(0, -1), let u = walk(0, 1) else { return nil }
        let w = CGFloat(l + r) / Self.scale, h = CGFloat(u + d) / Self.scale
        guard w >= 6, h >= 6, w <= 26, h <= 26, w / h > 0.7, w / h < 1.43 else { return nil }
        // All four sides must be straight lines, so letters such as "o" do not count.
        func solid(_ range: ClosedRange<Int>, _ f: (Int) -> Bool) -> Bool {
            let hits = range.filter(f).count
            return Double(hits) >= Double(range.count) * 0.85
        }
        let xs = (c - l)...(c + r), ys = (c - d)...(c + u)
        guard solid(xs, { dark($0, c + u) || dark($0, c + u + 1) }), solid(xs, { dark($0, c - d) || dark($0, c - d - 1) }),
              solid(ys, { dark(c - l, $0) || dark(c - l - 1, $0) }), solid(ys, { dark(c + r, $0) || dark(c + r + 1, $0) }) else { return nil }
        return NSRect(x: origin.x + CGFloat(c - l) / Self.scale, y: origin.y + CGFloat(c - d) / Self.scale, width: w, height: h)
    }
    /// Height on the page of a printed line just under the click.
    func lineBelow() -> CGFloat? {
        let c = n / 2, half = Int(9 * Self.scale)
        for k in 0..<Int(12 * Self.scale) where ((c - half)...(c + half)).allSatisfy({ dark($0, c - k) }) {
            return origin.y + CGFloat(c - k) / Self.scale
        }
        return nil
    }
}

// MARK: - PDF view you can write on

final class SelectionBox: NSView {
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: NSRect) {
        let p = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        NSColor.controlAccentColor.setStroke(); p.lineWidth = 1.5; p.stroke()
    }
}

final class EditorText: NSTextView {
    var onDone: (() -> Void)?
    private let ownUndo = UndoManager() // typing undo stays separate from the document's undo
    override var undoManager: UndoManager? { ownUndo }
    override func cancelOperation(_ s: Any?) { onDone?() }
    override func insertTab(_ s: Any?) { onDone?() }
}

final class WritingView: PDFView, NSTextViewDelegate {
    enum Tool { case none, text, check }
    var tool: Tool = .none { didSet { if tool != oldValue { commit(); select(nil); onToolChange?() } } }
    var onToolChange: (() -> Void)?
    weak var pdfDoc: PDFDoc?

    private(set) var selected: Mark?
    private let box = SelectionBox()
    private var editor: EditorText?
    private var editing: (mark: Mark?, page: PDFPage, topLeft: NSPoint, angle: Int)?
    private var drag: (mark: Mark, page: PDFPage, start: NSPoint, from: NSRect, moved: Bool)?
    private var swallowUp = false

    var fontSize: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "textSize"); return v >= 5 && v <= 72 ? CGFloat(v) : 11
    }()
    var hasPendingText: Bool {
        guard let editor, let e = editing else { return false }
        return editor.string != (e.mark?.contents ?? "")
    }

    func watch() {
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(viewMoved), name: .PDFViewScaleChanged, object: self)
        nc.addObserver(self, selector: #selector(viewMoved), name: .PDFViewDisplayModeChanged, object: self)
        // Real form fields are handled by PDFKit; these tell us that something was filled in.
        nc.addObserver(self, selector: #selector(formHit(_:)), name: .PDFViewAnnotationHit, object: self)
        nc.addObserver(self, selector: #selector(formTyped(_:)), name: NSText.didChangeNotification, object: nil)
    }
    @objc private func formHit(_ n: Notification) {
        guard let a = n.userInfo?["PDFAnnotationHit"] as? PDFAnnotation, a.type == "Widget",
              a.widgetFieldType == .button || a.widgetFieldType == .choice, !a.isReadOnly else { return }
        pdfDoc?.updateChangeCount(.changeDone)
    }
    @objc private func formTyped(_ n: Notification) {
        guard let v = n.object as? NSView, v !== editor, v.isDescendant(of: self) else { return }
        pdfDoc?.updateChangeCount(.changeDone)
    }
    @objc private func viewMoved() {
        commit()
        DispatchQueue.main.async { self.placeBox() }
    }
    override func layout() { super.layout(); placeBox() }

    // MARK: Selection

    func select(_ m: Mark?) { selected = m; placeBox() }
    private func placeBox() {
        guard let m = selected, let page = m.page, let dv = documentView else { box.removeFromSuperview(); return }
        box.frame = dv.convert(convert(m.bounds, from: page), from: self).insetBy(dx: -4, dy: -4)
        if box.superview !== dv { dv.addSubview(box) }
        box.needsDisplay = true
    }
    private func mark(at p: NSPoint, on page: PDFPage) -> Mark? {
        page.annotations.reversed().compactMap { $0 as? Mark }.first { $0.isOurs && $0.bounds.insetBy(dx: -3, dy: -3).contains(p) }
    }

    // MARK: Changes (all undoable)

    private func refresh(_ page: PDFPage) { annotationsChanged(on: page); needsDisplay = true; placeBox() }
    private var undo: UndoManager? { pdfDoc?.undoManager }

    func add(_ m: Mark, to page: PDFPage) {
        page.addAnnotation(m)
        undo?.registerUndo(withTarget: self) { $0.remove(m, from: page) }
        undo?.setActionName(m.isCheck ? "Mark" : "Text")
        refresh(page)
    }
    func remove(_ m: Mark, from page: PDFPage) {
        if selected === m { select(nil) }
        page.removeAnnotation(m)
        undo?.registerUndo(withTarget: self) { $0.add(m, to: page) }
        undo?.setActionName(m.isCheck ? "Mark" : "Text")
        refresh(page)
    }
    private func change(_ m: Mark, text: String, size: CGFloat, bounds: NSRect, was: NSRect? = nil) {
        guard let page = m.page else { return }
        let old = (m.contents ?? "", m.size, was ?? m.bounds)
        m.apply(text: text, size: size, bounds: bounds)
        undo?.registerUndo(withTarget: self) { $0.change(m, text: old.0, size: old.1, bounds: old.2) }
        undo?.setActionName("Change")
        refresh(page)
    }

    // MARK: Mouse

    override func mouseDown(with e: NSEvent) {
        let v = convert(e.locationInWindow, from: nil)
        if editor != nil { commit() }
        swallowUp = false
        guard let page = page(for: v, nearest: false) else { select(nil); super.mouseDown(with: e); return }
        let p = convert(v, to: page)
        if let m = mark(at: p, on: page) {
            swallowUp = true
            if tool == .check && m.isCheck { remove(m, from: page); return }
            window?.makeFirstResponder(self)
            select(m)
            if e.clickCount == 2 && !m.isCheck { edit(m, page); return }
            drag = (m, page, p, m.bounds, false)
            return
        }
        select(nil)
        // Real form fields keep working, whichever tool is on.
        if tool == .none || page.annotation(at: p)?.type == "Widget" { super.mouseDown(with: e); return }
        swallowUp = true
        guard pdfDoc?.pdf?.isLocked == false else { NSSound.beep(); return }
        tool == .check ? placeCheck(p, page) : placeText(v, p, page)
    }
    override func mouseDragged(with e: NSEvent) {
        guard swallowUp else { super.mouseDragged(with: e); return }
        guard var d = drag else { return }
        let p = convert(convert(e.locationInWindow, from: nil), to: d.page)
        if !d.moved && hypot(p.x - d.start.x, p.y - d.start.y) * scaleFactor < 3 { return }
        d.moved = true; drag = d
        d.mark.bounds = d.from.offsetBy(dx: p.x - d.start.x, dy: p.y - d.start.y)
        refresh(d.page)
    }
    override func mouseUp(with e: NSEvent) {
        guard swallowUp else { super.mouseUp(with: e); return }
        swallowUp = false
        guard let d = drag else { return }
        drag = nil
        if d.moved { change(d.mark, text: d.mark.contents ?? "", size: d.mark.size, bounds: d.mark.bounds, was: d.from) }
        else if tool == .text && !d.mark.isCheck { edit(d.mark, d.page) }
    }
    override func setCursorFor(_ area: PDFAreaOfInterest) {
        switch tool {
        case .none: super.setCursorFor(area)
        case .text: NSCursor.iBeam.set()
        case .check: NSCursor.crosshair.set()
        }
    }

    // MARK: Keys

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53, tool != .none || selected != nil { tool = .none; select(nil); return }
        if let m = selected, let page = m.page {
            let step: CGFloat = e.modifierFlags.contains(.shift) ? 10 : 1
            let a = Mark.axes(m.angle)
            func nudge(_ d: CGVector, _ s: CGFloat) {
                change(m, text: m.contents ?? "", size: m.size, bounds: m.bounds.offsetBy(dx: d.dx * s, dy: d.dy * s))
            }
            switch e.keyCode {
            case 51, 117: remove(m, from: page); return
            case 123: nudge(a.right, -step); return
            case 124: nudge(a.right, step); return
            case 125: nudge(a.down, step); return
            case 126: nudge(a.down, -step); return
            case 36, 76: if !m.isCheck { edit(m, page); return }
            default: break
            }
        }
        super.keyDown(with: e)
    }

    // MARK: Placing

    private func placeCheck(_ p: NSPoint, _ page: PDFPage) {
        var r = NSRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
        if let b = PagePatch(page: page, at: p)?.printedBox() {
            let s = min(b.width, b.height)
            r = NSRect(x: b.midX - s / 2, y: b.midY - s / 2, width: s, height: s)
        }
        add(Mark.make(kind: "check", text: "X", size: 11, angle: page.rotation, bounds: r), to: page)
    }
    private func placeText(_ v: NSPoint, _ p: NSPoint, _ page: PDFPage) {
        let a = Mark.axes(page.rotation), f = Mark.font(fontSize)
        let h = Mark.measure("X", fontSize, maxWidth: 1000).height
        var top = NSPoint(x: p.x - a.down.dx * h / 2, y: p.y - a.down.dy * h / 2)
        if page.rotation == 0, let line = PagePatch(page: page, at: p)?.lineBelow() { top.y = line + 2.5 + f.ascender }
        openEditor(mark: nil, page: page, topLeft: top, angle: page.rotation, text: "")
    }

    // MARK: Typing

    func edit(_ m: Mark, _ page: PDFPage) {
        // Text typed at another page rotation would be edited sideways; keep it simple and only edit upright text.
        guard m.angle == page.rotation else { NSSound.beep(); return }
        select(nil)
        fontSize = m.size
        m.shouldDisplay = false
        refresh(page)
        openEditor(mark: m, page: page, topLeft: m.topLeft, angle: m.angle, text: m.contents ?? "")
    }
    private func openEditor(mark: Mark?, page: PDFPage, topLeft: NSPoint, angle: Int, text: String) {
        guard let dv = documentView else { return }
        let t = EditorText(frame: .zero)
        t.delegate = self
        t.onDone = { [weak self] in self?.commit(); self?.window?.makeFirstResponder(self) }
        t.isRichText = false; t.allowsUndo = true
        t.textContainerInset = .zero
        t.textContainer?.lineFragmentPadding = 0
        t.textContainer?.widthTracksTextView = false
        t.isHorizontallyResizable = false; t.isVerticallyResizable = false
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false
        t.isAutomaticSpellingCorrectionEnabled = false; t.isAutomaticTextReplacementEnabled = false
        t.isContinuousSpellCheckingEnabled = false
        t.appearance = NSAppearance(named: .aqua)
        t.backgroundColor = NSColor(red: 0.90, green: 0.95, blue: 1, alpha: 0.85)
        t.textColor = .black; t.insertionPointColor = .black
        t.setAccessibilityLabel("Text on page")
        t.string = text
        editor = t
        editing = (mark, page, topLeft, angle)
        dv.addSubview(t)
        fitEditor()
        window?.makeFirstResponder(t)
        t.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
    }
    private func maxWidth() -> CGFloat {
        guard let e = editing else { return 100 }
        let pageRight = convert(e.page.bounds(for: displayBox), from: e.page).maxX
        let x = convert(e.topLeft, from: e.page).x
        let perPoint = convert(NSRect(x: 0, y: 0, width: 100, height: 100), from: e.page).width / 100
        return max(40, (pageRight - x) / perPoint - 14)
    }
    /// Keeps the typing box exactly over the place where the text will be drawn.
    private func fitEditor() {
        guard let t = editor, let e = editing, let dv = documentView else { return }
        let maxW = maxWidth()
        // PDFKit may already magnify this view, so measure its real scale instead of using scaleFactor.
        let s = dv.convert(convert(NSRect(x: 0, y: 0, width: 100, height: 100), from: e.page), from: self).width / 100
        t.font = Mark.font(fontSize * s)
        let m = Mark.measure(t.string, fontSize, maxWidth: maxW)
        let r = Mark.rect(topLeft: e.topLeft, size: NSSize(width: min(maxW, max(m.width, 12)) + 3, height: m.height), angle: e.angle)
        t.textContainer?.containerSize = NSSize(width: (maxW + 1) * s, height: .greatestFiniteMagnitude)
        var f = dv.convert(convert(r, from: e.page), from: self)
        // A last empty line is not measured; leave room for it.
        if t.string.hasSuffix("\n") { let x = Mark.font(fontSize * s).boundingRectForFont.height; f.size.height += x; if !dv.isFlipped { f.origin.y -= x } }
        t.frame = f
        t.needsDisplay = true
    }
    func textDidChange(_ n: Notification) {
        fitEditor()
        window?.isDocumentEdited = hasPendingText || (pdfDoc?.isDocumentEdited ?? false)
    }

    /// Puts the typed text on the page.
    func commit() {
        guard let t = editor, let e = editing else { return }
        let maxW = maxWidth(), text = t.string
        editor = nil; editing = nil
        let hadFocus = window?.firstResponder === t
        t.removeFromSuperview()
        if hadFocus { window?.makeFirstResponder(self) }
        let blank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let r = Mark.rect(topLeft: e.topLeft, size: Mark.measure(text, fontSize, maxWidth: maxW), angle: e.angle)
        if let m = e.mark {
            m.shouldDisplay = true
            if blank { remove(m, from: e.page) }
            else if text != m.contents || fontSize != m.size { change(m, text: text, size: fontSize, bounds: r) }
            else { refresh(e.page) }
        } else if !blank {
            add(Mark.make(kind: "text", text: text, size: fontSize, angle: e.angle, bounds: r), to: e.page)
        }
    }

    func resizeText(by d: CGFloat) {
        let m = selected
        if editor == nil, let m, m.isCheck {
            let k = max(5, m.bounds.width + d)
            change(m, text: "X", size: m.size, bounds: NSRect(x: m.bounds.midX - k / 2, y: m.bounds.midY - k / 2, width: k, height: k)); return
        }
        let before = editor == nil ? (m?.size ?? fontSize) : fontSize
        fontSize = max(5, min(72, (editor == nil ? (m?.size ?? fontSize) : fontSize) + d))
        UserDefaults.standard.set(Double(fontSize), forKey: "textSize")
        // Grow upwards: the writing stays on its line.
        func lifted(_ p: NSPoint, _ angle: Int) -> NSPoint {
            let k = Mark.font(fontSize).ascender - Mark.font(before).ascender, a = Mark.axes(angle)
            return NSPoint(x: p.x - a.down.dx * k, y: p.y - a.down.dy * k)
        }
        if editor != nil, let e = editing { editing?.topLeft = lifted(e.topLeft, e.angle); fitEditor() }
        else if let m {
            let text = m.contents ?? "", k = fontSize / m.size
            let wide = Mark.axes(m.angle).right.dx == 0 ? m.bounds.height : m.bounds.width
            change(m, text: text, size: fontSize, bounds: Mark.rect(topLeft: lifted(m.topLeft, m.angle), size: Mark.measure(text, fontSize, maxWidth: wide * k + 2), angle: m.angle))
        }
    }
    func deleteSelected() { if let m = selected, let p = m.page { remove(m, from: p) } }
}

// MARK: - Final copy

/// Draws every page with its writing into a new PDF, so nothing can be edited afterwards.
/// (PDFKit's own burn-in option misplaces text and cuts the X marks, so it is not used.)
func flattened(_ pdf: PDFDocument) -> Data? {
    let out = NSMutableData()
    guard let consumer = CGDataConsumer(data: out as CFMutableData), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { return nil }
    for i in 0..<pdf.pageCount {
        guard let page = pdf.page(at: i) else { return nil }
        let b = page.bounds(for: .cropBox), turned = page.rotation % 180 != 0
        var media = CGRect(x: 0, y: 0, width: turned ? b.height : b.width, height: turned ? b.width : b.height)
        ctx.beginPage(mediaBox: &media)
        ctx.saveGState()
        page.draw(with: .cropBox, to: ctx)
        ctx.restoreGState()
        ctx.endPage()
    }
    ctx.closePDF()
    return out as Data
}
