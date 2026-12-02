import SwiftUI
import AppKit

/// The Shelf's two tabs.
enum ShelfTab: String {
    case pinned, recent
}

/// The Shelf: pinned desks as headers, their scripts beneath, and under the
/// open script its Reel — one chip of paper per draft, in ladder colours.
/// Desk furniture: matte, square, system face. Only the chips are paper.
struct ShelfSidebar: View {
    @ObservedObject var shelf: ShelfStore
    @Binding var tab: ShelfTab
    var openRecent: URL? = nil     // the open script, as RECENT knows it
    var onOpenFile: (URL) -> Void = { _ in }
    let selection: URL?            // the open script's id
    let openDraft: URL?            // the draft showing: a sealed one, or the working draft
    var onSelect: (ScriptRef) -> Void
    var onOpenDraft: (ScriptRef, DraftRef) -> Void
    var onSeal: (ScriptRef) -> Void
    var openPaper: URL? = nil
    var onOpenPaper: (URL) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            Rectangle().fill(Color.hairlineDeskColor).frame(height: 1)
            if tab == .recent {
                recent
            } else {
                pinned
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

    // MARK: - The tabs

    /// PINNED and RECENT, in Courier like every other tab in CutTO: the
    /// active one in the desk's ink with an accent underline, the other soft.
    private var tabs: some View {
        HStack(spacing: 18) {
            tabKey("PINNED", .pinned)
            tabKey("RECENT", .recent)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private func tabKey(_ label: String, _ which: ShelfTab) -> some View {
        let active = tab == which
        return Button {
            tab = which
        } label: {
            VStack(spacing: 5) {
                Text(label)
                    .font(Font(Tokens.script(11) as CTFont))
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

    // MARK: - RECENT

    /// The day a row falls under, newest first.
    enum Day: Int, CaseIterable {
        case today, yesterday, thisWeek, earlier

        var title: String {
            switch self {
            case .today: return "TODAY"
            case .yesterday: return "YESTERDAY"
            case .thisWeek: return "EARLIER THIS WEEK"
            case .earlier: return "EARLIER"
            }
        }

        static func of(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Day {
            if calendar.isDate(date, inSameDayAs: now) { return .today }
            if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
               calendar.isDate(date, inSameDayAs: yesterday) { return .yesterday }
            if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear), date < now { return .thisWeek }
            return .earlier
        }
    }

    /// "10:42 pm" today, the date otherwise.
    static func timeText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(date: .omitted, time: .shortened).lowercased()
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private var recent: some View {
        let now = Date()
        let rows = shelf.recentScripts
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if rows.isEmpty {
                    Text("Nothing recent.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color.chromeSoftColor)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                }
                ForEach(Day.allCases, id: \.self) { day in
                    let inDay = rows.filter { Day.of($0.date, now: now) == day }
                    if !inDay.isEmpty {
                        Text(day.title)
                            .font(.system(size: 10, weight: .semibold))
                            .kerning(1.0)
                            .foregroundStyle(Color.chromeSoftColor)
                            .padding(.horizontal, 14)
                            .padding(.top, 12)
                            .padding(.bottom, 5)
                        ForEach(inDay) { row in
                            recentRow(row, now: now)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
    }

    private func recentRow(_ row: RecentScript, now: Date) -> some View {
        let selected = row.id.standardizedFileURL.path == openRecent?.standardizedFileURL.path
        return Button {
            open(row)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.title)
                        .font(.system(size: 13, weight: selected ? .semibold : .regular))
                        .foregroundStyle(Color.chromeColor)
                        .lineLimit(1)
                    Text("\(row.place) · \(Self.timeText(row.date, now: now))")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.chromeSoftColor)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                // The working draft's colour.
                Rectangle()
                    .fill(Color(Tokens.revisionPaper(draft: row.draft)))
                    .frame(width: 11, height: 14)
                    .overlay(Rectangle().strokeBorder(Color(Tokens.paperHairline), lineWidth: 0.5))
                    .accessibilityLabel("\(Tokens.revisionName(draft: row.draft)) draft")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(selected ? Color.hairlineDeskColor : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([row.url]) }
            Button("Remove from Recent") { shelf.removeFromRecent(row) }
            if row.loose {
                // The sandbox wants the writer's own hand on a folder: the
                // panel opens at the file's folder, ready to pin.
                Button("Pin Its Folder") { shelf.pinWithPanel(startingAt: row.url.deletingLastPathComponent()) }
            }
        }
    }

    private func open(_ row: RecentScript) {
        if !row.loose, let script = shelf.script(withID: row.id) {
            onSelect(script)
        } else {
            onOpenFile(row.url)
        }
    }

    // MARK: - PINNED

    private var pinned: some View {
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
