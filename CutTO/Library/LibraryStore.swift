import SwiftUI
import Foundation

/// One draft of a script — a plain .fountain file inside the script's folder.
/// The newest draft is the working one; every earlier draft is sealed.
struct DraftRef: Identifiable, Equatable {
    let id: URL
    let url: URL
    let number: Int
    let modified: Date
    let isWorking: Bool
}

/// A script on the Shelf. A script IS a folder; its drafts live inside it.
/// A loose .fountain in the root is a script too — it gains a folder the first time it's sealed.
struct ScriptRef: Identifiable, Equatable {
    let id: URL                // the folder (stable across drafts), or the file for a loose script
    let url: URL               // the WORKING draft — what the editor opens
    let folderURL: URL?        // nil = loose single-file script
    let title: String
    let author: String
    let modified: Date
    let drafts: [DraftRef]

    var draftCount: Int { max(drafts.count, 1) }
    var workingNumber: Int { drafts.last?.number ?? 1 }

    static func == (lhs: ScriptRef, rhs: ScriptRef) -> Bool { lhs.id == rhs.id && lhs.url == rhs.url }
}

/// The library: one folder the writer points CutTO at, once.
/// CutTO only ever *looks* at it — every script stays plain files in plain folders.
final class LibraryStore: ObservableObject {
    @Published var folderURL: URL?
    @Published var scripts: [ScriptRef] = []
    @Published var folderName: String = ""
    @Published var lastError: String?

    private let bookmarkKey = "cutto.folderBookmark"

    init() {
        restoreBookmark()
        refresh()
    }

    // MARK: - Folder choice

    func adopt(folder url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        var target = url
        let isDirectory = (try? target.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? true
        if !isDirectory {
            target = target.deletingLastPathComponent()
        }

        if let data = try? target.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        }
        restoreBookmark()
        refresh()
    }

