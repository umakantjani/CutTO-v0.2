import SwiftUI

/// The Stack: the library as title pages on the desk — a view of one real folder, never a database.
struct StackView: View {
    @EnvironmentObject var library: LibraryStore
    var onOpen: (ScriptRef) -> Void

    @State private var showFolderPicker = false
    @State private var reelScript: ScriptRef?

    var body: some View {
        Group {
            if library.folderURL == nil {
                emptyState
            } else {
                grid
            }
        }
        .background(Color.deskColor.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                library.adopt(folder: url)
            }
        }
        .alert(
            "CutTO",
            isPresented: Binding(
                get: { library.lastError != nil },
                set: { if !$0 { library.lastError = nil } }
            )
        ) {
            Button("Change folder…") {
                library.lastError = nil
                showFolderPicker = true
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.lastError ?? "")
        }
        .sheet(item: $reelScript) { script in
            ReelView(
                script: script,
                onOpenWorking: { reelScript = nil; onOpen(script) },
                onSeal: { reelScript = nil; sealNow(script) }
            )
        }
    }

    private func sealNow(_ script: ScriptRef) {
        if let fresh = library.sealAndStartNewDraft(script) {
            onOpen(fresh)
        }
    }

    // MARK: - First run

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Text("CutTO")
                .font(.custom("CourierPrime-Bold", size: 22))
                .foregroundColor(.chromeColor)
            Text("Point CutTO at the folder where your scripts live —\nthe iCloud folder your reMarkable drafts land in works.")
                .font(.system(size: 12))
                .foregroundColor(.chromeSoftColor)
                .multilineTextAlignment(.center)
            Button {
                showFolderPicker = true
            } label: {
                Text("Choose your scripts folder")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.accentBlue)
                    .padding(.vertical, 9)
                    .padding(.horizontal, 14)
                    .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
            }
            .buttonStyle(.plain)
            Spacer()
            Text("Everything stays a plain .fountain file in that folder.")
                .font(.system(size: 10))
                .foregroundColor(.chromeSoftColor)
                .padding(.bottom, 16)
        }
        .padding(24)
    }

    // MARK: - The desk

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("CutTO")
                        .font(.custom("CourierPrime-Bold", size: 15))
                        .foregroundColor(.chromeColor)
                    Spacer()
                    Button {
                        showFolderPicker = true
                    } label: {
                        HStack(spacing: 6) {
                            Text(library.folderName)
                                .font(.system(size: 11))
                                .foregroundColor(.chromeSoftColor)
                                .lineLimit(1)
                            Text("Change…")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.accentBlue)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 16)

                if library.scripts.isEmpty {
                    Text("No scripts here yet — FADE IN: starts one (a folder with Draft 1 inside), or change the folder above.")
                        .font(.system(size: 11))
                        .foregroundColor(.chromeSoftColor)
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                }

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 132), spacing: 20, alignment: .top)],
                    spacing: 24
                ) {
                    ForEach(library.scripts) { script in
                        card(for: script)
                    }
                    fadeInCard
                }
                .padding(18)
            }
        }
        .refreshable { library.refresh() }
        .onAppear { library.refresh() }
    }

    private func card(for script: ScriptRef) -> some View {
        Button {
            onOpen(script)
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    if script.draftCount > 2 {
                        Rectangle()
                            .fill(Color.deskRaisedColor)
                            .frame(width: 132, height: 171)
                            .offset(x: 8, y: 8)
                            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    }
                    if script.draftCount > 1 {
                        Rectangle()
                            .fill(Color.deskRaisedColor)
                            .frame(width: 132, height: 171)
                            .offset(x: 4, y: 4)
                            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                    }
                    Rectangle()
                        .fill(Color.paperColor)
                        .frame(width: 132, height: 171)
                        .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
                    Rectangle()
                        .stroke(Color(Tokens.paperHairline), lineWidth: 1)
                        .frame(width: 106, height: 145)
                    VStack(spacing: 8) {
                        Text(script.title.uppercased())
                            .font(.custom("CourierPrime-Bold", size: 11))
                            .kerning(0.5)
                            .foregroundColor(.inkColor)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .frame(width: 92)
                        if !script.author.isEmpty {
                            Text("written by")
                                .font(.custom("CourierPrime-Regular", size: 8))
                                .foregroundColor(.inkSoftColor)
                            Text(script.author)
                                .font(.custom("CourierPrime-Regular", size: 9))
                                .foregroundColor(.inkColor)
                                .lineLimit(1)
                        }
                    }
                }
                ladder(for: script)
                Text(script.modified.formatted(.relative(presentation: .named)))
                    .font(.system(size: 11))
                    .foregroundColor(.chromeSoftColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                reelScript = script
            } label: {
                Label("The Reel — drafts", systemImage: "film.stack")
            }
            Button {
                sealNow(script)
            } label: {
                Label("Seal & start Draft \(script.workingNumber + 1)", systemImage: "seal")
            }
        }
    }

    private func ladder(for script: ScriptRef) -> some View {
        HStack(spacing: 3) {
            ForEach(script.drafts) { draft in
                Rectangle()
                    .fill(Color(Tokens.revisionLadder[(draft.number - 1) % Tokens.revisionLadder.count]))
                    .frame(width: 7, height: 7)
                    .overlay(Rectangle().strokeBorder(
                        draft.isWorking ? Color.accentBlue : Color(UIColor(rgb: 0xC9C6BC)),
                        lineWidth: draft.isWorking ? 1.5 : 1
                    ))
            }
        }
        .accessibilityLabel("\(script.draftCount) drafts — long-press for the Reel")
    }

    private var fadeInCard: some View {
        Button {
            if let created = library.createScript() {
                onOpen(created)
            }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    Rectangle()
                        .fill(Color.deskRaisedColor)
                        .frame(width: 132, height: 171)
                        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                    Text("FADE IN:")
                        .font(.system(size: 12, weight: .medium))
                        .kerning(0.5)
                        .foregroundColor(.accentBlue)
                }
                Text("New script")
                    .font(.system(size: 11))
                    .foregroundColor(.chromeSoftColor)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
