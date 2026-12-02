import SwiftUI
import AppKit

/// The page: an NSTextView re-dressed in screenplay format as you type —
/// the Mac twin of the Duo's PageTextView. One sheet of paper on the desk,
/// always at the full 61-column measure; zoom brings it closer.
struct MacPageTextView: NSViewRepresentable {
    @Binding var text: String
    var zoom: CGFloat
    /// Writersblock: the lamp follows the line and the paper moves under the caret.
    var lamp: Bool = false
    /// The sheet's colour: a draft wears its paper on the whole page.
    var paper: NSColor = Tokens.paper
    var onZoomChanged: (CGFloat) -> Void
    var onScenesChanged: ([SceneMark]) -> Void = { _ in }
    var onCaretMoved: (Int) -> Void = { _ in }
    /// The caret's page and the page count, from the real cuts.
    var onPageChanged: (Int, Int) -> Void = { _, _ in }
    /// What esc does, when the window is in a posture esc can leave.
    var onEscape: (() -> Void)? = nil
    /// The companion's way to the page: lay a proposal, walk to a scene.
    var bridge: PageBridge? = nil

    /// Leaning into the paper: the whole sheet scales, its measures never change.
    static let zoomRange: ClosedRange<CGFloat> = 0.6...2.0

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator

        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        layout.delegate = coordinator
        coordinator.storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)

        let tv = PageNSTextView(frame: .zero, textContainer: container)
        tv.delegate = coordinator
        tv.zoom = zoom
        tv.paper = paper
        tv.isRichText = false
        tv.usesFontPanel = false
        tv.allowsUndo = true
        tv.isAutomaticDashSubstitutionEnabled = false   // "--" is the screenplay's dash
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = []
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.backgroundColor = Tokens.desk
        tv.insertionPointColor = Tokens.accent
        tv.selectedTextAttributes = [.backgroundColor: Tokens.revBluePaper]
        tv.textContainerInset = tv.sheetInset
        tv.onMagnify = { [weak coordinator] delta in
            guard let coordinator else { return }
            let z = coordinator.parent.zoom * (1 + delta)
            coordinator.parent.onZoomChanged(min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, z)))
        }
        tv.onInkKey = { [weak coordinator] keep in
            coordinator?.settleInk(at: nil, keep: keep) ?? false
        }
        tv.onInkMark = { [weak coordinator] location, keep in
            _ = coordinator?.settleInk(at: location, keep: keep)
        }
        tv.string = text
        coordinator.currentText = text
        bridge?.coordinator = coordinator

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = Tokens.desk
        scroll.documentView = tv

        coordinator.attach(textView: tv, scrollView: scroll)
        coordinator.applyGeometry()
        coordinator.restyle(force: true)
        coordinator.cutNow()
        if lamp { coordinator.setLamp(true) }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        bridge?.coordinator = coordinator
        guard let tv = coordinator.textView else { return }

        if coordinator.currentText != text {
            let caret = tv.selectedRange().location
            tv.string = text
            coordinator.currentText = text
            tv.setSelectedRange(NSRange(location: min(caret, (text as NSString).length), length: 0))
            coordinator.restyle(force: true)
            coordinator.cutNow()
        }
        if abs(tv.zoom - zoom) > 0.001 {
            coordinator.applyZoom(zoom)
        }
        if coordinator.lampOn != lamp {
            coordinator.setLamp(lamp)
        }
        if tv.paper != paper {
            tv.paper = paper
            tv.needsDisplay = true
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate, NSLayoutManagerDelegate {
        var parent: MacPageTextView
        let storage = NSTextStorage()
        private(set) weak var textView: PageNSTextView?
        private weak var scrollView: NSScrollView?
        private var observers: [NSObjectProtocol] = []
        private var lines: [FountainLine] = []
        /// The text as last exchanged with the binding — spares re-reading
        /// the whole storage on every update.
        var currentText = ""
        private var lastScenes: [SceneMark] = []
        /// What the keys changed since the last styling pass, in the new
        /// text's coordinates. More than one edit means: restyle everything.
        private var pendingEdit: (range: NSRange, delta: Int)?
        private var pendingEditCount = 0
        private var tracksEdits = true
        private(set) var lampOn = false
        /// The Cut: a pagination waiting for the keys to go quiet.
        private var cutWork: DispatchWorkItem?
        private var cutGeneration = 0
        private var lastPage = (0, 0)

        init(_ parent: MacPageTextView) {
            self.parent = parent
            super.init()
            storage.delegate = self
        }

        deinit {
            for o in observers { NotificationCenter.default.removeObserver(o) }
        }

        func attach(textView: PageNSTextView, scrollView: NSScrollView) {
            self.textView = textView
            self.scrollView = scrollView
            let clip = scrollView.contentView
            clip.postsFrameChangedNotifications = true
            observers.append(NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification, object: clip, queue: .main
            ) { [weak self] _ in
                self?.applyGeometry()
                self?.fitLampInsets()
            })
        }

        // MARK: Writersblock — the lamp follows the line

        /// Lines the lamp is not on wear this much added to their style tag.
        private static let dimOffset = 1000

        func setLamp(_ on: Bool) {
            guard let tv = textView, let scroll = scrollView else { return }
            lampOn = on
            if on { tv.wantsLayer = true }
            scroll.automaticallyAdjustsContentInsets = !on
            if !on { scroll.contentInsets = NSEdgeInsets() }
            fitLampInsets()
            restyle(force: true)
            rideCaret(animated: false)
        }

        /// Room above the first line and below the last, so every line can
        /// ride at the same height.
        private func fitLampInsets() {
            guard lampOn, let scroll = scrollView else { return }
            let height = scroll.contentView.bounds.height
            scroll.contentInsets = NSEdgeInsets(top: height * 0.45, left: 0, bottom: height * 0.55, right: 0)
        }

        private func isLit(_ line: FountainLine, caret: Int) -> Bool {
            !lampOn || (caret >= line.range.location && caret <= NSMaxRange(line.range))
        }

        /// The caret changed lines: dim the paragraph it left, light the one
        /// it reached — a lamp swiveling, 160ms, decelerating.
        private func moveLamp() {
            guard lampOn, let tv = textView, storage.length > 0,
                  let now = lineIndex(at: min(tv.selectedRange().location, storage.length)) else { return }
            var touched: [Int] = []
            storage.enumerateAttribute(Self.styleKey, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                guard let tag = value as? Int, tag < Self.dimOffset,
                      var index = lineIndex(at: range.location) else { return }
                while index < lines.count, lines[index].range.location < NSMaxRange(range) {
                    if index != now { touched.append(index) }
                    index += 1
                }
            }
            let nowRange = lines[now].range
            let nowDim = nowRange.length > 0
                && ((storage.attribute(Self.styleKey, at: nowRange.location, effectiveRange: nil) as? Int) ?? 0) >= Self.dimOffset
            guard !touched.isEmpty || nowDim else { return }

            let swivel = CATransition()
            swivel.type = .fade
            swivel.duration = 0.16
            swivel.timingFunction = CAMediaTimingFunction(name: .easeOut)
            tv.layer?.add(swivel, forKey: "CutTO.lamp")
            dress((touched + [now]).map { lines[$0] }, force: false)
        }

        /// Typewriter scroll: the caret's line rides at 45% of the visible
        /// height. The paper moves, not the eye.
        private func rideCaret(animated: Bool) {
            guard lampOn, let tv = textView, let scroll = scrollView,
                  let layout = tv.layoutManager else { return }
            let caret = min(tv.selectedRange().location, storage.length)
            var row = NSRect.zero
            if caret < storage.length {
                row = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: caret), effectiveRange: nil)
            } else {
                row = layout.extraLineFragmentRect
                if row.height == 0, layout.numberOfGlyphs > 0 {
                    row = layout.lineFragmentRect(forGlyphAt: layout.numberOfGlyphs - 1, effectiveRange: nil)
                }
            }
            let clip = scroll.contentView
            let target = row.midY + tv.textContainerOrigin.y - clip.bounds.height * 0.45
            guard abs(clip.bounds.origin.y - target) > 0.5 else { return }
            let origin = NSPoint(x: clip.bounds.origin.x, y: target)
            if animated {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.16
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    clip.animator().setBoundsOrigin(origin)
                }
            } else {
                clip.setBoundsOrigin(origin)
            }
            scroll.reflectScrolledClipView(clip)
        }

        // MARK: Blue ink — the table's proposals, waiting on the page

        /// LAY ON PAGE: the proposal goes in as a `[[room: …]]` note on a
        /// line of its own, one blank line either side — the blank lines
        /// already there are used, never added to. The caret rests on the
        /// blue ink, where ⌘↩ keeps it and ⌘⌫ flicks it.
        func lay(_ proposal: String) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let selection = tv.selectedRange()
            let start = min(selection.location, ns.length), end = min(NSMaxRange(selection), ns.length)
            var above = 0, below = 0
            while above < 2, start - above > 0, ns.character(at: start - above - 1) == 0x0A { above += 1 }
            while below < 2, end + below < ns.length, ns.character(at: end + below) == 0x0A { below += 1 }
            let prefix = start == 0 ? "" : String(repeating: "\n", count: 2 - above)
            let suffix = String(repeating: "\n", count: end == ns.length ? 1 : 2 - below)
            let note = RoomContext.note(for: proposal)
            tv.breakUndoCoalescing()      // laying is one act; keeping or flicking is another
            tv.insertText(prefix + note + suffix, replacementRange: selection)
            tv.breakUndoCoalescing()
            let caret = start + (prefix as NSString).length + (note as NSString).length
            tv.setSelectedRange(NSRange(location: caret, length: 0))
            tv.scrollRangeToVisible(NSRange(location: caret, length: 0))
            tv.window?.makeFirstResponder(tv)
        }

        /// KEEP dries the ink: the wrapper comes off and the words are
        /// script. FLICK lifts it: the line is gone. Nothing else in the
        /// file moves. False when the line is not blue ink.
        func settleInk(at location: Int?, keep: Bool) -> Bool {
            guard let tv = textView, !tv.hasMarkedText() else { return false }
            let ns = tv.string as NSString
            let at = min(location ?? tv.selectedRange().location, ns.length)
            let whole = ns.lineRange(for: NSRange(location: at, length: 0))
            var words = whole
            if words.length > 0, ns.character(at: NSMaxRange(words) - 1) == 0x0A { words.length -= 1 }
            guard let kept = RoomContext.kept(ns.substring(with: words)) else { return false }
            tv.breakUndoCoalescing()
            defer { tv.breakUndoCoalescing() }
            if keep {
                tv.insertText(kept, replacementRange: words)
                tv.setSelectedRange(NSRange(location: words.location + (kept as NSString).length, length: 0))
            } else {
                tv.insertText("", replacementRange: whole)
                tv.setSelectedRange(NSRange(location: whole.location, length: 0))
            }
            return true
        }

        /// The Scenes tab: the caret goes to the scene and the page follows.
        func go(to range: NSRange) {
            guard let tv = textView else { return }
            let location = min(range.location, storage.length)
            tv.setSelectedRange(NSRange(location: location, length: 0))
            tv.scrollRangeToVisible(NSRange(location: location, length: min(range.length, storage.length - location)))
            tv.window?.makeFirstResponder(tv)
        }

        func focus() {
            guard let tv = textView else { return }
            tv.window?.makeFirstResponder(tv)
        }

        // MARK: The Cut — where the printed page ends, the paper ends

        /// A line that opens a page is set lower, leaving room for the foot
        /// of one sheet, the desk, and the head of the next. The text storage
        /// is never touched: the cut is laid out and drawn, not typed.
        func layoutManager(_ layoutManager: NSLayoutManager,
                           shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                           lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                           baselineOffset: UnsafeMutablePointer<CGFloat>,
                           in textContainer: NSTextContainer,
                           forGlyphRange glyphRange: NSRange) -> Bool {
            guard let tv = textView, !tv.cuts.isEmpty else { return false }
            let range = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            guard let cut = tv.cut(in: range) else { return false }
            let gap = tv.gap(for: cut)
            lineFragmentRect.pointee.origin.y += gap
            lineFragmentUsedRect.pointee.origin.y += gap
            return true
        }

        /// The screen wraps where print wraps: at a space, never at a hyphen.
        func layoutManager(_ layoutManager: NSLayoutManager,
                           shouldBreakLineByWordBeforeCharacterAt charIndex: Int) -> Bool {
            guard charIndex > 0, charIndex <= storage.length else { return true }
            return (storage.string as NSString).character(at: charIndex - 1) == 0x20
        }

        /// The keys moved the text: every cut below the edit moves with it,
        /// so the page holds still until the pagination catches up.
        private func carryCuts(edited: NSRange, delta: Int) {
            guard let tv = textView, !tv.cuts.isEmpty else { return }
            let oldEnd = edited.location + edited.length - delta
            for index in tv.cuts.indices {
                let location = tv.cuts[index].location
                if location >= oldEnd {
                    tv.cuts[index].location = location + delta
                } else if location > edited.location {
                    tv.cuts[index].location = NSMaxRange(edited)
                }
            }
        }

        /// The cut waits: repaginate about 300ms after the keys go quiet,
        /// off the main thread, and never on the keystroke itself.
        private func cutSoon() {
            cutWork?.cancel()
            cutGeneration += 1
            let generation = cutGeneration
            let work = DispatchWorkItem { [weak self] in
                guard let self, generation == self.cutGeneration else { return }
                let snapshot = self.currentText
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    let document = Paginator.paginate(snapshot)
                    let cuts = Paginator.cuts(in: document), fill = Paginator.lastFill(in: document)
                    DispatchQueue.main.async {
                        guard let self, generation == self.cutGeneration else { return }
                        self.apply(cuts, lastFill: fill)
                    }
                }
            }
            cutWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }

        /// A script arriving whole is cut at once.
        func cutNow() {
            cutWork?.cancel()
            cutGeneration += 1
            let document = Paginator.paginate(currentText)
            apply(Paginator.cuts(in: document), lastFill: Paginator.lastFill(in: document))
        }

        private func apply(_ cuts: [PageCut], lastFill: Int) {
            guard let tv = textView, let layout = tv.layoutManager else { return }
            if tv.lastFill != lastFill {
                // The last sheet is full height, like every other sheet.
                tv.lastFill = lastFill
                tv.textContainerInset = tv.sheetInset
                tv.needsDisplay = true
            }
            let old = tv.cuts
            if old != cuts {
                tv.cuts = cuts
                // Only the lines whose cut came, went or changed are laid out again.
                let length = storage.length
                let stale = Set(old.filter { !cuts.contains($0) }.map(\.location))
                    .union(cuts.filter { !old.contains($0) }.map(\.location))
                for location in stale where location < length {
                    layout.invalidateLayout(forCharacterRange: NSRange(location: location, length: 1),
                                            actualCharacterRange: nil)
                }
                tv.needsDisplay = true
                rideCaret(animated: true)
            }
            reportPage()
        }

        private func reportPage() {
            guard let tv = textView else { return }
            let page = (tv.page(at: tv.selectedRange().location), tv.cuts.count + 1)
            guard page != lastPage else { return }
            lastPage = page
            parent.onPageChanged(page.0, page.1)
        }

        // MARK: Geometry — the sheet keeps its measure; the desk takes the rest

        func applyGeometry() {
            guard let tv = textView, let scroll = scrollView, let container = tv.textContainer else { return }
            let clip = scroll.contentView.bounds.size
            container.size = NSSize(width: CGFloat(Paginator.measure) * tv.cell + 1,
                                    height: CGFloat.greatestFiniteMagnitude)
            tv.textContainerInset = tv.sheetInset
            let width = max(clip.width, tv.paperWidth + 2 * PageNSTextView.gutter)
            let minHeight = max(clip.height, tv.sheetHeight + 2 * PageNSTextView.deskGap)
            tv.minSize = NSSize(width: width, height: minHeight)
            if abs(tv.frame.width - width) > 0.5 || tv.frame.height < minHeight {
                tv.setFrameSize(NSSize(width: width, height: max(tv.frame.height, minHeight)))
            }
            tv.invalidateTextContainerOrigin()
            tv.sizeToFit()
            tv.needsDisplay = true
        }

        /// Zoom restyles at a new size and keeps the line at the top of the
        /// window where it was.
        func applyZoom(_ zoom: CGFloat) {
            guard let tv = textView, let layout = tv.layoutManager, let container = tv.textContainer else { return }
            var anchor: (glyph: Int, offset: CGFloat, old: CGFloat)?
            if layout.numberOfGlyphs > 0 {
                let y = max(0, tv.visibleRect.minY - tv.textContainerOrigin.y)
                let glyph = layout.glyphIndex(for: NSPoint(x: 0, y: y), in: container)
                let top = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                anchor = (glyph, tv.visibleRect.minY - (top + tv.textContainerOrigin.y), tv.zoom)
            }
            tv.zoom = zoom
            restyle(force: true)
            applyGeometry()
            if let anchor, layout.numberOfGlyphs > anchor.glyph {
                layout.ensureLayout(forGlyphRange: NSRange(location: 0, length: anchor.glyph + 1))
                let top = layout.lineFragmentRect(forGlyphAt: anchor.glyph, effectiveRange: nil).minY
                let y = top + tv.textContainerOrigin.y + anchor.offset * (zoom / anchor.old)
                tv.scroll(NSPoint(x: tv.visibleRect.minX, y: max(0, y)))
            }
        }

        // MARK: NSTextViewDelegate

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                         range editedRange: NSRange, changeInLength delta: Int) {
            guard tracksEdits, editedMask.contains(.editedCharacters) else { return }
            carryCuts(edited: editedRange, delta: delta)
            pendingEdit = (editedRange, delta)
            pendingEditCount += 1
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            enforceCapitals(tv)
            currentText = tv.string
            parent.text = currentText
            let edit = pendingEditCount == 1 ? pendingEdit : nil
            if !(edit.map { restyle(around: $0.range, delta: $0.delta) } ?? false) {
                restyle(force: false)
            }
            moveLamp()
            rideCaret(animated: true)
            cutSoon()
        }

        /// The editor finishes the capitals — the shared rule: sluglines,
        /// forced cues and transitions arrive uppercase as typed, the whole
        /// caret line, the caret where it was. Real capitals in the file.
        private func enforceCapitals(_ tv: NSTextView) {
            guard !tv.hasMarkedText() else { return }
            let ns = storage.string as NSString
            guard ns.length > 0 else { return }
            let selection = tv.selectedRange()
            let anchor = min(selection.location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: anchor, length: 0))
            guard let upper = FountainCapitals.finished(ns.substring(with: lineRange)),
                  (upper as NSString).length == lineRange.length else { return }
            tracksEdits = false       // same line, same length: the pending edit already covers it
            storage.replaceCharacters(in: lineRange, with: upper)
            tracksEdits = true
            tv.setSelectedRange(selection)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateTypingAttributes()
            moveLamp()
            rideCaret(animated: true)
            if let tv = textView { parent.onCaretMoved(tv.selectedRange().location) }
            reportPage()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertTab(_:)) {
                cycleElement(forward: true)
                return true
            }
            if selector == #selector(NSResponder.insertBacktab(_:)) {
                cycleElement(forward: false)
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)), let escape = parent.onEscape {
                escape()                  // Writersblock → Full → the desk
                return true
            }
            return false
        }

        // MARK: Styling

        private static let styleKey = NSAttributedString.Key("CutTO.style")

        /// The parser's verdict, plus one kindness for the writer at the keys:
        /// a cue forced with "@" reads as a cue while its dialogue is still
        /// unwritten. The file and the printed page are unaffected.
        static func editorLines(_ text: String) -> [FountainLine] {
            var lines = FountainParser.parse(text)
            applyEditorKindness(&lines)
            return lines
        }

        private static func applyEditorKindness(_ lines: inout [FountainLine]) {
            for i in lines.indices where lines[i].element == .action {
                let trimmed = lines[i].text.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("@") else { continue }
                let prevBlank = i == 0 || lines[i - 1].element == .blank
                if prevBlank {
                    lines[i] = FountainLine(element: .character, text: lines[i].text, range: lines[i].range)
                }
            }
        }

        private static func isRoomNote(_ line: FountainLine) -> Bool {
            line.element == .note
                && line.text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("[[room:")
        }

        private static let speech: Set<FountainElement> = [.character, .parenthetical, .dialogue]

        /// A keystroke restyles its own neighbourhood and nothing else.
        /// A Fountain line's element is settled by the lines between the
        /// blank lines around it (and whether the speech before a blank is
        /// still open), so the edit is re-read from the blank line above it
        /// to a blank line below where the old reading and the new agree.
        /// Returns false when there is no such neighbourhood — the title
        /// page, a document with no blank lines — and everything is restyled.
        private func restyle(around edit: NSRange, delta: Int) -> Bool {
            guard !lines.isEmpty else { return false }
            let ns = currentText as NSString
            let oldEditEnd = edit.location + edit.length - delta
            guard let first = lineIndex(at: edit.location),
                  let last = lineIndex(at: max(edit.location, oldEditEnd)) else { return false }

            // Up: a blank line wholly above the edit, with no speech left open before it.
            var start = first - 1
            var found = false
            while start >= 0 {
                if lines[start].element == .blank, NSMaxRange(lines[start].range) < edit.location {
                    var before = start - 1
                    while before >= 0, lines[before].element == .blank { before -= 1 }
                    if before < 0 || !Self.speech.contains(lines[before].element) {
                        found = true
                        break
                    }
                }
                start -= 1
            }
            guard found, start >= 0 else { return false }
            let startLocation = lines[start].range.location

            // Down: the next blank line wholly below the edit; further if the
            // speech state there no longer matches what the lines after it assumed.
            var end = last + 1
            var parsed: [FountainLine] = []
            while true {
                while end < lines.count,
                      !(lines[end].element == .blank && lines[end].range.location > oldEditEnd) { end += 1 }
                let reachesEnd = end >= lines.count
                let regionEnd = reachesEnd ? ns.length : NSMaxRange(lines[end].range) + delta
                guard regionEnd >= startLocation, regionEnd <= ns.length else { return false }
                let region = NSRange(location: startLocation, length: regionEnd - startLocation)
                parsed = FountainParser.parse(ns.substring(with: region))
                if reachesEnd { break }

                var oldLast = end
                while oldLast > start, lines[oldLast].element == .blank { oldLast -= 1 }
                let oldOpen = oldLast > start && Self.speech.contains(lines[oldLast].element)
                let newOpen = parsed.last(where: { $0.element != .blank }).map { Self.speech.contains($0.element) } ?? false
                if oldOpen == newOpen { break }
                end += 1
            }

            var fresh = parsed.map {
                FountainLine(element: $0.element, text: $0.text,
                             range: NSRange(location: $0.range.location + startLocation, length: $0.range.length))
            }
            Self.applyEditorKindness(&fresh)
            let tail = end + 1 < lines.count ? lines[(end + 1)...].map {
                FountainLine(element: $0.element, text: $0.text,
                             range: NSRange(location: $0.range.location + delta, length: $0.range.length))
            } : []
            lines = Array(lines[..<start]) + fresh + tail
            dress(fresh, force: false)
            return true
        }

        private func lineIndex(at location: Int) -> Int? {
            var low = 0, high = lines.count - 1
            while low <= high {
                let mid = (low + high) / 2
                let r = lines[mid].range
                if location < r.location { high = mid - 1 }
                else if location > NSMaxRange(r) { low = mid + 1 }
                else { return mid }
            }
            return nil
        }

        /// Dress every line as its element. Lines already wearing the right
        /// style are left alone.
        func restyle(force: Bool) {
            lines = Self.editorLines(currentText)
            dress(lines, force: force)
        }

        private func dress(_ lines: [FountainLine], force: Bool) {
            guard let tv = textView else { return }
            pendingEdit = nil
            pendingEditCount = 0
            let zoom = tv.zoom
            let fullLength = storage.length
            let caret = min(tv.selectedRange().location, fullLength)
            var cache: [Int: [NSAttributedString.Key: Any]] = [:]

            storage.beginEditing()
            for line in lines {
                // The line's newline belongs to it: an empty line's caret
                // stands where its own element says, not its neighbour's.
                var range = line.range
                if NSMaxRange(range) < fullLength { range.length += 1 }
                guard range.length > 0, NSMaxRange(range) <= fullLength else { continue }

                let room = Self.isRoomNote(line)
                let dim = !isLit(line, caret: caret)
                let tag = Self.tag(line.element, room: room) + (dim ? Self.dimOffset : 0)
                if !force, line.element != .titlePage {
                    var effective = NSRange()
                    let applied = storage.attribute(Self.styleKey, at: range.location,
                                                    longestEffectiveRange: &effective, in: range) as? Int
                    if applied == tag, NSMaxRange(effective) >= NSMaxRange(range) { continue }
                }
                if cache[tag] == nil {
                    cache[tag] = Self.attributes(for: line.element, room: room, zoom: zoom, dim: dim)
                }
                storage.setAttributes(cache[tag], range: range)
                if line.element == .titlePage { whisperKey(of: line) }
            }
            storage.endEditing()
            updateTypingAttributes()

            let ink = self.lines.filter(Self.isRoomNote).map(\.range)
            if ink != tv.ink {
                tv.ink = ink
                tv.needsDisplay = true
            }
            let scenes = FountainParser.scenes(from: self.lines)
            if !scenes.isEmpty || !tv.scenes.isEmpty {
                // The numbers ride the margins; they move when the lines do.
                tv.scenes = scenes
                tv.needsDisplay = true
            }
            if scenes.count != lastScenes.count
                || zip(scenes, lastScenes).contains(where: { $0.title != $1.title || $0.range != $1.range }) {
                lastScenes = scenes
                parent.onScenesChanged(scenes)
            }
        }

        /// Title-page keys whisper: "Title:" in ink-soft, its value in ink.
        private func whisperKey(of line: FountainLine) {
            guard !line.text.hasPrefix("\t"), !line.text.hasPrefix("   "),
                  let colon = line.text.firstIndex(of: ":") else { return }
            let length = line.text[...colon].utf16.count
            storage.addAttributes(
                [.foregroundColor: Tokens.inkSoft, .strokeColor: Tokens.inkSoft],
                range: NSRange(location: line.range.location, length: length)
            )
        }

        private func line(at location: Int) -> FountainLine? {
            lineIndex(at: location).map { lines[$0] }
        }

        private func updateTypingAttributes() {
            guard let tv = textView else { return }
            let current = line(at: tv.selectedRange().location)
            tv.typingAttributes = Self.attributes(
                for: current?.element ?? .action,
                room: current.map(Self.isRoomNote) ?? false,
                zoom: tv.zoom
            )
        }

        private static func tag(_ element: FountainElement, room: Bool) -> Int {
            let base: Int
            switch element {
            case .titlePage: base = 1
            case .sceneHeading: base = 2
            case .action: base = 3
            case .character: base = 4
            case .parenthetical: base = 5
            case .dialogue: base = 6
            case .transition: base = 7
            case .note: base = 8
            case .blank: base = 3          // blank paper is action paper
            }
            return room ? 100 : base
        }

        /// Screen formatting at print measure, in Courier cells from the left
        /// margin: character +22, parenthetical +16 (25 wide), dialogue +10
        /// (35 wide), transitions flush right. The skeleton is bold; prose
        /// gets a hair of stroke so Courier Prime reads like ink, not wire.
        static func attributes(for element: FountainElement, room: Bool, zoom: CGFloat,
                               dim: Bool = false) -> [NSAttributedString.Key: Any] {
            let size = Tokens.scriptSize * zoom
            let cell = size * 0.6
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = Tokens.lineSpacing * zoom
            var font = Tokens.script(size)
            var color = Tokens.ink
            var inked = false

            func column(_ indent: CGFloat, width: CGFloat? = nil) {
                paragraph.firstLineHeadIndent = cell * indent
                paragraph.headIndent = cell * indent
                if let width { paragraph.tailIndent = cell * (indent + width) + 1 }
            }

            switch element {
            case .sceneHeading:
                font = Tokens.scriptBold(size)
                paragraph.paragraphSpacingBefore = 2 * zoom
            case .character:
                font = Tokens.scriptBold(size)
                column(22)
            case .parenthetical:
                column(16, width: 25)
                inked = true
            case .dialogue:
                column(10, width: 35)
                inked = true
            case .transition:
                paragraph.alignment = .right
                inked = true
            case .titlePage:
                inked = true              // the value; its key is whispered after
            case .note:
                font = Tokens.script(size - 2)
                color = Tokens.inkSoft
            case .action, .blank:
                inked = true
            }
            if room {
                // The Room's proposal — blue revision ink, full script size, until it dries.
                color = Tokens.accent
                font = Tokens.script(size)
            }

            // Away from the lamp every line falls to ink-soft. The lamp only
            // ever dims; it never brightens the page.
            if dim { color = Tokens.inkSoft }

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph,
                styleKey: tag(element, room: room) + (dim ? dimOffset : 0)
            ]
            if inked {
                attrs[.strokeWidth] = -1.8
                attrs[.strokeColor] = color
            }
            return attrs
        }

        // MARK: Tab — the caret line changes element

        /// Under a cue, Tab trades dialogue for a parenthetical and back.
        /// Anywhere else it walks the line through action → character →
        /// scene heading → transition using Fountain's own forcing marks
        /// (@ . >), so the words and their case are never touched and the
        /// file stays plain Fountain. Shift-Tab walks back.
        private func cycleElement(forward: Bool) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            let caret = min(tv.selectedRange().location, ns.length)
            var range = ns.lineRange(for: NSRange(location: caret, length: 0))
            if range.length > 0, ns.character(at: NSMaxRange(range) - 1) == 0x0A { range.length -= 1 }
            let trimmed = ns.substring(with: range).trimmingCharacters(in: .whitespaces)
            let current = line(at: range.location)?.element ?? .blank
            let fromEnd = NSMaxRange(range) - caret

            func element(ifLineIs candidate: String) -> FountainElement {
                let text = ns.replacingCharacters(in: range, with: candidate)
                let parsed = Self.editorLines(text)
                return parsed.first(where: { $0.range.location == range.location })?.element ?? .blank
            }
            func replace(with newLine: String, caretFromEnd: Int) {
                let length = (newLine as NSString).length
                tv.insertText(newLine, replacementRange: range)
                let offset = max(0, length - max(0, caretFromEnd))
                tv.setSelectedRange(NSRange(location: range.location + offset, length: 0))
            }

            // An empty line under a cue opens a parenthetical.
            if trimmed.isEmpty, element(ifLineIs: "()") == .parenthetical {
                replace(with: "()", caretFromEnd: 1)
                return
            }
            if current == .dialogue {
                let wrapped = "(" + trimmed + ")"
                if element(ifLineIs: wrapped) == .parenthetical {
                    replace(with: wrapped, caretFromEnd: max(1, fromEnd + 1))
                    return
                }
            }
            if current == .parenthetical, trimmed.hasPrefix("("), trimmed.hasSuffix(")"), trimmed.count >= 2 {
                let inner = String(trimmed.dropFirst().dropLast())
                replace(with: inner, caretFromEnd: max(0, fromEnd - 1))
                return
            }

            // The forcing marks, in the order a writer reaches for them.
            var core = trimmed
            var index = 0
            if core.hasPrefix("@") {
                index = 1; core = String(core.dropFirst())
            } else if core.hasPrefix("."), !core.hasPrefix("..") {
                index = 2; core = String(core.dropFirst())
            } else if core.hasPrefix(">"), !core.hasSuffix("<") {
                index = 3; core = String(core.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            let candidates = [core, "@" + core, "." + core, "> " + core]
            for step in 1...3 {
                let next = (index + (forward ? step : 4 - step)) % 4
                if element(ifLineIs: candidates[next]) != current {
                    replace(with: candidates[next], caretFromEnd: min(fromEnd, (core as NSString).length))
                    return
                }
            }
            NSSound.beep()
        }
    }
}

