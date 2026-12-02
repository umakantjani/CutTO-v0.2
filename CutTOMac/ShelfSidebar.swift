import SwiftUI
import AppKit

/// The Shelf: pinned desks as headers, their scripts beneath, and under the
/// open script its Reel — one chip of paper per draft, in ladder colours.
/// Desk furniture: matte, square, system face. Only the chips are paper.
struct ShelfSidebar: View {
    @ObservedObject var shelf: ShelfStore
    let selection: URL?            // the open script's id
    let openDraft: URL?            // the draft showing: a sealed one, or the working draft
    var onSelect: (ScriptRef) -> Void
    var onOpenDraft: (ScriptRef, DraftRef) -> Void
    var onSeal: (ScriptRef) -> Void
    var openPaper: URL? = nil
    var onOpenPaper: (URL) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shelf.desks) { desk in
                        header(desk)
                        if desk.scripts.isEmpty && desk.papers.isEmpty {
                            Text("Nothing on the desk.")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.chromeSoftColor)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                        }
                        ForEach(desk.scripts) { script in
                            row(script)
                            if script.id == selection {
                                reel(script)
                            }
                        }
                        ForEach(desk.papers, id: \.self) { paper in
                            paperRow(paper)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
            Rectangle().fill(Color.hairlineDeskColor).frame(height: 1)
            Button {
                shelf.pinWithPanel()
            } label: {
                Text("+ PIN A FOLDER")
                    .font(.system(size: 11, weight: .medium))
                    .kerning(0.8)
                    .foregroundStyle(Color.chromeColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(Color.deskRaisedColor)
    }

    private func header(_ desk: Desk) -> some View {
        Text(desk.name.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .kerning(1.0)
            .foregroundStyle(Color.chromeSoftColor)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 5)
            .contentShape(Rectangle())
            .contextMenu {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([desk.id])
                }
                Button("Unpin \(desk.name)") { shelf.unpin(desk) }
            }
    }

    private func row(_ script: ScriptRef) -> some View {
        let selected = script.id == selection
        return Button {
            onSelect(script)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(script.title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(Color.chromeColor)
                    .lineLimit(1)
                Text(subtitle(script))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.chromeSoftColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(selected ? Color.hairlineDeskColor : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("The Reel") { onSelect(script) }
            Button("Seal & start Draft \(script.workingNumber + 1)") { onSeal(script) }
            Divider()
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([script.url])
            }
        }
    }

    /// Foreign paper: a PDF on the desk, dog-eared. It opens in the Reader.
    private func paperRow(_ url: URL) -> some View {
        let selected = url == openPaper
        return Button {
            onOpenPaper(url)
        } label: {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 11, height: 14)
                    .overlay(alignment: .topTrailing) { DogEar().frame(width: 5, height: 5) }
                    .overlay(Rectangle().strokeBorder(Color(Tokens.paperHairline), lineWidth: 0.5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(Color.chromeColor)
                        .lineLimit(1)
                    Text("PDF · opens in the Reader")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.chromeSoftColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(selected ? Color.hairlineDeskColor : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    private func subtitle(_ script: ScriptRef) -> String {
        let draft = "\(Tokens.revisionName(draft: script.workingNumber)) draft"
        return script.author.isEmpty ? draft : "\(script.author) · \(draft)"
    }

    /// The Reel: the script's drafts, oldest first. Sealed drafts open as
    /// pages; the working draft opens to write.
    private func reel(_ script: ScriptRef) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(script.drafts) { draft in
                    let showing = draft.url == openDraft
                    Button {
                        onOpenDraft(script, draft)
                    } label: {
                        Text("\(draft.number)")
                            .font(Font(Tokens.script(10) as CTFont))
                            .foregroundStyle(Color.inkColor)
                            .frame(width: 20, height: 24)
                            .background(Color(Tokens.revisionPaper(draft: draft.number)))
                            .overlay(Rectangle().strokeBorder(
                                showing ? Color.accentBlue : Color(Tokens.paperHairline),
                                lineWidth: showing ? 1.5 : 1
                            ))
                    }
                    .buttonStyle(.plain)
                    .help(draft.isWorking
                          ? "Draft \(draft.number) — \(Tokens.revisionName(draft: draft.number)), writing"
                          : "Draft \(draft.number) — \(Tokens.revisionName(draft: draft.number)), sealed. Opens as pages.")
                    .accessibilityLabel("Draft \(draft.number), \(draft.isWorking ? "writing" : "sealed")")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 3)
            .padding(.bottom, 8)
        }
        .background(Color.hairlineDeskColor.opacity(0.45))
    }
}
