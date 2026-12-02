import SwiftUI
import UIKit

extension Notification.Name {
    static let cutToScrollToRange = Notification.Name("CutTO.scrollToRange")
    static let cutToTyping = Notification.Name("CutTO.typing")
    static let cutToActiveScene = Notification.Name("CutTO.activeScene")
    static let cutToFind = Notification.Name("CutTO.find")
    static let cutToElement = Notification.Name("CutTO.element")
    static let cutToCueMode = Notification.Name("CutTO.cueMode")
    static let cutToScrub = Notification.Name("CutTO.scrub")
    static let cutToPageInfo = Notification.Name("CutTO.pageInfo")
    static let cutToRoomOpen = Notification.Name("CutTO.roomOpen")
    static let cutToLayOnPage = Notification.Name("CutTO.layOnPage")
    static let cutToPaneToggle = Notification.Name("CutTO.paneToggle")
}

/// The page: a UITextView re-dressed in screenplay format as you type.
/// Indents compress to the pane — print geometry is the Reader's job, not the editor's.
struct PageTextView: UIViewRepresentable {
    var text: String
    var zoom: CGFloat
    var showsAccessory: Bool = true
    var onTextChanged: (String) -> Void
    var onScenesChanged: ([SceneMark]) -> Void
    var onZoomChanged: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = Tokens.paper
        tv.tintColor = Tokens.accent
        tv.textColor = Tokens.ink
        tv.font = Tokens.script(Tokens.scriptSize * zoom)
        // The system adds the status/camera safe areas on top of these via
        // contentInsetAdjustment, so these are the page's own margins only.
        tv.textContainerInset = UIEdgeInsets(top: 34, left: 44, bottom: 300, right: 48)
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.autocorrectionType = .yes
        tv.autocapitalizationType = .sentences
        tv.smartDashesType = .no
        tv.keyboardAppearance = .light   // the keys belong to the paper — never dark
        tv.isFindInteractionEnabled = true
        tv.text = text
        context.coordinator.accessoryOn = showsAccessory
        tv.inputAccessoryView = showsAccessory ? context.coordinator.elementBar : nil

