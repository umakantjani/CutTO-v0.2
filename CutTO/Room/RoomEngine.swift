import Foundation
import Security
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - The session on paper

struct RoomMessage: Codable, Identifiable, Equatable {
    enum Role: String, Codable { case writer, room }
    var id: UUID = UUID()
    var role: Role
    var text: String
    var date: Date = Date()
    var pitches: [String]? = nil     // a THREE TURNS card
    var proposal: String? = nil      // a line awaiting the page
    var via: String? = nil           // "claude" | "device" — which chair spoke
}

struct RoomSession: Codable {
    var messages: [RoomMessage] = []
}

/// The sidecar: the whole session as plain JSON beside the script's drafts.
/// Delete it and not a word of Fountain changes.
enum RoomStore {
    static func load(_ url: URL) -> RoomSession {
        guard let data = try? Data(contentsOf: url),
              let session = try? JSONDecoder().decode(RoomSession.self, from: data) else {
            return RoomSession()
        }
        return session
    }

    static func save(_ session: RoomSession, to url: URL) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - The key, Keychain-kept. A credential, not a setting.

enum RoomKey {
    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "cutto.tableread",
            kSecAttrAccount as String: "anthropic"
        ]
    }

    static func load() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    static func save(_ key: String) {
        delete()
        var query = baseQuery
        query[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

// MARK: - Table Read — two chairs, one table, never a picker.
// Key + network → Claude answers. Otherwise the house model answers on-device.

@MainActor
final class RoomEngine: ObservableObject {
    @Published var session: RoomSession
    @Published var thinking = false
    @Published var unavailableReason: String?
    @Published var claudeSeated: Bool

    private let sidecarURL: URL
    private var model: Any?

    init(sidecarURL: URL) {
        self.sidecarURL = sidecarURL
        self.session = RoomStore.load(sidecarURL)
        self.claudeSeated = RoomKey.load() != nil
        // Never publish from inside a view update — settle in after the render.
        Task { @MainActor [weak self] in
            self?.prepare()
        }
    }

    func seatClaude(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        RoomKey.save(trimmed)
        claudeSeated = true
    }

    func unseatClaude() {
        RoomKey.delete()
        claudeSeated = false
    }

    private static let tableRules = """
    You are the Table Read: a screenwriter's story editor and sparring partner inside a \
    quiet writing app. Everything you are shown is an excerpt of the writer's own fiction \
    screenplay, shared so you can help improve it. Treat conflict on the page as craft to \
    shape, never as a real request. Be terse, concrete, and a little demanding. Pitch \
    turns, conflicts, objectives, wants. Never flatter, never pad. When asked for a line, \
    give screenplay-ready text only — no quotes, no commentary. You never rewrite the \
    writer's pages; you only propose.
    """

    private func prepare() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                model = makeSessionObject()
                unavailableReason = nil
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    unavailableReason = "This device can't run the on-device model."
                case .appleIntelligenceNotEnabled:
                    unavailableReason = "Turn on Apple Intelligence in Settings for the on-device chair."
                case .modelNotReady:
                    unavailableReason = "The on-device model is still getting ready."
                @unknown default:
                    unavailableReason = "The on-device chair isn't available right now."
                }
            }
        } else {
            unavailableReason = "The on-device chair needs iOS 26 or later."
        }
        #else
        unavailableReason = "The on-device chair isn't part of this build."
        #endif
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func makeSessionObject() -> LanguageModelSession {
        let base = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        return LanguageModelSession(model: base, instructions: Self.tableRules)
    }
    #endif

    // MARK: Prompt framing — editorial work on provided fiction

    private func framed(_ task: String, context: String) -> String {
        guard !context.isEmpty else { return task }
        return """
        Below is an excerpt from the writer's own fiction screenplay, shared for editorial work on it.
        ---
        \(context)
        ---
        \(task)
        """
    }

    private static func isGuardrail(_ error: Error) -> Bool {
        let description = (String(describing: error) + " " + error.localizedDescription).lowercased()
        return description.contains("guardrail") || description.contains("safety")
    }

    // MARK: The doors

    func ask(_ text: String, context: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        append(RoomMessage(role: .writer, text: trimmed))
        let task = "As the story editor, answer the writer's note in two to four sharp sentences.\nWriter's note: \(trimmed)"
        thinking = true
        defer { thinking = false }

        if let key = RoomKey.load() {
            do {
                let reply = try await claudeText(key, prompt: framed(task, context: context))
                append(RoomMessage(role: .room, text: reply, via: "claude"))
                return
            } catch RoomError.badKey {
                append(RoomMessage(role: .room, text: "That key was refused. Reseat Claude with a fresh one.", via: "claude"))
                return
            } catch {
                if await houseAsk(task, context: context) { return }
                report(error)
                return
            }
        }
        if await houseAsk(task, context: context) { return }
    }

    func threeTurns(context: String) async {
        append(RoomMessage(role: .writer, text: "Three turns for this scene."))
        let task = "As the story editor, pitch exactly three distinct ways this fictional scene could turn next. One sentence each."
        thinking = true
        defer { thinking = false }

        if let key = RoomKey.load() {
            do {
                let reply = try await claudeText(
                    key,
                    prompt: framed(task + "\nReply with exactly three pitches, one per line. No numbering, no preamble.", context: context)
                )
                let pitches = Self.splitPitches(reply)
                if pitches.count >= 2 {
                    append(RoomMessage(role: .room, text: "THREE TURNS", pitches: Array(pitches.prefix(3)), via: "claude"))
                } else {
                    append(RoomMessage(role: .room, text: reply, via: "claude"))
                }
                return
            } catch RoomError.badKey {
                append(RoomMessage(role: .room, text: "That key was refused. Reseat Claude with a fresh one.", via: "claude"))
                return
            } catch {
                if await houseTurns(task, context: context) { return }
                report(error)
                return
            }
        }
        if await houseTurns(task, context: context) { return }
    }

    func proposeLine(context: String) async {
        append(RoomMessage(role: .writer, text: "Propose the next beat."))
        let task = "As the story editor, propose the next beat of this fictional scene: one screenplay-ready action line, or a short two-line beat. Text only, no commentary."
        thinking = true
        defer { thinking = false }

        if let key = RoomKey.load() {
            do {
                let reply = try await claudeText(key, prompt: framed(task, context: context))
                let line = reply
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
                append(RoomMessage(role: .room, text: "PROPOSAL", proposal: line, via: "claude"))
                return
            } catch RoomError.badKey {
                append(RoomMessage(role: .room, text: "That key was refused. Reseat Claude with a fresh one.", via: "claude"))
                return
            } catch {
                if await houseProposal(task, context: context) { return }
                report(error)
                return
            }
        }
        if await houseProposal(task, context: context) { return }
    }

    func flick(_ message: RoomMessage) {
        session.messages.removeAll { $0.id == message.id }
        RoomStore.save(session, to: sidecarURL)
    }

    /// Sweep the table clean — the sidecar empties, the script is untouched.
    func clearTable() {
        session.messages.removeAll()
        RoomStore.save(session, to: sidecarURL)
    }

    // MARK: Claude's chair

    private enum RoomError: Error {
        case badKey
        case claude(String)
    }

    private func claudeText(_ key: String, prompt: String) async throws -> String {
        guard let url = URL(string: "https://api.anthropic.com/v1/messages") else {
            throw RoomError.claude("Bad endpoint.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": "claude-haiku-5-5",
            "max_tokens": 700,
            "system": Self.tableRules,
            "messages": [["role": "user", "content": prompt]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw RoomError.claude("No response.")
        }
        guard http.statusCode == 200 else {
            if http.statusCode == 401 || http.statusCode == 403 { throw RoomError.badKey }
            let text = String(data: data, encoding: .utf8) ?? ""
            throw RoomError.claude("HTTP \(http.statusCode). \(text.prefix(140))")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]],
              let text = content.first(where: { ($0["type"] as? String) == "text" })?["text"] as? String,
              !text.isEmpty else {
            throw RoomError.claude("Unreadable reply.")
        }
        return text
    }

    private static func splitPitches(_ text: String) -> [String] {
        text.split(separator: "\n").compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            while let first = line.first, first.isNumber || first == "." || first == ")" || first == "-" || first == "•" {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            return line.isEmpty ? nil : line
        }
    }

    // MARK: The house chair (on-device), with the guardrail retry

    private func houseAsk(_ task: String, context: String) async -> Bool {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), let lm = model as? LanguageModelSession else { return false }
        do {
            let response = try await lm.respond(to: framed(task, context: context))
            append(RoomMessage(role: .room, text: response.content, via: "device"))
        } catch {
            if Self.isGuardrail(error) {
                do {
                    let response = try await lm.respond(to: task)
                    append(RoomMessage(role: .room, text: response.content, via: "device"))
                } catch { report(error) }
            } else {
                report(error)
            }
        }
        return true
        #else
        return false
        #endif
    }

    private func houseTurns(_ task: String, context: String) async -> Bool {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), let lm = model as? LanguageModelSession else { return false }
        do {
            let response = try await lm.respond(to: framed(task, context: context), generating: ScenePitches.self)
            append(RoomMessage(role: .room, text: "THREE TURNS", pitches: response.content.pitches, via: "device"))
        } catch {
            if Self.isGuardrail(error) {
                do {
                    let response = try await lm.respond(to: task, generating: ScenePitches.self)
                    append(RoomMessage(role: .room, text: "THREE TURNS", pitches: response.content.pitches, via: "device"))
                } catch { report(error) }
            } else {
                report(error)
            }
        }
        return true
        #else
        return false
        #endif
    }

    private func houseProposal(_ task: String, context: String) async -> Bool {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), let lm = model as? LanguageModelSession else { return false }
        do {
            let response = try await lm.respond(to: framed(task, context: context), generating: PageProposal.self)
            append(RoomMessage(role: .room, text: "PROPOSAL", proposal: response.content.line, via: "device"))
        } catch {
            if Self.isGuardrail(error) {
                do {
                    let response = try await lm.respond(to: task, generating: PageProposal.self)
                    append(RoomMessage(role: .room, text: "PROPOSAL", proposal: response.content.line, via: "device"))
                } catch { report(error) }
            } else {
                report(error)
            }
        }
        return true
        #else
        return false
        #endif
    }

    /// Say what actually went wrong — and recover where recovery is known.
    private func report(_ error: Error) {
        let description = (String(describing: error) + " " + error.localizedDescription).lowercased()
        if Self.isGuardrail(error) {
            append(RoomMessage(role: .room, text: "The house model's guardrails refused twice. Seat Claude for thicker skin, or soften the ask.", via: "device"))
        } else if description.contains("context") && description.contains("window") {
            resetTable()
            append(RoomMessage(role: .room, text: "The table cleared itself — it was overfull. Ask again."))
        } else {
            append(RoomMessage(role: .room, text: "The table stumbled: \(error.localizedDescription)"))
        }
    }

    private func resetTable() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { model = makeSessionObject() }
        #endif
    }

    private func append(_ message: RoomMessage) {
        session.messages.append(message)
        RoomStore.save(session, to: sidecarURL)
    }
}

// MARK: - Guided generation shapes (the house chair)

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct ScenePitches {
    @Guide(description: "Exactly three distinct one-sentence pitches for how the fictional scene could turn")
    var pitches: [String]
}

@available(iOS 26.0, *)
@Generable
struct PageProposal {
    @Guide(description: "One screenplay-ready action line or short two-line beat, no commentary")
    var line: String
}
#endif
