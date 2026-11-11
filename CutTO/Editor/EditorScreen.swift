import SwiftUI
import UIKit

/// The page fills the display and the status readouts are hidden — the Margin disc
/// takes the corner the clock held, sized like the battery indicator was.
/// On the cover it expands downward as a vertical capsule; on the inner display in
/// portrait, tools go horizontal across the top and the element keys leave the
/// keyboard for the top strip. Margins live inside the page.
struct PageContainer: View {
    @ObservedObject var model: EditorModel
    var onLibrary: () -> Void

    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.scenePhase) private var scenePhase

    @State private var zoom: CGFloat = 1.0
    @State private var folded = true
    @State private var showPreview = false
    @State private var keyboardVisible = false
    @State private var barMode = "standard"
    @State private var showRoom = false
    @State private var page = 0
    @State private var pageCount = 0
    @State private var scrubOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let topBarMode = horizontal == .regular && geo.size.height > geo.size.width
            // The Margin lives where Apple's status readouts lived — inside the
            // reserved band the system still reports via safe-area insets.
            let marginHorizontal = horizontal == .regular
            let statusBandTop = geo.safeAreaInsets.top
            let statusBandTrailing = geo.safeAreaInsets.trailing

            // The Pendant — on the cover, the camera cutout is the datum: the Margin
            // hangs from it, same width, same centerline, a 10pt drop. The cutout's
            // frame comes from the reserved-region (occlusion) query, never a
            // hardcoded corner. Fallback: the safe-area band math.
            let pendant = pendantMetrics(in: geo)

            ZStack {
                Color(Tokens.paper).ignoresSafeArea()

                if model.isLoaded {
                    PageTextView(
                        text: model.text,
                        zoom: zoom,
                        showsAccessory: !topBarMode,
                        onTextChanged: { model.textEdited($0) },
                        onScenesChanged: { model.scenes = $0 },
                        onZoomChanged: { zoom = $0 }
                    )
                    .ignoresSafeArea()
                } else {
                    ProgressView()
                        .tint(.chromeSoftColor)
                }

                VStack(spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        if topBarMode && keyboardVisible {
                            elementStrip
                                .padding(.leading, 10)
                        }
                        Spacer(minLength: 0)
                        margin(horizontalBar: marginHorizontal, width: pendant.width)
                            .padding(.trailing, topBarMode
                                     ? 12
                                     : pendant.trailingPad)
                    }
                    .padding(.top, topBarMode
                             ? max(6, (statusBandTop - 36) / 2)
                             : pendant.topPad)
                    Spacer()
                }
                .ignoresSafeArea(edges: topBarMode ? .top : [.top, .trailing])
            }
            .onAppear { logPendant(geo) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPreview) {
            PreviewView(text: model.text, title: model.displayTitle)
        }
        .sheet(isPresented: $showRoom) {
            RoomView(model: model)
                .padding(14)
                .background(Color.deskColor.ignoresSafeArea())
                .statusBarHidden(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
            fold()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            keyboardVisible = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .cutToTyping)) { _ in
            if !folded { fold() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cutToCueMode)) { note in
            barMode = (note.userInfo?["mode"] as? String) ?? "standard"
        }
        .onReceive(NotificationCenter.default.publisher(for: .cutToPageInfo)) { note in
            page = (note.userInfo?["p"] as? Int) ?? 0
            pageCount = (note.userInfo?["t"] as? Int) ?? 0
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background || phase == .inactive { model.save() }
        }
        .onAppear { model.open() }
    }

    private func fold() {
        withAnimation(.easeOut(duration: 0.2)) { folded = true }
    }

    // MARK: - The Pendant (camera-datum geometry)

    private struct PendantMetrics {
        var width: CGFloat
        var trailingPad: CGFloat
        var topPad: CGFloat
    }

    private func pendantMetrics(in geo: GeometryProxy) -> PendantMetrics {
        let top = geo.safeAreaInsets.top
        let trailing = geo.safeAreaInsets.trailing
        var cam: CGRect?
        if horizontal == .compact, #available(iOS 27.1, *) {
            cam = geo.reservedRegions(kind: .occlusion)
                .map(\.frame)
                .filter { $0.width > 1 }
                .min { $0.minY < $1.minY }
        }
        guard let cut = cam else {
            return PendantMetrics(width: 36,
                                  trailingPad: max(10, (trailing - 36) / 2),
                                  topPad: 74)
        }
        let width = min(64, max(36, cut.width))
        // Padding is measured from the screen's right edge (the overlay ignores
        // the trailing safe area), so center the pendant under the cutout.
        let fromRight = geo.size.width + trailing - cut.midX
        return PendantMetrics(width: width,
                              trailingPad: max(4, fromRight - width / 2),
                              topPad: cut.maxY + top + 10)
    }

    private func logPendant(_ geo: GeometryProxy) {
        #if DEBUG
        if #available(iOS 27.1, *) {
            let frames = geo.reservedRegions(kind: .occlusion).map(\.frame)
            print("CutTO pendant — occlusion: \(frames) size: \(geo.size) insets: top \(geo.safeAreaInsets.top) trailing \(geo.safeAreaInsets.trailing)")
        }
        #endif
    }

    // MARK: - The element strip (inner display, portrait: keys leave the keyboard)

    private var elementStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                if barMode == "room" {
                    elementKey("✓ KEEP", "roomKeep")
                    elementKey("✕ FLICK", "roomFlick")
                } else if barMode == "cue" {
                    elementKey("(V.O.)", "vo")
                    elementKey("(O.S.)", "os")
                    elementKey("(O.C.)", "oc")
                    elementKey("(CONT'D)", "contd")
                    elementKey("( )", "paren")
                } else {
                    elementKey("INT.", "int")
                    elementKey("EXT.", "ext")
                    elementKey("CHARACTER", "char")
                    elementKey("( )", "paren")
                    elementKey("CUT TO:", "trans")
                    elementKey("SCENE ⏎", "brk")
                }
            }
            .padding(.horizontal, 10)
        }
        .frame(height: 34)
        .frame(maxWidth: 480)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
        .shadow(color: .black.opacity(0.16), radius: 8, y: 4)
    }

    private func elementKey(_ title: String, _ action: String) -> some View {
        Button {
            NotificationCenter.default.post(name: .cutToElement, object: nil, userInfo: ["a": action])
        } label: {
            Text(title)
                .font(.custom("CourierPrime-Regular", size: 12))
                .foregroundColor(.chromeColor)
                .padding(.vertical, 7)
                .padding(.horizontal, 8)
        }
    }

    // MARK: - The Margin

    @ViewBuilder
    private func margin(horizontalBar: Bool, width: CGFloat = 36) -> some View {
        if folded {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { folded = false }
            } label: {
                brad(size: 18)
                    .frame(width: width, height: width)
            }
            .background(Color.deskRaisedColor.opacity(0.45), in: Circle())
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
            .accessibilityLabel("The Margin — tap for tools")
        } else if horizontalBar {
            HStack(spacing: 8) {
                collapseChip
                Rectangle()
                    .fill(Color.hairlineDeskColor)
                    .frame(width: 1, height: 14)
                tools(topBar: horizontalBar)
                Rectangle()
                    .fill(Color.hairlineDeskColor)
                    .frame(width: 1, height: 14)
                draftChips(vertical: false)
                if pageCount > 0 {
                    Text("p. \(page)/\(pageCount)")
                        .font(.custom("CourierPrime-Regular", size: 10))
                        .foregroundColor(.chromeSoftColor)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(Color.deskRaisedColor.opacity(0.45), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
        } else {
            VStack(spacing: 8) {
                collapseChip
                Rectangle()
                    .fill(Color.hairlineDeskColor)
                    .frame(width: 14, height: 1)
                tools(topBar: horizontalBar)
                Rectangle()
                    .fill(Color.hairlineDeskColor)
                    .frame(width: 14, height: 1)
                draftChips(vertical: true)
                Rectangle()
                    .fill(Color.hairlineDeskColor)
                    .frame(width: 14, height: 1)
                scrubber
                if pageCount > 0 {
                    Text("\(page)")
                        .font(.custom("CourierPrime-Regular", size: 10))
                        .foregroundColor(.chromeColor)
                }
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            .frame(width: max(width, 38))
            .background(Color.deskRaisedColor.opacity(0.45), in: Capsule())
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
        }
    }

    /// The brad — a brass rivet wearing the working draft's ring. Round, because
    /// round is glass; the square chip is paper and stays on paper.
    private func brad(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .strokeBorder(Color.accentBlue, lineWidth: 1.5)
            Circle()
                .fill(Color(red: 0.588, green: 0.392, blue: 0.110))
                .frame(width: size * 0.44, height: size * 0.44)
                .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.5)
        }
        .frame(width: size, height: size)
    }

    private var collapseChip: some View {
        Button {
            fold()
        } label: {
            draftChip(size: 9)
                .frame(width: 26, height: 26)
        }
        .accessibilityLabel("Close the tools")
    }

    @ViewBuilder
    private func tools(topBar: Bool) -> some View {
        marginButton("square.on.square", label: "Library") {
            model.save()
            onLibrary()
        }
        if horizontal == .regular {
            marginButton("rectangle.leadinghalf.inset.filled", label: "Companion — show or hide") {
                NotificationCenter.default.post(name: .cutToPaneToggle, object: nil)
                fold()
            }
        }
        marginButton("magnifyingglass", label: "Find in script") {
            NotificationCenter.default.post(name: .cutToFind, object: nil)
            fold()
        }
        marginButton("doc.plaintext", label: "Read as pages") {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            showPreview = true
            fold()
        }
        marginButton("pencil.line", label: "AI Pen — Table Read") {
            if horizontal == .compact {
                showRoom = true
            } else {
                NotificationCenter.default.post(name: .cutToRoomOpen, object: nil)
            }
            fold()
        }
        ShareLink(item: model.url) {
            Image(systemName: "square.and.arrow.up")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.chromeColor)
                .frame(width: 26, height: 26)
        }
        .accessibilityLabel("Share the file")
    }

    private func marginButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.chromeColor)
                .frame(width: 26, height: 26)
        }
        .accessibilityLabel(label)
    }

    private func draftChip(size: CGFloat) -> some View {
        Rectangle()
            .fill(Color(Tokens.revBluePaper))
            .frame(width: size, height: size)
            .overlay(Rectangle().strokeBorder(Color.accentBlue, lineWidth: 1.5))
    }

    /// The draft chips — the script's real revision ladder, at rest in the rail.
    @ViewBuilder
    private func draftChips(vertical: Bool) -> some View {
        let count = min(max(model.draftCount, 1), 6)
        if vertical {
            VStack(spacing: 5) { ladderChips(count) }
        } else {
            HStack(spacing: 5) { ladderChips(count) }
        }
    }

    private func ladderChips(_ count: Int) -> some View {
        ForEach(0..<count, id: \.self) { i in
            let working = i == count - 1
            Rectangle()
                .fill(Color(Tokens.revisionLadder[i % Tokens.revisionLadder.count]))
                .frame(width: working ? 10 : 8, height: working ? 10 : 8)
                .overlay(Rectangle().strokeBorder(
                    working ? Color.accentBlue : Color(UIColor(rgb: 0xC9C6BC)),
                    lineWidth: working ? 1.5 : 1
                ))
        }
        .accessibilityLabel("\(model.draftCount) drafts — the newest is open")
    }

    /// The scrubber — a finger down the page's spine.
    private var scrubber: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(Color.hairlineDeskColor)
                .frame(width: 2, height: 56)
            Circle()
                .fill(Color.paperColor)
                .overlay(Circle().strokeBorder(Color.chromeColor, lineWidth: 1))
                .frame(width: 10, height: 10)
                .offset(y: scrubOffset)
        }
        .frame(width: 20, height: 56)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    let f = min(1, max(0, v.location.y / 56))
                    scrubOffset = f * 46
                    NotificationCenter.default.post(name: .cutToScrub, object: nil, userInfo: ["f": CGFloat(f)])
                }
        )
        .accessibilityLabel("Scrub through the script")
    }
}
