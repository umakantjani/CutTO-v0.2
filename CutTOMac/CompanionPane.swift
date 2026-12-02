import SwiftUI
import AppKit

/// The companion's three tabs.
enum CompanionTab: String {
    case scenes, crow, table
}

/// The table for one script: its engine, and for a lone file the sandbox's
/// leave to keep a sidecar beside it. Made the first time the tab is opened.
@MainActor
final class Table: ObservableObject {
    let engine: RoomEngine
    private let presenter: RoomSidecar?

    init(script: URL, sidecar: URL, beside: Bool) {
        if beside {
            let presenter = RoomSidecar(script: script, sidecar: sidecar)
            NSFileCoordinator.addFilePresenter(presenter)
            self.presenter = presenter
        } else {
            presenter = nil
        }
        engine = RoomEngine(sidecarURL: sidecar)
    }

    deinit {
        if let presenter { NSFileCoordinator.removeFilePresenter(presenter) }
    }
}

/// `<name>.room` beside `<name>.fountain`: a related item of the script, so
/// the sandbox lets the Mac write it next to a file opened on its own.
final class RoomSidecar: NSObject, NSFilePresenter {
    let primaryPresentedItemURL: URL?
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue.main

    init(script: URL, sidecar: URL) {
        primaryPresentedItemURL = script
        presentedItemURL = sidecar
    }
}