/// The companion's way to the page. The editor leaves its coordinator
/// here; the panes beside it ask through this and never touch the text view.
final class PageBridge {
    weak var coordinator: MacPageTextView.Coordinator?

    func lay(_ proposal: String) { coordinator?.lay(proposal) }
    func go(to range: NSRange) { coordinator?.go(to: range) }
    func focus() { coordinator?.focus() }
}

// MARK: - The sheet

/// The text view draws its own ground: desk edge to edge, and on it one
/// sheet of paper — opaque, square-cornered — that the text sits on at
/// print margins (1.5" left, 61 columns, 1" right).
final class PageNSTextView: NSTextView {
    static let deskGap: CGFloat = 30
    static let gutter: CGFloat = 24
    private static let sheetColumns: CGFloat = 85      // 8.5" at 10 cells an inch
    private static let leftMarginColumns: CGFloat = 15 // 1.5"

    var zoom: CGFloat = 1
    var onMagnify: ((CGFloat) -> Void)?
    var paper: NSColor = Tokens.paper
    /// Production scene numbers, drawn in the sheet's own margins.
    var scenes: [SceneMark] = []
    /// Waiting blue ink: the `[[room: …]]` lines, each with ✓ and ✕ beside it.
    var ink: [NSRange] = []
    /// ⌘↩ (true) or ⌘⌫ (false) with the caret on blue ink. False: not on ink.
    var onInkKey: ((Bool) -> Bool)?
    /// A click on ✓ (true) or ✕ (false) beside the ink line at this location.
    var onInkMark: ((Int, Bool) -> Void)?
    /// The Cut: where each printed page begins, in order.
    var cuts: [PageCut] = []
    /// Rows print leaves empty at the foot of the last page.
    var lastFill = 0
    /// Room above and below the text: the top margin over the first line,
    /// and under the last one the empty rows and the bottom margin, so the
    /// last sheet stands as tall as the rest. (The text's origin is set by
    /// textContainerOrigin; this only sizes the view.)
    var sheetInset: NSSize {
        // The last line's leading is not in the layout's used height; it is added here.
        NSSize(width: 0, height: Self.deskGap + topMargin + (CGFloat(lastFill) * pitch + Tokens.lineSpacing * zoom) / 2)
    }