        let pinch = UIPinchGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePinch(_:))
        )
        tv.addGestureRecognizer(pinch)

        context.coordinator.attach(to: tv)
        context.coordinator.restyle(tv, zoom: zoom)
        DispatchQueue.main.async { [weak coordinator = context.coordinator, weak tv] in
            guard let coordinator, let tv else { return }
            coordinator.restyle(tv, zoom: coordinator.parent.zoom)
        }
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self
        var needsRestyle = false

        if uiView.text != text {
            let selected = uiView.selectedRange
            uiView.text = text
            let length = (uiView.text as NSString).length
            uiView.selectedRange = NSRange(location: min(selected.location, length), length: 0)
            needsRestyle = true
        }
        if abs(context.coordinator.appliedZoom - zoom) > 0.001 {
            needsRestyle = true
        }
        let width = Coordinator.availableWidth(of: uiView)
        if width > 0, abs(width - context.coordinator.appliedWidth) > 2 {
            needsRestyle = true
        }
        if context.coordinator.accessoryOn != showsAccessory {
            context.coordinator.accessoryOn = showsAccessory
            uiView.inputAccessoryView = showsAccessory ? context.coordinator.elementBar : nil
            uiView.reloadInputViews()
        }
        if needsRestyle {
            context.coordinator.restyle(uiView, zoom: zoom)
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: PageTextView
        var appliedZoom: CGFloat = 1.0
        var appliedWidth: CGFloat = 0
        var accessoryOn = true
        lazy var elementBar: UIView = makeElementBar()
        private var standardStack: UIStackView?
        private var cueStack: UIStackView?
        private var roomStack: UIStackView?
        private var barMode: BarMode = .standard

        enum BarMode: String { case standard, cue, room }
        private var lastLines: [FountainLine] = []
        private var lastPageInfo: (Int, Int) = (0, 0)

        private weak var view: UITextView?
        private var observers: [NSObjectProtocol] = []
        private var lastScenes: [SceneMark] = []
        private var pinchStartZoom: CGFloat = 1.0

        init(_ parent: PageTextView) {
            self.parent = parent
        }

        deinit {
            for o in observers { NotificationCenter.default.removeObserver(o) }
        }

        static func availableWidth(of tv: UITextView) -> CGFloat {
            tv.bounds.width
                - tv.textContainerInset.left
                - tv.textContainerInset.right
                - 2 * tv.textContainer.lineFragmentPadding
        }

        func attach(to textView: UITextView) {
            view = textView
            let center = NotificationCenter.default

            observers.append(center.addObserver(forName: .cutToScrollToRange, object: nil, queue: .main) { [weak self] note in
                guard let tv = self?.view,
                      let value = note.userInfo?["range"] as? NSValue else { return }
                let range = value.rangeValue
                guard range.location <= (tv.text as NSString).length else { return }
                tv.scrollRangeToVisible(range)
                tv.selectedRange = NSRange(location: range.location, length: 0)
            })

            observers.append(center.addObserver(forName: .cutToFind, object: nil, queue: .main) { [weak self] _ in
                self?.view?.findInteraction?.presentFindNavigator(showingReplace: false)
            })

            observers.append(center.addObserver(forName: .cutToElement, object: nil, queue: .main) { [weak self] note in
                guard let self, let action = note.userInfo?["a"] as? String else { return }
                switch action {
                case "int": self.insertBlock("INT. ")
                case "ext": self.insertBlock("EXT. ")
                case "char": self.insertBlock("@")
                case "paren": self.insertParenthetical()
                case "trans": self.insertTransition()
                case "vo": self.appendCueExtension("V.O.")
                case "os": self.appendCueExtension("O.S.")
                case "oc": self.appendCueExtension("O.C.")
                case "contd": self.appendCueExtension("CONT'D")
                case "roomKeep": self.roomKeep()
                case "roomFlick": self.roomFlick()
                default: self.view?.insertText("\n\n")
                }
            })

            observers.append(center.addObserver(forName: .cutToLayOnPage, object: nil, queue: .main) { [weak self] note in
                guard let self, let line = note.userInfo?["line"] as? String else { return }
                self.insertBlock("[[room: \(line)]]\n\n")
            })

            observers.append(center.addObserver(forName: .cutToScrub, object: nil, queue: .main) { [weak self] note in
                guard let tv = self?.view,
                      let f = note.userInfo?["f"] as? CGFloat else { return }
                let span = max(0, tv.contentSize.height + tv.adjustedContentInset.bottom - tv.bounds.height)
                let top = -tv.adjustedContentInset.top
                tv.setContentOffset(CGPoint(x: 0, y: top + span * min(1, max(0, f))), animated: false)
            })

            observers.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] note in
                self?.adjustForKeyboard(note)
            })
            observers.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
                self?.view?.contentInset.bottom = 0
                self?.view?.verticalScrollIndicatorInsets.bottom = 0
            })
        }

        private func adjustForKeyboard(_ note: Notification) {
            guard let tv = view,
                  let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue,
                  let window = tv.window else { return }
            let kbInView = window.convert(frame, to: tv.superview)
            let overlap = max(0, tv.frame.maxY - kbInView.minY)
            tv.contentInset.bottom = overlap + 24
            tv.verticalScrollIndicatorInsets.bottom = overlap
        }

        // MARK: The element bar — glass over the keyboard, as thin as it can be

        private func makeElementBar() -> UIView {
            let bar = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 52))
            bar.autoresizingMask = [.flexibleWidth]
            bar.backgroundColor = .clear

            let wrap = UIView()
            wrap.translatesAutoresizingMaskIntoConstraints = false
            wrap.layer.shadowColor = UIColor.black.cgColor
            wrap.layer.shadowOpacity = 0.14
            wrap.layer.shadowRadius = 12
            wrap.layer.shadowOffset = CGSize(width: 0, height: 6)
            bar.addSubview(wrap)

            let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
            blur.translatesAutoresizingMaskIntoConstraints = false
            blur.layer.cornerRadius = 19
            blur.layer.cornerCurve = .continuous
            blur.clipsToBounds = true
            blur.layer.borderWidth = 1
            blur.layer.borderColor = UIColor.white.withAlphaComponent(0.55).cgColor
            wrap.addSubview(blur)

            let tint = UIView()
            tint.translatesAutoresizingMaskIntoConstraints = false
            tint.backgroundColor = UIColor(rgb: 0xEFEDE8).withAlphaComponent(0.62)
            blur.contentView.addSubview(tint)

            let scroll = UIScrollView()
            scroll.translatesAutoresizingMaskIntoConstraints = false
            scroll.showsHorizontalScrollIndicator = false
            blur.contentView.addSubview(scroll)

            let standard = keyStack([
                ("INT.", "int"), ("EXT.", "ext"), ("CHARACTER", "char"),
                ("( )", "paren"), ("CUT TO:", "trans"), ("SCENE ⏎", "brk")
            ])
            let cue = keyStack([
                ("(V.O.)", "vo"), ("(O.S.)", "os"), ("(O.C.)", "oc"),
                ("(CONT'D)", "contd"), ("( )", "paren")
            ])
            let room = keyStack([
                ("✓ KEEP", "roomKeep"), ("✕ FLICK", "roomFlick")
            ])
            cue.isHidden = true
            room.isHidden = true
            standardStack = standard
            cueStack = cue
            roomStack = room
            scroll.addSubview(standard)
            scroll.addSubview(cue)
            scroll.addSubview(room)

            NSLayoutConstraint.activate([
                wrap.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
                wrap.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
                wrap.topAnchor.constraint(equalTo: bar.topAnchor, constant: 7),
                wrap.heightAnchor.constraint(equalToConstant: 38),
                blur.leadingAnchor.constraint(equalTo: wrap.leadingAnchor),
                blur.trailingAnchor.constraint(equalTo: wrap.trailingAnchor),
                blur.topAnchor.constraint(equalTo: wrap.topAnchor),
                blur.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
                tint.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor),
                tint.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor),
                tint.topAnchor.constraint(equalTo: blur.contentView.topAnchor),
                tint.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor),
                scroll.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor),
                scroll.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor),
                scroll.topAnchor.constraint(equalTo: blur.contentView.topAnchor),
                scroll.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor),
                standard.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 10),
                standard.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -10),
                standard.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
                standard.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
                standard.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
                cue.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 10),
                cue.topAnchor.constraint(equalTo: scroll.frameLayoutGuide.topAnchor),
                cue.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
                room.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 10),
                room.topAnchor.constraint(equalTo: scroll.frameLayoutGuide.topAnchor),
                room.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
            ])
            return bar
        }

        private func keyStack(_ items: [(String, String)]) -> UIStackView {
            let stack = UIStackView()
            stack.axis = .horizontal
            stack.spacing = 2
            stack.alignment = .center
            stack.translatesAutoresizingMaskIntoConstraints = false
            for (title, action) in items {
                let button = UIButton(type: .system)
                button.setAttributedTitle(NSAttributedString(
                    string: title,
                    attributes: [.font: Tokens.script(12), .foregroundColor: Tokens.chrome]
                ), for: .normal)
                button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 9, bottom: 6, right: 9)
                button.accessibilityLabel = title
                button.addAction(UIAction { [weak self] _ in self?.performElement(action) }, for: .touchUpInside)
                stack.addArrangedSubview(button)
            }
            return stack
        }

        private func performElement(_ action: String) {
            NotificationCenter.default.post(name: .cutToElement, object: nil, userInfo: ["a": action])
        }

        private func setBarMode(_ mode: BarMode) {
            guard barMode != mode else { return }
            barMode = mode
            standardStack?.isHidden = mode != .standard
            cueStack?.isHidden = mode != .cue
            roomStack?.isHidden = mode != .room
            NotificationCenter.default.post(name: .cutToCueMode, object: nil, userInfo: ["mode": mode.rawValue])
        }

        private func atLineStart(_ tv: UITextView) -> Bool {
            let loc = tv.selectedRange.location
            guard loc > 0 else { return true }
            let ns = tv.text as NSString
            guard loc <= ns.length else { return true }
            return ns.substring(with: NSRange(location: loc - 1, length: 1)) == "\n"
        }

        private func insertBlock(_ starter: String) {
            guard let tv = view else { return }
            let prefix = atLineStart(tv) ? "" : "\n\n"
            tv.insertText(prefix + starter)
        }

        private func insertTransition() {
            guard let tv = view else { return }
            let prefix = atLineStart(tv) ? "" : "\n\n"
            tv.insertText(prefix + "CUT TO:\n\n")
        }

        private func insertParenthetical() {
            guard let tv = view else { return }
            tv.insertText("\n()")
            tv.selectedRange = NSRange(location: max(0, tv.selectedRange.location - 1), length: 0)
        }

        /// (V.O.), (O.S.), (CONT'D)… — replace any extension already on the cue line.
        private func appendCueExtension(_ ext: String) {
            guard let tv = view else { return }
            let ns = tv.text as NSString
            let caret = min(tv.selectedRange.location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
            var line = ns.substring(with: lineRange)
            let hadNewline = line.hasSuffix("\n")
            if hadNewline { line.removeLast() }
            var core = line.trimmingCharacters(in: .whitespaces)
            if core.hasSuffix(")"), let open = core.lastIndex(of: "(") {
                core = String(core[core.startIndex..<open]).trimmingCharacters(in: .whitespaces)
            }
            let newLine = core.isEmpty ? "(\(ext))" : "\(core) (\(ext))"
            let replacement = newLine + (hadNewline ? "\n" : "")
            if let start = tv.position(from: tv.beginningOfDocument, offset: lineRange.location),
               let end = tv.position(from: tv.beginningOfDocument, offset: lineRange.location + lineRange.length),
               let range = tv.textRange(from: start, to: end) {
                tv.replace(range, withText: replacement)
            }
            tv.selectedRange = NSRange(location: lineRange.location + (newLine as NSString).length, length: 0)
        }

        /// ✓ KEEP — the proposal's ink dries: the Room wrapper comes off, the words stay, in black.
        private func roomKeep() {
            transformCaretLine { line in
                var inner = line.trimmingCharacters(in: .whitespaces)
                guard inner.lowercased().hasPrefix("[[room:") else { return line }
                inner = String(inner.dropFirst(7))
                if inner.hasSuffix("]]") { inner = String(inner.dropLast(2)) }
                return inner.trimmingCharacters(in: .whitespaces)
            }
        }

        /// ✕ FLICK — the proposal lifts off the page entirely.
        private func roomFlick() {
            guard let tv = view else { return }
            let ns = tv.text as NSString
            let caret = min(tv.selectedRange.location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
            if let start = tv.position(from: tv.beginningOfDocument, offset: lineRange.location),
               let end = tv.position(from: tv.beginningOfDocument, offset: lineRange.location + lineRange.length),
               let range = tv.textRange(from: start, to: end) {
                tv.replace(range, withText: "")
            }
        }

        private func transformCaretLine(_ transform: (String) -> String) {
            guard let tv = view else { return }
            let ns = tv.text as NSString
            let caret = min(tv.selectedRange.location, ns.length)
            let lineRange = ns.lineRange(for: NSRange(location: caret, length: 0))
            var line = ns.substring(with: lineRange)
            let hadNewline = line.hasSuffix("\n")
            if hadNewline { line.removeLast() }
            let newLine = transform(line)
            if let start = tv.position(from: tv.beginningOfDocument, offset: lineRange.location),
               let end = tv.position(from: tv.beginningOfDocument, offset: lineRange.location + lineRange.length),
               let range = tv.textRange(from: start, to: end) {
                tv.replace(range, withText: newLine + (hadNewline ? "\n" : ""))
            }
            tv.selectedRange = NSRange(location: lineRange.location + (newLine as NSString).length, length: 0)
        }

        // MARK: Pinch — bring the page closer

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                pinchStartZoom = parent.zoom
            case .changed:
                let z = min(1.6, max(0.8, pinchStartZoom * gesture.scale))
                parent.onZoomChanged(z)
            default:
                break
            }
        }

        // MARK: UITextViewDelegate

        func textViewDidChange(_ textView: UITextView) {
            enforceCapitals(textView)
            parent.onTextChanged(textView.text)
            NotificationCenter.default.post(name: .cutToTyping, object: nil)
            restyle(textView, zoom: parent.zoom)
        }

        /// The editor finishes the capitals. Sluglines, forced cues and
        /// transitions print uppercase — and Fountain *recognizes* them by it —
        /// so the caret's line arrives uppercase as typed. The file stays plain
        /// Fountain: real capitals, not a display trick.
        private func enforceCapitals(_ tv: UITextView) {
            guard let text = tv.text as NSString?, text.length > 0 else { return }
            let sel = tv.selectedRange
            let anchor = min(sel.location, text.length)
            let lineRange = text.lineRange(for: NSRange(location: anchor, length: 0))
            let line = text.substring(with: lineRange)
            guard let upper = FountainCapitals.finished(line) else { return }
            tv.textStorage.replaceCharacters(in: lineRange, with: upper)
            tv.selectedRange = sel
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            let caret = textView.selectedRange.location
            updateBarMode(at: caret)
            var index: Int? = nil
            for (i, scene) in lastScenes.enumerated() {
                if scene.range.location <= caret { index = i } else { break }
            }
            if let index {
                NotificationCenter.default.post(
                    name: .cutToActiveScene, object: nil, userInfo: ["index": index]
                )
            }
        }

        /// The element keys follow the caret: cue extensions on a character cue,
        /// keep/flick on a Room proposal, the standard set everywhere else.
        private func updateBarMode(at caret: Int) {
            var element: FountainElement = .action
            var text = ""
            for line in lastLines {
                let end = line.range.location + line.range.length
                if caret >= line.range.location && caret <= end {
                    element = line.element
                    text = line.text
                    break
                }
            }
            if element == .note, text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("[[room:") {
                setBarMode(.room)
            } else if element == .character {
                setBarMode(.cue)
            } else {
                setBarMode(.standard)
            }
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let tv = view, tv === scrollView else { return }
            let lineH = (Tokens.scriptSize + Tokens.lineSpacing) * max(parent.zoom, 0.1)
            let perPage: CGFloat = 55
            let usable = max(lineH, tv.contentSize.height - tv.textContainerInset.bottom)
            let total = max(1, Int((usable / lineH / perPage).rounded(.up)))
            let y = max(0, tv.contentOffset.y + tv.adjustedContentInset.top)
            let page = min(total, max(1, Int((y / lineH / perPage).rounded(.down)) + 1))
            if lastPageInfo != (page, total) {
                lastPageInfo = (page, total)
                NotificationCenter.default.post(name: .cutToPageInfo, object: nil, userInfo: ["p": page, "t": total])
            }
        }

        // MARK: Styling

        func restyle(_ textView: UITextView, zoom: CGFloat) {
            appliedZoom = zoom
            appliedWidth = Coordinator.availableWidth(of: textView)
            let width = max(appliedWidth, 220)

            let lines = FountainParser.parse(textView.text)
            lastLines = lines
            let storage = textView.textStorage
            let fullLength = storage.length

            storage.beginEditing()
            for line in lines {
                guard line.range.location + line.range.length <= fullLength else { continue }
                var attrs = Coordinator.attributes(for: line.element, zoom: zoom, width: width)
                if line.element == .note,
                   line.text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("[[room:") {
                    // The Room's proposal — blue revision ink, full script size, until it dries.
                    attrs[.foregroundColor] = Tokens.accent
                    attrs[.font] = Tokens.script(Tokens.scriptSize * zoom)
                }
                storage.setAttributes(attrs, range: line.range)
            }
            storage.endEditing()
            textView.typingAttributes = Coordinator.attributes(for: .action, zoom: zoom, width: width)

            lastScenes = FountainParser.scenes(from: lines)
            parent.onScenesChanged(lastScenes)
        }

        /// Screen formatting: the format's shape, compressed to the pane.
        /// Prose gets a hair of stroke so Courier Prime reads like ink, not wire.
        static func attributes(for element: FountainElement, zoom: CGFloat, width: CGFloat) -> [NSAttributedString.Key: Any] {
            let size = Tokens.scriptSize * zoom
            let cell = size * 0.6
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = Tokens.lineSpacing * zoom
            var font = Tokens.script(size)
            var color = Tokens.ink
            var inked = false

            switch element {
            case .sceneHeading:
                font = Tokens.scriptBold(size)
                paragraph.paragraphSpacingBefore = 2
            case .character:
                font = Tokens.scriptBold(size)
                let indent = min(cell * 22, width * 0.40)
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent
            case .parenthetical:
                let indent = min(cell * 16, width * 0.30)
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent
                inked = true
            case .dialogue:
                let indent = min(cell * 10, width * 0.18)
                paragraph.firstLineHeadIndent = indent
                paragraph.headIndent = indent
                paragraph.tailIndent = -min(cell * 6, width * 0.10)
                inked = true
            case .transition:
                paragraph.alignment = .right
                inked = true
            case .titlePage:
                font = Tokens.script(size - 2)
                color = Tokens.inkSoft
            case .note:
                color = Tokens.inkSoft
                font = Tokens.script(size - 2)
            case .action, .blank:
                inked = true
            }

            var attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: paragraph
            ]
            if inked {
                attrs[.strokeWidth] = -1.8
                attrs[.strokeColor] = color
            }
            return attrs
        }
    }
}
