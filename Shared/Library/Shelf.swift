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

/// A Shelf operation that didn't happen, in words fit for the writer.
struct ShelfError: Error {
    let message: String
}

/// The Shelf's file work — scan a folder, start a script, seal a draft —
/// with no state of its own. Both targets look at folders through this;
/// which folders, and how they are remembered, is each platform's business.
/// Callers hold any security scope the folder needs.
enum Shelf {

    // MARK: - Scanning

    /// Every script in a folder, newest first. Unreadable folders are empty.
    static func scan(_ folder: URL) -> [ScriptRef] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let items = try? fm.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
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
        return found.sorted { $0.modified > $1.modified }
    }

    private static func scriptFromFolder(_ folder: URL) -> ScriptRef? {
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

    // MARK: - The sample

    /// The sample draft — installed exactly once, so the first open is never
    /// an empty desk. Delete it and it stays gone: the flag, not the file,
    /// remembers that it was offered.
    static func installSampleIfNeeded(in folder: URL) {
        let flag = "cutto.sampleInstalled"
        guard !UserDefaults.standard.bool(forKey: flag) else { return }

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

    // MARK: - New script (FADE IN:) — a folder with Draft 1 inside

    /// Returns the new script's folder, its first draft, and its name.
    static func createScript(in folder: URL) throws -> (home: URL, draft: URL, name: String) {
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
            throw ShelfError(message: "Couldn't create the script's folder. \(error.localizedDescription)")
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
            throw ShelfError(message: "Couldn't create the script. \(failure.localizedDescription)")
        }
        return (home, url, name)
    }

    // MARK: - Sealing — nothing is ever lost

    /// Seal the working draft (it becomes read-only history) and copy it forward
    /// as the next draft. A loose file first gains its folder, as Draft 1.
    /// Returns the script's folder.
    static func sealAndStartNewDraft(_ script: ScriptRef, root: URL) throws -> URL {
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
                throw ShelfError(message: "Couldn't make the script's folder. \(error.localizedDescription)")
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
                throw ShelfError(message: "Couldn't gather the script into a folder. \(failure.localizedDescription)")
            }
            home = candidate
            working = destination
        }

        let nextNumber = (script.folderURL == nil ? 1 : script.workingNumber) + 1
        let newDraft = home.appendingPathComponent("Draft \(nextNumber).fountain")
        guard !fm.fileExists(atPath: newDraft.path) else {
            throw ShelfError(message: "Draft \(nextNumber) already exists in \(home.lastPathComponent).")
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
            throw ShelfError(message: "Couldn't start the new draft. \(failure.localizedDescription)")
        }
        return home
    }

    // MARK: - Helpers

    /// A script file's title: its title page's, else its file name.
    static func title(of file: URL) -> String {
        titlePageValue("Title", in: head(of: file)) ?? file.deletingPathExtension().lastPathComponent
    }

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