    /// One Courier cell at the current zoom.
    var cell: CGFloat { Tokens.scriptSize * zoom * 0.6 }
    var paperWidth: CGFloat { Self.sheetColumns * cell }
    /// A US Letter sheet at this scale — the least paper the desk ever shows.
    var sheetHeight: CGFloat { paperWidth * 792 / 612 }
    /// The 66pt print top margin at this scale.
    var topMargin: CGFloat { 66 / 12 * Tokens.scriptSize * zoom }
    /// Print's page number sits 36pt down the sheet.
    var numberTop: CGFloat { 36 / 12 * Tokens.scriptSize * zoom }
    /// The desk showing between two sheets. It scales with the sheet.
    var band: CGFloat { 28 * zoom }
    /// One row of script: the line and its leading.
    var pitch: CGFloat {
        let font = Tokens.script(Tokens.scriptSize * zoom)
        return (layoutManager?.defaultLineHeight(for: font) ?? font.pointSize * 1.2) + Tokens.lineSpacing * zoom
    }

    // MARK: The Cut

    /// The room a cut opens above the first line of its page: the (MORE)
    /// row and the rows print leaves empty, the bottom margin, the desk,
    /// the top margin, and the (CONT'D) rows.
    func gap(for cut: PageCut) -> CGFloat {
        CGFloat((cut.more ? 1 : 0) + cut.fill + cut.contd.count) * pitch + 2 * topMargin + band
    }