    private func restoreBookmark() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return }
        _ = url.startAccessingSecurityScopedResource()
        folderURL = url
        folderName = url.lastPathComponent
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(fresh, forKey: bookmarkKey)
        }
    }

    // MARK: - Scanning the Shelf

    func refresh() {
        guard let folder = folderURL else {
            scripts = []
            return
        }
        installSampleIfNeeded(in: folder)
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let items = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            scripts = []
            return
        }

        var found: [ScriptRef] = []
        for url in items {
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true {
                if let script = scriptFromFolder(url) { found.append(script) }
            } else if url.pathExtension.lowercased() == "fountain" {
                let modified = values?.contentModificationDate ?? .distantPast
                let head = Self.head(of: url)
                let draft = DraftRef(id: url, url: url, number: 1, modified: modified, isWorking: true)
                found.append(ScriptRef(
                    id: url,
                    url: url,
                    folderURL: nil,
                    title: Self.titlePageValue("Title", in: head)
                        ?? url.deletingPathExtension().lastPathComponent,
                    author: Self.titlePageValue("Author", in: head)
                        ?? Self.titlePageValue("Authors", in: head)
                        ?? "",
                    modified: modified,
                    drafts: [draft]
                ))
            }
        }
        scripts = found.sorted { $0.modified > $1.modified }
    }

    private func scriptFromFolder(_ folder: URL) -> ScriptRef? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        let fountains = items.filter { $0.pathExtension.lowercased() == "fountain" }
        guard !fountains.isEmpty else { return nil }

        func modified(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        }
        func draftNumber(_ url: URL) -> Int? {
            let name = url.deletingPathExtension().lastPathComponent
            guard name.lowercased().hasPrefix("draft ") else { return nil }
            let digits = name.dropFirst(6).prefix { $0.isNumber }
            return digits.isEmpty ? nil : Int(digits)
        }

        let ordered: [URL]
        if fountains.allSatisfy({ draftNumber($0) != nil }) {
            ordered = fountains.sorted { (draftNumber($0) ?? 0) < (draftNumber($1) ?? 0) }
        } else {
            ordered = fountains.sorted { modified($0) < modified($1) }
        }

        var drafts: [DraftRef] = []
        for (index, url) in ordered.enumerated() {
            drafts.append(DraftRef(
                id: url,
                url: url,
                number: draftNumber(url) ?? (index + 1),
                modified: modified(url),
                isWorking: index == ordered.count - 1
            ))
        }

        guard let working = ordered.last else { return nil }
        let head = Self.head(of: working)
        return ScriptRef(
            id: folder,
            url: working,
            folderURL: folder,
            title: Self.titlePageValue("Title", in: head) ?? folder.lastPathComponent,
            author: Self.titlePageValue("Author", in: head)
                ?? Self.titlePageValue("Authors", in: head)
                ?? "",
            modified: drafts.last?.modified ?? .distantPast,
            drafts: drafts
        )
    }

    // MARK: - New script (FADE IN:) — a folder with Draft 1 inside

    /// The sample draft — installed exactly once, so the first open is never
    /// an empty desk. Delete it and it stays gone: the flag, not the file,
    /// remembers that it was offered.
    private func installSampleIfNeeded(in folder: URL) {
        let flag = "cutto.sampleInstalled"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let home = folder.appendingPathComponent(Fountain.sampleTitle, isDirectory: true)
        guard !fm.fileExists(atPath: home.path) else {
            UserDefaults.standard.set(true, forKey: flag)
            return
        }
        do {
            try fm.createDirectory(at: home, withIntermediateDirectories: true)
        } catch {
            return   // no flag — try again next scan
        }
        let url = home.appendingPathComponent("Draft 1.fountain")
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
            do {
                try Data(Fountain.sampleScript.utf8).write(to: destination, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if writeError == nil && coordinationError == nil {
            UserDefaults.standard.set(true, forKey: flag)
        }
    }

    func createScript() -> ScriptRef? {
        guard let folder = folderURL else {
            lastError = "Choose a scripts folder first."
            return nil
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        var name = "Untitled"
        var home = folder.appendingPathComponent(name, isDirectory: true)
        var n = 2
        while fm.fileExists(atPath: home.path) {
            name = "Untitled \(n)"
            home = folder.appendingPathComponent(name, isDirectory: true)
            n += 1
        }
        do {
            try fm.createDirectory(at: home, withIntermediateDirectories: true)
        } catch {
            lastError = "Couldn't create the script's folder. \(error.localizedDescription)"
            return nil
        }

        let url = home.appendingPathComponent("Draft 1.fountain")
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinationError) { destination in
            do {
                try Data(Fountain.freshScript.utf8).write(to: destination, options: .atomic)
            } catch {
                writeError = error
            }
        }
        if let failure = (writeError as NSError?) ?? coordinationError {
            lastError = "Couldn't create the script. \(failure.localizedDescription)"
            return nil
        }

        lastError = nil
        refresh()
        return scripts.first { $0.id == home }
            ?? ScriptRef(
                id: home, url: url, folderURL: home, title: name, author: "",
                modified: Date(),
                drafts: [DraftRef(id: url, url: url, number: 1, modified: Date(), isWorking: true)]
            )
    }

    // MARK: - Sealing — nothing is ever lost

    /// Seal the working draft (it becomes read-only history) and copy it forward
    /// as the next draft. A loose file first gains its folder, as Draft 1.
    func sealAndStartNewDraft(_ script: ScriptRef) -> ScriptRef? {
        guard let root = folderURL else { return nil }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default

        let home: URL
        let working: URL
        if let existing = script.folderURL {
            home = existing
            working = script.url
        } else {
            // Give the loose script a home: a folder named after it, the file becomes Draft 1.
            let base = script.url.deletingPathExtension().lastPathComponent
            var candidate = root.appendingPathComponent(base, isDirectory: true)
            var n = 2
            while fm.fileExists(atPath: candidate.path) {
                candidate = root.appendingPathComponent("\(base) \(n)", isDirectory: true)
                n += 1
            }
            do {
                try fm.createDirectory(at: candidate, withIntermediateDirectories: true)
            } catch {
                lastError = "Couldn't make the script's folder. \(error.localizedDescription)"
                return nil
            }
            let destination = candidate.appendingPathComponent("Draft 1.fountain")
            var coordinationError: NSError?
            var moveError: Error?
            NSFileCoordinator().coordinate(
                writingItemAt: script.url, options: .forMoving,
                writingItemAt: destination, options: .forReplacing,
                error: &coordinationError
            ) { from, to in
                do { try fm.moveItem(at: from, to: to) } catch { moveError = error }
            }
            if let failure = (moveError as NSError?) ?? coordinationError {
                lastError = "Couldn't gather the script into a folder. \(failure.localizedDescription)"
                return nil
            }
            home = candidate
            working = destination
        }

        let nextNumber = (script.folderURL == nil ? 1 : script.workingNumber) + 1
        let newDraft = home.appendingPathComponent("Draft \(nextNumber).fountain")
        guard !fm.fileExists(atPath: newDraft.path) else {
            lastError = "Draft \(nextNumber) already exists in \(home.lastPathComponent)."
            return nil
        }
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(
            readingItemAt: working, options: [],
            writingItemAt: newDraft, options: .forReplacing,
            error: &coordinationError
        ) { from, to in
            do { try fm.copyItem(at: from, to: to) } catch { copyError = error }
        }
        if let failure = (copyError as NSError?) ?? coordinationError {
            lastError = "Couldn't start the new draft. \(failure.localizedDescription)"
            return nil
        }

        lastError = nil
        refresh()
        return scripts.first { $0.id == home }
    }

    // MARK: - Helpers

    private static func head(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 4096)) ?? Data()
        return String(data: data, encoding: .utf8) ?? ""
    }

    private static func titlePageValue(_ key: String, in head: String) -> String? {
        for line in head.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if trimmed.lowercased().hasPrefix(key.lowercased() + ":") {
                let value = trimmed.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }
}