/// The right-hand pane: Scenes, the CROW card, and the Table Read. Desk
/// furniture — its tabs live with it, in Courier like the Shelf's.
struct CompanionPane: View {
    @ObservedObject var model: ScriptModel
    let title: String
    let scenes: [SceneMark]
    let activeScene: Int
    @Binding var tab: CompanionTab
    @Binding var wantsComposer: Bool
    @Binding var table: Table?
    let makeTable: () -> Table
    let bridge: PageBridge
    /// esc in the composer: back to the page.
    let onLeave: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                tabKey("SCENES", .scenes)
                tabKey("CROW", .crow)
                tabKey("TABLE READ", .table)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            Rectangle().fill(Color.hairlineDeskColor).frame(height: 1)
            Group {
                switch tab {
                case .scenes:
                    scenesTab
                case .crow:
                    CrowCard(model: model, scenes: scenes, activeScene: activeScene)
                        .padding(12)
                case .table:
                    if let table {
                        TableReadPane(
                            engine: table.engine,
                            model: model,
                            title: title,
                            scenes: scenes,
                            activeScene: activeScene,
                            wantsComposer: $wantsComposer,
                            bridge: bridge,
                            onLeave: onLeave
                        )
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                    } else {
                        Color.clear.onAppear { table = makeTable() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color.deskRaisedColor)
    }

    private func tabKey(_ label: String, _ which: CompanionTab) -> some View {
        let active = tab == which
        return Button {
            tab = which
        } label: {
            VStack(spacing: 5) {
                Text(label)
                    .font(.courier(11))
                    .kerning(0.8)
                    .foregroundStyle(active ? Color.chromeColor : Color.chromeSoftColor)
                Rectangle()
                    .fill(active ? Color.accentBlue : Color.clear)
                    .frame(height: 1.5)
            }
            .fixedSize()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.capitalized)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Scenes

    @ViewBuilder
    private var scenesTab: some View {
        if scenes.isEmpty {
            Text("No scenes yet.")
                .font(.system(size: 12))
                .foregroundStyle(Color.chromeSoftColor)
                .padding(.top, 24)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(scenes.enumerated()), id: \.offset) { index, scene in
                        let active = index == min(activeScene, scenes.count - 1)
                        Button {
                            bridge.go(to: scene.range)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(scene.number)")
                                    .font(.courier(11))
                                    .foregroundStyle(Color.chromeSoftColor)
                                    .frame(width: 22, alignment: .trailing)
                                Text(scene.title)
                                    .font(.courier(11.5))
                                    .foregroundStyle(active ? Color.chromeColor : Color.chromeSoftColor)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? Color.deskColor : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }
}

extension Font {
    /// Courier Prime at a chrome size.
    static func courier(_ size: CGFloat) -> Font { Font(Tokens.script(size) as CTFont) }
}

// MARK: - CROW

/// The CROW card for the scene under the caret: Character, Relationship,
/// Objective, Where. Saved as a note in the script itself; never prints.
private struct CrowCard: View {
    @ObservedObject var model: ScriptModel
    let scenes: [SceneMark]
    let activeScene: Int
    @State private var crow = CrowFields()
    /// The card as the file last had it.
    @State private var loaded = CrowFields()

    private var index: Int { min(activeScene, max(0, scenes.count - 1)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if scenes.isEmpty {
                    Text("Write a scene heading first — the CROW card pins to a scene.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.inkSoftColor)
                } else {
                    Text("Scene \(index + 1) · \(scenes[index].title)")
                        .font(.courier(11))
                        .foregroundStyle(Color.inkSoftColor)
                        .lineLimit(1)

                    field("CHARACTER", text: $crow.character)
                    field("RELATIONSHIP", text: $crow.relationship)
                    field("OBJECTIVE", text: $crow.objective)
                    field("WHERE", text: $crow.place)

                    Button(action: pin) {
                        Text("Pin to scene")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.accentBlue)
                            .padding(.vertical, 7)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Text("Saved as a note in the script itself. Never prints.")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.inkSoftColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .background(Color.paperColor)
        .onAppear(perform: load)
        .onChange(of: index) { _, _ in load() }
        .onChange(of: model.text) { _, _ in
            // The file's card changed under an untouched one: show what the file says.
            guard !scenes.isEmpty, NSMaxRange(scenes[index].range) <= (model.text as NSString).length else { return }
            let onFile = FountainCrow.fields(in: model.text, afterHeading: scenes[index].range)
            if onFile != loaded {
                if crow == loaded { crow = onFile }
                loaded = onFile
            }
        }
    }

    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.courier(10))
                .kerning(1)
                .foregroundStyle(Color.inkSoftColor)
            TextField("", text: text, axis: .vertical)
                .font(.courier(13))
                .foregroundStyle(Color.inkColor)
                .textFieldStyle(.plain)
                .padding(.bottom, 4)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(Tokens.paperHairline)).frame(height: 1)
                }
        }
    }

    private func load() {
        guard !scenes.isEmpty, NSMaxRange(scenes[index].range) <= (model.text as NSString).length else { return }
        crow = FountainCrow.fields(in: model.text, afterHeading: scenes[index].range)
        loaded = crow
    }

    private func pin() {
        guard !scenes.isEmpty, NSMaxRange(scenes[index].range) <= (model.text as NSString).length else { return }
        model.text = FountainCrow.apply(crow, in: model.text, afterHeading: scenes[index].range)
    }
}

// MARK: - Table Read

/// Table Read — the Duo's table on the Mac. It reads the active scene,
/// pitches turns, and proposes beats that land on the page as blue ink.
/// It never writes in black. Two chairs, never a picker: key and network,
/// Claude answers; otherwise the house model answers on this Mac.
struct TableReadPane: View {
    @ObservedObject var engine: RoomEngine
    @ObservedObject var model: ScriptModel
    let title: String
    let scenes: [SceneMark]
    let activeScene: Int
    @Binding var wantsComposer: Bool
    let bridge: PageBridge
    let onLeave: () -> Void

    @State private var draft = ""
    @State private var keyDraft = ""
    @AppStorage("cutto.seatLater") private var seatLater = false
    @ObservedObject private var pro = ProStore.shared
    @State private var showPaywall = false
    @FocusState private var composing: Bool

    /// A chair that can answer: Claude seated, or the house model ready.
    private var chairReady: Bool { engine.claudeSeated || engine.unavailableReason == nil }

    var body: some View {
        VStack(spacing: 0) {
            if let reason = engine.unavailableReason, !engine.claudeSeated {
                Text(reason + " Seat Claude and the table can answer.")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.chromeSoftColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.deskColor)
                    .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                    .padding(.top, 10)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if engine.session.messages.isEmpty {
                            Text("The table is set. Ask something, or call for three turns.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.chromeSoftColor)
                                .padding(.top, 24)
                        } else {
                            HStack {
                                Spacer()
                                Button {
                                    engine.clearTable()
                                } label: {
                                    Text("CLEAR THE TABLE")
                                        .font(.courier(9))
                                        .kerning(0.8)
                                        .foregroundStyle(Color.chromeSoftColor)
                                        .padding(.vertical, 3)
                                        .padding(.horizontal, 7)
                                        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Clear this script's session")
                            }
                        }
                        ForEach(engine.session.messages) { message in
                            bubble(message).id(message.id)
                        }
                        if engine.thinking {
                            Text("the table is reading…")
                                .font(.courier(11))
                                .foregroundStyle(Color.chromeSoftColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 2)
                }
                .onChange(of: engine.session.messages.count) { _, _ in
                    if let last = engine.session.messages.last {
                        withAnimation(.easeOut(duration: 0.16)) {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }

            seating
            quickActions
            composer
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(engine: engine)
        }
        .onAppear(perform: takeComposer)
        .onChange(of: wantsComposer) { _, _ in takeComposer() }
    }

    /// ⌘K: the composer takes the keys.
    private func takeComposer() {
        guard wantsComposer else { return }
        wantsComposer = false
        DispatchQueue.main.async { composing = true }
    }

    /// Ten asks are free; after that, the honest sheet — never a dead button.
    /// With no chair to answer, nothing is spent: the table says why, and
    /// offers the seat.
    private func gated(_ run: @escaping () async -> Void) {
        guard chairReady else {
            seatLater = false
            return
        }
        if pro.allowAsk() {
            Task { await run() }
        } else {
            showPaywall = true
        }
    }

    // MARK: Seating Claude: the one paste, once

    @ViewBuilder
    private var seating: some View {
        if engine.claudeSeated {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(Color(Tokens.revBluePaper))
                    .frame(width: 8, height: 8)
                    .overlay(Rectangle().strokeBorder(Color.accentBlue, lineWidth: 1.5))
                Text("Claude is in the chair")
                    .font(.courier(11.5))
                    .foregroundStyle(Color.inkColor)
                Spacer()
                Button {
                    engine.unseatClaude()
                } label: {
                    Text("REMOVE")
                        .font(.system(size: 8.5, weight: .medium))
                        .kerning(0.8)
                        .foregroundStyle(Color.inkSoftColor)
                        .padding(.vertical, 3)
                        .padding(.horizontal, 7)
                        .overlay(Rectangle().stroke(Color(Tokens.paperHairline), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            .padding(.top, 8)
        } else if !seatLater {
            VStack(alignment: .leading, spacing: 8) {
                Text("THE TABLE CAN SEAT CLAUDE")
                    .font(.courier(10))
                    .kerning(1)
                    .foregroundStyle(Color.inkSoftColor)
                Text("A story editor that reads fiction like a professional. Pennies a session, under your own key.")
                    .font(.courier(12))
                    .foregroundStyle(Color.inkColor)
                    .fixedSize(horizontal: false, vertical: true)
                SecureField("", text: $keyDraft,
                            prompt: Text("paste your Anthropic key (sk-ant-…)").foregroundStyle(Color.inkSoftColor))
                    .font(.courier(12))
                    .foregroundStyle(Color.inkColor)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .onSubmit(seat)
                    .padding(.bottom, 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color(Tokens.paperHairline)).frame(height: 1)
                    }
                Text("Keychain-kept · used only to call Anthropic · remove any time")
                    .font(.system(size: 9))
                    .foregroundStyle(Color.inkSoftColor)
                HStack(spacing: 8) {
                    Button(action: seat) {
                        Text("SEAT CLAUDE")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundStyle(Color.paperColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(Color.accentBlue)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button {
                        keyDraft = ""
                        seatLater = true
                    } label: {
                        Text("NOT NOW")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundStyle(Color.inkSoftColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color(Tokens.paperHairline), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
            .padding(.top, 8)
        } else {
            HStack {
                Spacer()
                Button {
                    seatLater = false
                } label: {
                    Text("SEAT CLAUDE")
                        .font(.courier(9.5))
                        .kerning(0.8)
                        .foregroundStyle(Color.accentBlue)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 9)
                        .overlay(Rectangle().stroke(Color.accentBlue.opacity(0.5), lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
    }

    /// The key goes from the field to the Keychain and nowhere else.
    private func seat() {
        engine.seatClaude(keyDraft)
        keyDraft = ""
    }

    // MARK: Messages

    @ViewBuilder
    private func bubble(_ message: RoomMessage) -> some View {
        if message.role == .writer {
            VStack(alignment: .trailing, spacing: 2) {
                Text("YOU")
                    .font(.system(size: 8))
                    .kerning(1)
                    .foregroundStyle(Color.chromeSoftColor)
                Text(message.text)
                    .font(Font((NSFont(name: "CourierPrime-Italic", size: 12.5) ?? Tokens.script(12.5)) as CTFont))
                    .foregroundStyle(Color.chromeColor)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else if let pitches = message.pitches, !pitches.isEmpty {
            card {
                Text("THREE TURNS")
                    .font(.courier(10))
                    .kerning(1)
                    .foregroundStyle(Color.inkSoftColor)
                ForEach(Array(pitches.enumerated()), id: \.offset) { index, pitch in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.courier(12))
                            .foregroundStyle(Color.inkSoftColor)
                        Text(pitch)
                            .font(.courier(12))
                            .foregroundStyle(Color.inkColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            keepPitch(pitch)
                        } label: {
                            Text("KEEP")
                                .font(.system(size: 8.5, weight: .medium))
                                .kerning(0.8)
                                .foregroundStyle(Color.accentBlue)
                                .padding(.vertical, 2)
                                .padding(.horizontal, 5)
                                .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("Keep a turn and it lands on the scene's CROW card.")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.inkSoftColor)
                    Spacer()
                    sourceWhisper(message)
                }
            }
        } else if let proposal = message.proposal {
            card {
                Text("PROPOSAL — FOR THE PAGE")
                    .font(.courier(10))
                    .kerning(1)
                    .foregroundStyle(Color.inkSoftColor)
                Text(proposal)
                    .font(.courier(12.5))
                    .foregroundStyle(Color.accentBlue)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button {
                        bridge.lay(proposal)
                        engine.flick(message)
                    } label: {
                        Text("LAY ON PAGE")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundStyle(Color.paperColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(Color.accentBlue)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        engine.flick(message)
                    } label: {
                        Text("FLICK AWAY")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundStyle(Color.inkSoftColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color(Tokens.paperHairline), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
                .fixedSize(horizontal: true, vertical: false)
                HStack {
                    Spacer()
                    sourceWhisper(message)
                }
            }
        } else {
            card {
                Text(message.text)
                    .font(.courier(12))
                    .foregroundStyle(Color.inkColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if message.via != nil {
                    HStack {
                        Spacer()
                        sourceWhisper(message)
                    }
                }
            }
        }
    }

    /// A card of paper on the desk.
    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7, content: content)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
    }

    /// Which chair spoke.
    @ViewBuilder
    private func sourceWhisper(_ message: RoomMessage) -> some View {
        if let via = message.via {
            Text(via == "claude" ? "via Claude · your key" : "on-device")
                .font(.system(size: 8.5))
                .foregroundStyle(Color.inkSoftColor)
        }
    }

    // MARK: Quick actions and the composer

    private var quickActions: some View {
        HStack(spacing: 8) {
            quickKey("THREE TURNS") {
                gated { await engine.threeTurns(context: sceneContext) }
            }
            quickKey("PROPOSE A BEAT") {
                gated { await engine.proposeLine(context: sceneContext) }
            }
            Spacer()
        }
        .padding(.top, 8)
    }

    private func quickKey(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.courier(10))
                .kerning(0.5)
                .foregroundStyle(Color.chromeColor)
                .padding(.vertical, 5)
                .padding(.horizontal, 9)
                .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(engine.thinking)
    }

    private var composer: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                TextField("Ask the table…", text: $draft, axis: .vertical)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.chromeColor)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .focused($composing)
                    .onSubmit(send)
                    .onExitCommand(perform: onLeave)
                Button(action: send) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(draft.isEmpty ? Color.chromeSoftColor : Color.accentBlue)
                }
                .buttonStyle(.plain)
                .disabled(engine.thinking)
                .accessibilityLabel("Send to the table")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.deskColor, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.hairlineDeskColor, lineWidth: 1))
            Text(footerLine)
                .font(.system(size: 9))
                .foregroundStyle(Color.chromeSoftColor)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var footerLine: String {
        var line: String
        if engine.claudeSeated {
            line = "Claude is in the chair — excerpts travel under your key"
        } else if engine.unavailableReason == nil {
            line = "On-device — nothing leaves the Mac"
        } else {
            line = "No chair is seated"
        }
        if !pro.isPro {
            line += " · \(pro.asksLeft) of 10 free asks left"
        }
        return line
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !engine.thinking else { return }
        guard chairReady else {
            seatLater = false
            return
        }
        draft = ""
        gated { await engine.ask(text, context: sceneContext) }
    }

    /// The script's title and the active scene's last 1800 characters, as the Duo sends.
    private var sceneContext: String {
        RoomContext.scene(title: title, text: model.text, scenes: scenes, active: activeScene)
    }

    /// A kept pitch lands as the CROW card's objective.
    private func keepPitch(_ pitch: String) {
        guard !scenes.isEmpty else { return }
        let heading = scenes[min(activeScene, scenes.count - 1)].range
        guard NSMaxRange(heading) <= (model.text as NSString).length else { return }
        var fields = FountainCrow.fields(in: model.text, afterHeading: heading)
        fields.objective = fields.objective.isEmpty ? pitch : fields.objective + " / " + pitch
        model.text = FountainCrow.apply(fields, in: model.text, afterHeading: heading)
    }
}