    /// The cut that opens inside this run of characters, if one does.
    func cut(in range: NSRange) -> PageCut? {
        let index = firstCut(from: range.location)
        guard index < cuts.count, cuts[index].location < NSMaxRange(range) else { return nil }
        return cuts[index]
    }

    /// The page a character stands on. Exact: counted from the cuts.
    func page(at location: Int) -> Int {
        firstCut(from: location + 1) + 1
    }

    /// Index of the first cut at or after a location.
    private func firstCut(from location: Int) -> Int {
        var low = 0, high = cuts.count
        while low < high {
            let mid = (low + high) / 2
            if cuts[mid].location < location { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// A cut as it lies on the desk, in view coordinates.
    private struct LaidCut {
        let cut: PageCut
        let top: CGFloat          // where the upper page's last line ends
        let sheetBottom: CGFloat  // the upper sheet's edge
        let sheetTop: CGFloat     // the lower sheet's edge
    }

    /// The cuts whose gap could show in this rect.
    private func laidCuts(near visible: NSRange) -> [LaidCut] {
        guard !cuts.isEmpty, let layout = layoutManager, let length = textStorage?.length else { return [] }
        let first = firstCut(from: visible.location)
        let last = min(cuts.count - 1, firstCut(from: NSMaxRange(visible) + 1))   // one past: its gap may reach in
        guard first <= last else { return [] }
        let originY = textContainerOrigin.y
        return (first...last).compactMap { index in
            let cut = cuts[index]
            guard cut.location < length else { return nil }
            let fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: cut.location),
                                                   effectiveRange: nil)
            let top = originY + fragment.minY - gap(for: cut)
            let sheetBottom = top + CGFloat((cut.more ? 1 : 0) + cut.fill) * pitch + topMargin
            return LaidCut(cut: cut, top: top, sheetBottom: sheetBottom, sheetTop: sheetBottom + band)
        }
    }

    var paperRect: NSRect {
        let x = max(Self.gutter, ((bounds.width - paperWidth) / 2).rounded())
        return NSRect(x: x, y: Self.deskGap, width: paperWidth, height: bounds.height - 2 * Self.deskGap)
    }

    override var textContainerOrigin: NSPoint {
        NSPoint(x: paperRect.minX + Self.leftMarginColumns * cell, y: Self.deskGap + topMargin)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed {
            invalidateTextContainerOrigin()
            needsDisplay = true
        }
    }

    override func drawBackground(in rect: NSRect) {
        Tokens.desk.setFill()
        rect.fill()

        var visible = NSRange(location: 0, length: 0)
        if let layout = layoutManager, let container = textContainer {
            let origin = textContainerOrigin
            let glyphs = layout.glyphRange(forBoundingRect: rect.offsetBy(dx: -origin.x, dy: -origin.y), in: container)
            visible = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        }
        let laid = laidCuts(near: visible)

        // The sheets: the paper ends at each cut and the desk shows through.
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        shadow.shadowBlurRadius = 5
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        paper.setFill()
        let whole = paperRect
        var top = whole.minY
        for cut in laid where cut.sheetBottom > top {
            NSBezierPath(rect: NSRect(x: whole.minX, y: top, width: whole.width, height: cut.sheetBottom - top)).fill()
            top = cut.sheetTop
        }
        if whole.maxY > top {
            NSBezierPath(rect: NSRect(x: whole.minX, y: top, width: whole.width, height: whole.maxY - top)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()

        drawCutMarks(laid)
        drawSceneNumbers(in: rect)
        drawInkMarks(in: rect)
    }

    // MARK: Blue ink — ✓ and ✕ in the margin, for the mouse

    private struct InkMark {
        let location: Int
        let keep: NSRect
        let flick: NSRect
    }

    /// The marks beside the ink lines that show in this rect, in view coordinates.
    private func inkMarks(in rect: NSRect) -> [InkMark] {
        guard !ink.isEmpty, let layout = layoutManager, let container = textContainer,
              let length = textStorage?.length else { return [] }
        let origin = textContainerOrigin
        // The marks stand in the margin, outside the text: ask for the lines at this height.
        let rows = NSRect(x: 0, y: rect.minY - origin.y, width: container.size.width, height: rect.height)
        let glyphs = layout.glyphRange(forBoundingRect: rows, in: container)
        let visible = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let side = 1.5 * cell
        return ink.compactMap { range in
            guard range.location < length, range.location >= visible.location,
                  range.location <= NSMaxRange(visible) else { return nil }
            let fragment = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: range.location),
                                                   effectiveRange: nil)
            let y = origin.y + fragment.minY + (pitch - Tokens.lineSpacing * zoom - side) / 2
            return InkMark(location: range.location,
                           keep: NSRect(x: origin.x - 6 * cell, y: y, width: side, height: side),
                           flick: NSRect(x: origin.x - 3.5 * cell, y: y, width: side, height: side))
        }
    }

    /// Two strokes each, ink-soft: a tick to keep, a cross to flick.
    private func drawInkMarks(in rect: NSRect) {
        let marks = inkMarks(in: rect)
        guard !marks.isEmpty else { return }
        Tokens.inkSoft.setStroke()
        for mark in marks {
            let path = NSBezierPath()
            path.lineWidth = max(1, 1.4 * zoom)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            let k = mark.keep.insetBy(dx: mark.keep.width * 0.22, dy: mark.keep.height * 0.22)
            path.move(to: NSPoint(x: k.minX, y: k.midY + k.height * 0.1))
            path.line(to: NSPoint(x: k.minX + k.width * 0.36, y: k.maxY))
            path.line(to: NSPoint(x: k.maxX, y: k.minY))
            let f = mark.flick.insetBy(dx: mark.flick.width * 0.26, dy: mark.flick.height * 0.26)
            path.move(to: NSPoint(x: f.minX, y: f.minY))
            path.line(to: NSPoint(x: f.maxX, y: f.maxY))
            path.move(to: NSPoint(x: f.maxX, y: f.minY))
            path.line(to: NSPoint(x: f.minX, y: f.maxY))
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let reach = NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
        for mark in inkMarks(in: reach.insetBy(dx: 0, dy: -pitch)) {
            if mark.keep.insetBy(dx: -2, dy: -2).contains(point) { onInkMark?(mark.location, true); return }
            if mark.flick.insetBy(dx: -2, dy: -2).contains(point) { onInkMark?(mark.location, false); return }
        }
        super.mouseDown(with: event)
    }

    /// ⌘↩ keeps and ⌘⌫ flicks, with the caret on waiting blue ink. Anywhere
    /// else the keys mean what they always mean.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, window?.firstResponder === self {
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.capsLock, .numericPad, .function])
            if modifiers == .command {
                if event.keyCode == 36 || event.keyCode == 76, onInkKey?(true) == true { return true }
                if event.keyCode == 51, onInkKey?(false) == true { return true }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// What print sets at a cut: the page number top right, and at a split
    /// speech (MORE) below and NAME (CONT'D) above. Ink-soft, and only
    /// drawn — never in the text.
    private func drawCutMarks(_ laid: [LaidCut]) {
        guard !laid.isEmpty, let layout = layoutManager else { return }
        let size = Tokens.scriptSize * zoom
        let regular = Tokens.script(size)
        let soft: [NSAttributedString.Key: Any] = [.font: regular, .foregroundColor: Tokens.inkSoft]
        let cue: [NSAttributedString.Key: Any] = [.font: Tokens.scriptBold(size), .foregroundColor: Tokens.inkSoft]
        let baseline = layout.defaultBaselineOffset(for: regular)
        let left = textContainerOrigin.x
        let sheet = paperRect

        for cut in laid {
            if cut.cut.more {
                ("(MORE)" as NSString).draw(
                    with: NSRect(x: left + 16 * cell, y: cut.top + baseline, width: 0, height: 0),
                    options: [], attributes: soft)
            }
            let number = "\(cut.cut.page)." as NSString
            let width = number.size(withAttributes: soft).width
            number.draw(with: NSRect(x: sheet.maxX - 10 * cell - width, y: cut.sheetTop + numberTop + baseline,
                                     width: 0, height: 0),
                        options: [], attributes: soft)
            for (row, text) in cut.cut.contd.enumerated() {
                (text as NSString).draw(
                    with: NSRect(x: left + 22 * cell, y: cut.sheetTop + topMargin + CGFloat(row) * pitch + baseline,
                                 width: 0, height: 0),
                    options: [], attributes: cue)
            }
        }
    }

    /// Beside every slugline: the bare number left, "N." right — ink-soft
    /// Courier, always on.
    private func drawSceneNumbers(in rect: NSRect) {
        guard !scenes.isEmpty, let layout = layoutManager, let container = textContainer,
              let length = textStorage?.length else { return }
        let origin = textContainerOrigin
        let local = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        let glyphs = layout.glyphRange(forBoundingRect: local, in: container)
        let visible = layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let font = Tokens.script(Tokens.scriptSize * zoom)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Tokens.inkSoft]
        let measure = CGFloat(Paginator.measure) * cell

        for scene in scenes {
            let location = scene.range.location
            guard location < length, location >= visible.location, location <= NSMaxRange(visible) else { continue }
            let glyph = layout.glyphIndexForCharacter(at: location)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let baseline = fragment.minY + layout.location(forGlyphAt: glyph).y
            let y = origin.y + baseline       // the slugline's own baseline

            let left = "\(scene.number)" as NSString
            let leftWidth = left.size(withAttributes: attrs).width
            left.draw(with: NSRect(x: origin.x - 3 * cell - leftWidth, y: y, width: 0, height: 0),
                      options: [], attributes: attrs)
            ("\(scene.number)." as NSString).draw(
                with: NSRect(x: origin.x + measure + 2 * cell, y: y, width: 0, height: 0),
                options: [], attributes: attrs)
        }
    }

    override func magnify(with event: NSEvent) {
        onMagnify?(event.magnification)
    }
}
