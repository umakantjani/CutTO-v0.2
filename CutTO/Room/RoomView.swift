import SwiftUI

/// Table Read — the AI behind the hinge. It reads the active scene, pitches turns,
/// and proposes beats that land on the page as blue revision ink.
/// The law: it never writes in black. Two chairs, never a picker:
/// key + network → Claude answers; otherwise the house model answers on-device.
struct RoomView: View {
    @ObservedObject var model: EditorModel
    @StateObject private var engine: RoomEngine
    @State private var draft = ""
    @State private var keyDraft = ""
    @State private var activeScene = 0
    @AppStorage("cutto.seatLater") private var seatLater = false
    @ObservedObject private var pro = ProStore.shared
    @State private var showPaywall = false

    init(model: EditorModel) {
        self.model = model
        _engine = StateObject(wrappedValue: RoomEngine(sidecarURL: model.roomURL))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let reason = engine.unavailableReason, !engine.claudeSeated {
                Text(reason)
                    .font(.system(size: 11))
                    .foregroundColor(.chromeSoftColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.deskRaisedColor)
                    .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                    .padding(.bottom, 8)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        if engine.session.messages.isEmpty {
                            Text("The table is set. Ask something, or call for three turns.")
                                .font(.system(size: 11))
                                .foregroundColor(.chromeSoftColor)
                                .padding(.top, 24)
                        } else {
                            HStack {
                                Spacer()
                                Button {
                                    engine.clearTable()
                                } label: {
                                    Text("CLEAR THE TABLE")
                                        .font(.custom("CourierPrime-Regular", size: 9))
                                        .kerning(0.8)
                                        .foregroundColor(.chromeSoftColor)
                                        .padding(.vertical, 3)
                                        .padding(.horizontal, 7)
                                        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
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
                                .font(.custom("CourierPrime-Regular", size: 11))
                                .foregroundColor(.chromeSoftColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 8)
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
        .onReceive(NotificationCenter.default.publisher(for: .cutToActiveScene)) { note in
            if let index = note.userInfo?["index"] as? Int { activeScene = index }
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(engine: engine)
        }
    }

    /// Ten asks are free; after that, the honest sheet — never a dead button.
    private func gated(_ run: @escaping () async -> Void) {
        if pro.allowAsk() {
            Task { await run() }
        } else {
            showPaywall = true
        }
    }

    // MARK: - Seating Claude: the one paste, once

    @ViewBuilder
    private var seating: some View {
        if engine.claudeSeated {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(Color(Tokens.revBluePaper))
                    .frame(width: 8, height: 8)
                    .overlay(Rectangle().strokeBorder(Color.accentBlue, lineWidth: 1.5))
                Text("Claude is in the chair")
                    .font(.custom("CourierPrime-Regular", size: 11.5))
                    .foregroundColor(.inkColor)
                Spacer()
                Button {
                    engine.unseatClaude()
                } label: {
                    Text("REMOVE")
                        .font(.system(size: 8.5, weight: .medium))
                        .kerning(0.8)
                        .foregroundColor(.chromeSoftColor)
                        .padding(.vertical, 3)
                        .padding(.horizontal, 7)
                        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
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
                    .font(.custom("CourierPrime-Regular", size: 10))
                    .kerning(1)
                    .foregroundColor(.inkSoftColor)
                Text("A story editor that reads fiction like a professional. Pennies a session, under your own key.")
                    .font(.custom("CourierPrime-Regular", size: 12))
                    .foregroundColor(.inkColor)
                SecureField("paste your Anthropic key (sk-ant-…)", text: $keyDraft)
                    .font(.custom("CourierPrime-Regular", size: 12))
                    .foregroundColor(.inkColor)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(.bottom, 4)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color(Tokens.paperHairline)).frame(height: 1)
                    }
                Text("Keychain-kept · used only to call Anthropic · remove any time")
                    .font(.system(size: 9))
                    .foregroundColor(.chromeSoftColor)
                HStack(spacing: 8) {
                    Button {
                        engine.seatClaude(keyDraft)
                        keyDraft = ""
                    } label: {
                        Text("SEAT CLAUDE")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundColor(.paperColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(Color.accentBlue)
                    }
                    .buttonStyle(.plain)
                    .disabled(keyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button {
                        seatLater = true
                    } label: {
                        Text("NOT NOW")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundColor(.chromeSoftColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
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
                        .font(.custom("CourierPrime-Regular", size: 9.5))
                        .kerning(0.8)
                        .foregroundColor(.accentBlue)
                        .padding(.vertical, 4)
                        .padding(.horizontal, 9)
                        .overlay(Rectangle().stroke(Color.accentBlue.opacity(0.5), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 6)
        }
    }

    // MARK: - Messages

    @ViewBuilder
    private func bubble(_ message: RoomMessage) -> some View {
        if message.role == .writer {
            VStack(alignment: .trailing, spacing: 2) {
                Text("YOU")
                    .font(.system(size: 8))
                    .kerning(1)
                    .foregroundColor(.chromeSoftColor)
                Text(message.text)
                    .font(.custom("CourierPrime-Italic", size: 12.5))
                    .italic()
                    .foregroundColor(.chromeColor)
                    .multilineTextAlignment(.trailing)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else if let pitches = message.pitches, !pitches.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text("THREE TURNS")
                    .font(.custom("CourierPrime-Regular", size: 10))
                    .kerning(1)
                    .foregroundColor(.inkSoftColor)
                ForEach(Array(pitches.enumerated()), id: \.offset) { index, pitch in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.custom("CourierPrime-Regular", size: 12))
                            .foregroundColor(.inkSoftColor)
                        Text(pitch)
                            .font(.custom("CourierPrime-Regular", size: 12))
                            .foregroundColor(.inkColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            keepPitch(pitch)
                        } label: {
                            Text("KEEP")
                                .font(.system(size: 8.5, weight: .medium))
                                .kerning(0.8)
                                .foregroundColor(.accentBlue)
                                .padding(.vertical, 2)
                                .padding(.horizontal, 5)
                                .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Text("Keep a turn and it lands on the scene's CROW card.")
                        .font(.system(size: 9))
                        .foregroundColor(.chromeSoftColor)
                    Spacer()
                    sourceWhisper(message)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
        } else if let proposal = message.proposal {
            VStack(alignment: .leading, spacing: 7) {
                Text("PROPOSAL — FOR THE PAGE")
                    .font(.custom("CourierPrime-Regular", size: 10))
                    .kerning(1)
                    .foregroundColor(.inkSoftColor)
                Text(proposal)
                    .font(.custom("CourierPrime-Regular", size: 12.5))
                    .foregroundColor(.accentBlue)
                HStack(spacing: 8) {
                    Button {
                        layOnPage(proposal, message: message)
                    } label: {
                        Text("LAY ON PAGE")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundColor(.paperColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .background(Color.accentBlue)
                    }
                    .buttonStyle(.plain)
                    Button {
                        engine.flick(message)
                    } label: {
                        Text("FLICK AWAY")
                            .font(.system(size: 10, weight: .medium))
                            .kerning(0.8)
                            .foregroundColor(.chromeSoftColor)
                            .padding(.vertical, 6)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    sourceWhisper(message)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(message.text)
                    .font(.custom("CourierPrime-Regular", size: 12))
                    .foregroundColor(.inkColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if message.via != nil {
                    HStack {
                        Spacer()
                        sourceWhisper(message)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paperColor)
            .shadow(color: .black.opacity(0.1), radius: 3, y: 1)
        }
    }

    @ViewBuilder
    private func sourceWhisper(_ message: RoomMessage) -> some View {
        if let via = message.via {
            Text(via == "claude" ? "via Claude · your key" : "on-device")
                .font(.system(size: 8.5))
                .foregroundColor(.chromeSoftColor)
        }
    }

    // MARK: - Quick actions and the composer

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
        .padding(.top, 6)
    }

    private func quickKey(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.custom("CourierPrime-Regular", size: 10))
                .kerning(0.5)
                .foregroundColor(.chromeColor)
                .padding(.vertical, 5)
                .padding(.horizontal, 9)
                .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(engine.thinking)
    }

    private var composer: some View {
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                TextField("Ask the table…", text: $draft, axis: .vertical)
                    .font(.system(size: 12))
                    .foregroundColor(.chromeColor)
                    .textFieldStyle(.plain)
                    .lineLimit(1...3)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "pencil.line")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(draft.isEmpty ? .chromeSoftColor : .accentBlue)
                }
                .buttonStyle(.plain)
                .disabled(engine.thinking)
                .accessibilityLabel("Send to the table")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.deskRaisedColor, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.hairlineDeskColor, lineWidth: 1))
            Text(footerLine)
                .font(.system(size: 9))
                .foregroundColor(.chromeSoftColor)
        }
        .padding(.top, 8)
    }

    private var footerLine: String {
        var line = engine.claudeSeated
            ? "Claude is in the chair — excerpts travel under your key"
            : "On-device — nothing leaves the Duo"
        if !pro.isPro {
            line += " · \(pro.asksLeft) of 10 free asks left"
        }
        return line
    }

    private func send() {
        let text = draft
        draft = ""
        gated { await engine.ask(text, context: sceneContext) }
    }

    // MARK: - What the table is allowed to read: the scene, not the writer's life

    private var sceneContext: String {
        let ns = model.text as NSString
        guard !model.scenes.isEmpty else {
            return "SCRIPT: \(model.displayTitle)\n\n" + String(model.text.suffix(1200))
        }
        let i = min(activeScene, model.scenes.count - 1)
        let start = model.scenes[i].range.location
        let end = i + 1 < model.scenes.count ? model.scenes[i + 1].range.location : ns.length
        guard start <= ns.length, end <= ns.length, start <= end else {
            return "SCRIPT: \(model.displayTitle)"
        }
        let scene = ns.substring(with: NSRange(location: start, length: end - start))
        return "SCRIPT: \(model.displayTitle)\nACTIVE SCENE \(i + 1):\n" + String(scene.suffix(1800))
    }

    private func keepPitch(_ pitch: String) {
        guard !model.scenes.isEmpty else { return }
        let i = min(activeScene, model.scenes.count - 1)
        var fields = FountainCrow.fields(in: model.text, afterHeading: model.scenes[i].range)
        fields.objective = fields.objective.isEmpty ? pitch : fields.objective + " / " + pitch
        model.replaceText(FountainCrow.apply(fields, in: model.text, afterHeading: model.scenes[i].range))
    }

    private func layOnPage(_ proposal: String, message: RoomMessage) {
        let line = proposal
            .replacingOccurrences(of: "]]", with: ")")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        NotificationCenter.default.post(name: .cutToLayOnPage, object: nil, userInfo: ["line": line])
        engine.flick(message)
    }
}
