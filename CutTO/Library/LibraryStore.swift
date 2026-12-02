import SwiftUI
import Foundation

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
        let scoped = folder.startAccessingSecurityScopedResource()
        Shelf.installSampleIfNeeded(in: folder)
        if scoped { folder.stopAccessingSecurityScopedResource() }
        scripts = Shelf.scan(folder)
    }

    // MARK: - New script (FADE IN:) — a folder with Draft 1 inside

    func createScript() -> ScriptRef? {
        guard let folder = folderURL else {
            lastError = "Choose a scripts folder first."
            return nil
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }

        do {
            let made = try Shelf.createScript(in: folder)
            lastError = nil
            refresh()
            return scripts.first { $0.id == made.home }
                ?? ScriptRef(
                    id: made.home, url: made.draft, folderURL: made.home, title: made.name, author: "",
                    modified: Date(),
                    drafts: [DraftRef(id: made.draft, url: made.draft, number: 1, modified: Date(), isWorking: true)]
                )
        } catch {
            lastError = (error as? ShelfError)?.message ?? error.localizedDescription
            return nil
        }
    }

    // MARK: - Sealing — nothing is ever lost

    /// Seal the working draft (it becomes read-only history) and copy it forward
    /// as the next draft. A loose file first gains its folder, as Draft 1.
    func sealAndStartNewDraft(_ script: ScriptRef) -> ScriptRef? {
        guard let root = folderURL else { return nil }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }

        do {
            let home = try Shelf.sealAndStartNewDraft(script, root: root)
            lastError = nil
            refresh()
            return scripts.first { $0.id == home }
        } catch {
            lastError = (error as? ShelfError)?.message ?? error.localizedDescription
            return nil
        }
    }
}
