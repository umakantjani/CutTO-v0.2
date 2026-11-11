import SwiftUI

/// The Spread's left half: Scenes, Drafts, or the CROW card for the scene under the caret.
struct CompanionPane: View {
    @ObservedObject var model: EditorModel
    @State private var tab: Tab = .scenes
    @State private var activeScene: Int = 0
    @State private var crow = CrowFields()
    @State private var loadedCrowFor: Int = -1

    enum Tab: String, CaseIterable, Identifiable {
        case scenes = "Scenes"
        case drafts = "Drafts"
        case crow = "CROW"
        case room = "Table Read"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(model.displayTitle.uppercased())
                    .font(.system(size: 13, weight: .semibold))
                    .kerning(0.3)
                    .foregroundColor(.chromeColor)
                    .lineLimit(1)
                Text("Blue draft")
                    .font(.system(size: 11))
                    .foregroundColor(.chromeSoftColor)
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)

            Picker("Pane", selection: $tab) {
                ForEach(Tab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Group {
                switch tab {
                case .scenes:
                    SceneRail(scenes: model.scenes)
                case .drafts:
                    draftsTab
                case .crow:
                    crowTab
                case .room:
                    RoomView(model: model)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(Color.deskColor.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onReceive(NotificationCenter.default.publisher(for: .cutToActiveScene)) { note in
            if let index = note.userInfo?["index"] as? Int {
                activeScene = index
                if tab == .crow { loadCrow() }
            }
        }
        .onChange(of: tab) { _, newTab in
            if newTab == .crow { loadCrow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cutToRoomOpen)) { _ in
            tab = .room
        }
    }

    // MARK: - Drafts (sealing arrives with the Reel)

    private var draftsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Rectangle()
                    .fill(Color(Tokens.revBluePaper))
                    .frame(width: 60, height: 78)
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Text("BLUE")
                        .font(.system(size: 11, weight: .semibold))
                        .kerning(0.4)
                        .foregroundColor(.chromeColor)
                    Text("Writing — \(model.scenes.count) scenes")
                        .font(.system(size: 11))
                        .foregroundColor(.chromeSoftColor)
                }
                .padding(.top, 4)
            }
            Text("Seal and walk drafts from the Stack — long-press a script's card for the Reel.")
                .font(.system(size: 11))
                .foregroundColor(.chromeSoftColor)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.deskRaisedColor)
        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
    }

    // MARK: - CROW

    private var crowTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if model.scenes.isEmpty {
                    Text("Write a scene heading first — the CROW card pins to a scene.")
                        .font(.system(size: 12))
                        .foregroundColor(.chromeSoftColor)
                } else {
                    Text("Scene \(min(activeScene + 1, model.scenes.count)) · \(currentSceneTitle)")
                        .font(.custom("CourierPrime-Regular", size: 11))
                        .foregroundColor(.inkSoftColor)
                        .lineLimit(1)

                    crowField("CHARACTER", text: $crow.character)
                    crowField("RELATIONSHIP", text: $crow.relationship)
                    crowField("OBJECTIVE", text: $crow.objective)
                    crowField("WHERE", text: $crow.place)

                    Button {
                        pinCrow()
                    } label: {
                        Text("Pin to scene")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.accentBlue)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    Text("Saved as a note in the script itself. Never prints.")
                        .font(.system(size: 10))
                        .foregroundColor(.chromeSoftColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(Color(Tokens.paper))
        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
        .onAppear { loadCrow() }
    }

    private func crowField(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.custom("CourierPrime-Regular", size: 10))
                .kerning(1)
                .foregroundColor(.inkSoftColor)
            TextField("", text: text, axis: .vertical)
                .font(.custom("CourierPrime-Regular", size: 13))
                .foregroundColor(.inkColor)
                .textFieldStyle(.plain)
                .padding(.bottom, 4)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color(Tokens.paperHairline)).frame(height: 1)
                }
        }
    }

    private var currentSceneTitle: String {
        guard !model.scenes.isEmpty else { return "" }
        let i = min(activeScene, model.scenes.count - 1)
        return model.scenes[i].title
    }

    private func loadCrow() {
        guard !model.scenes.isEmpty else { return }
        let i = min(activeScene, model.scenes.count - 1)
        guard loadedCrowFor != i else { return }
        crow = FountainCrow.fields(in: model.text, afterHeading: model.scenes[i].range)
        loadedCrowFor = i
    }

    private func pinCrow() {
        guard !model.scenes.isEmpty else { return }
        let i = min(activeScene, model.scenes.count - 1)
        let updated = FountainCrow.apply(crow, in: model.text, afterHeading: model.scenes[i].range)
        model.replaceText(updated)
        loadedCrowFor = -1
    }
}
