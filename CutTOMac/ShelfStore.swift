import SwiftUI
import AppKit

/// A pinned desk: a folder the writer pointed CutTO at. CutTO only looks.
struct Desk: Identifiable, Equatable {
    let id: URL
    var name: String { id.lastPathComponent }
    var scripts: [ScriptRef] = []

    static func == (lhs: Desk, rhs: Desk) -> Bool {
        lhs.id == rhs.id && lhs.scripts == rhs.scripts
            && lhs.scripts.map(\.drafts) == rhs.scripts.map(\.drafts)
            && lhs.scripts.map(\.title) == rhs.scripts.map(\.title)
    }
}

/// The Shelf on the Mac: the folders the writer pinned, kept as an array of
/// security-scoped bookmarks. Unpinning never deletes. CutTO never owns a library.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    @Published private(set) var desks: [Desk] = []
    @Published var lastError: String?

    private let bookmarksKey = "cutto.deskBookmarks"
    private var watchers: [URL: FileWatcher] = [:]
    private var models: [URL: WeakModel] = [:]
    private var refreshTask: Task<Void, Never>?

    private init() {
        restore()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.shutDown() }
        }
    }

    // MARK: - Pinning

    /// NSOpenPanel → a security-scoped bookmark, appended to the array.
    func pinWithPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Pin"
        panel.message = "Pin a folder of scripts. CutTO only looks at it — the files stay yours."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        pin(url)
    }

    func pin(_ url: URL) {
        let folder = url.standardizedFileURL
        guard !desks.contains(where: { $0.id == folder }) else { return }
        do {
            let data = try folder.bookmarkData(options: .withSecurityScope,
                                               includingResourceValuesForKeys: nil, relativeTo: nil)
            var stored = storedBookmarks()
            stored.append(data)
            UserDefaults.standard.set(stored, forKey: bookmarksKey)
        } catch {
            lastError = "Couldn't pin \(folder.lastPathComponent). \(error.localizedDescription)"
            return
        }
        lastError = nil
        open(folder)
        refresh()
    }

    /// Unpinning forgets the folder. Nothing in it is touched.
    func unpin(_ desk: Desk) {
        var kept: [Data] = []
        for data in storedBookmarks() {
            var stale = false
            let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                               relativeTo: nil, bookmarkDataIsStale: &stale)
            if url?.standardizedFileURL != desk.id { kept.append(data) }
        }
        UserDefaults.standard.set(kept, forKey: bookmarksKey)
        close(desk.id)
        desks.removeAll { $0.id == desk.id }
    }

    private func storedBookmarks() -> [Data] {
        UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
    }

    private func restore() {
        var refreshed: [Data] = []
        for data in storedBookmarks() {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else {
                continue   // the folder is gone; the pin goes with it
            }
            let folder = url.standardizedFileURL
            open(folder)
            if stale, let fresh = try? folder.bookmarkData(options: .withSecurityScope,
                                                           includingResourceValuesForKeys: nil, relativeTo: nil) {
                refreshed.append(fresh)
            } else {
                refreshed.append(data)
            }
        }
        UserDefaults.standard.set(refreshed, forKey: bookmarksKey)
        refresh()
    }

    /// Start access, start watching. Balanced by close(_:).
    private func open(_ folder: URL) {
        guard watchers[folder] == nil else { return }
        let scoped = folder.startAccessingSecurityScopedResource()
        let watcher = FileWatcher(url: folder, scoped: scoped) { [weak self] in
            Task { @MainActor in self?.refreshSoon() }
        }
        watchers[folder] = watcher
        desks.append(Desk(id: folder))
    }

    private func close(_ folder: URL) {
        guard let watcher = watchers.removeValue(forKey: folder) else { return }
        watcher.stop()
        if watcher.scoped { folder.stopAccessingSecurityScopedResource() }
    }

    private func shutDown() {
        for model in models.values { model.value?.saveNow() }
        for folder in Array(watchers.keys) { close(folder) }
    }

    // MARK: - Looking

    /// Scan every desk off the main thread — a folder in iCloud Drive can be slow to answer.
    func refresh() {
        refreshTask?.cancel()
        let folders = desks.map(\.id)
        refreshTask = Task { [weak self] in
            let scanned = await Task.detached(priority: .userInitiated) {
                folders.map { ($0, Shelf.scan($0)) }
            }.value
            guard !Task.isCancelled, let self else { return }
            self.apply(scanned)
        }
    }

    private func refreshSoon() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func refreshNow(_ folder: URL) {
        apply([(folder, Shelf.scan(folder))])
    }

    private func apply(_ scanned: [(URL, [ScriptRef])]) {
        var next = desks
        for (folder, scripts) in scanned {
            if let index = next.firstIndex(where: { $0.id == folder }) { next[index].scripts = scripts }
        }
        if next != desks { desks = next }
    }

    func desk(holding script: ScriptRef) -> Desk? {
        desks.first { $0.scripts.contains { $0.id == script.id } }
    }

    /// Looked up by path: the same folder can arrive spelled two ways
    /// (a trailing slash, /private/tmp for /tmp), and it is still one script.
    func script(withID id: URL) -> ScriptRef? {
        let path = id.standardizedFileURL.path
        for desk in desks {
            if let script = desk.scripts.first(where: { $0.id.standardizedFileURL.path == path }) { return script }
        }
        return nil
    }

    /// Every script on the Shelf, in the order the sidebar shows them.
    var allScripts: [ScriptRef] { desks.flatMap(\.scripts) }

    // MARK: - FADE IN: and sealing

    func createScript(in desk: Desk) -> ScriptRef? {
        do {
            let made = try Shelf.createScript(in: desk.id)
            lastError = nil
            refreshNow(desk.id)
            return script(withID: made.home)
        } catch {
            lastError = (error as? ShelfError)?.message ?? error.localizedDescription
            return nil
        }
    }

    /// Seal the working draft and hand out the next colour.
    func seal(_ script: ScriptRef) -> ScriptRef? {
        guard let desk = desk(holding: script) else {
            lastError = "Pin the folder this script lives in to seal it."
            return nil
        }
        models[script.url]?.value?.saveNow()
        do {
            let home = try Shelf.sealAndStartNewDraft(script, root: desk.id)
            lastError = nil
            refreshNow(desk.id)
            return self.script(withID: home)
        } catch {
            lastError = (error as? ShelfError)?.message ?? error.localizedDescription
            return nil
        }
    }

    // MARK: - Open pages

    /// One file, one model — however many windows look at it.
    func model(for url: URL) -> ScriptModel {
        if let existing = models[url]?.value { return existing }
        let model = ScriptModel(url: url)
        models = models.filter { $0.value.value != nil }
        models[url] = WeakModel(value: model)
        return model
    }

    private struct WeakModel {
        weak var value: ScriptModel?
    }
}

/// Watches a file or folder for changes made by anyone else — the Duo
/// through iCloud Drive, Finder, another editor.
final class FileWatcher: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue.main
    let scoped: Bool
    private let onChange: () -> Void

    init(url: URL, scoped: Bool = false, onChange: @escaping () -> Void) {
        self.presentedItemURL = url
        self.scoped = scoped
        self.onChange = onChange
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() {
        NSFileCoordinator.removeFilePresenter(self)
    }

    func presentedItemDidChange() { onChange() }
    func presentedSubitemDidChange(at url: URL) { onChange() }
    func presentedSubitemDidAppear(at url: URL) { onChange() }
    func accommodatePresentedSubitemDeletion(at url: URL, completionHandler: @escaping (Error?) -> Void) {
        completionHandler(nil)
        onChange()
    }
}

extension Tokens {
    /// The revision ladder by name, in production order.
    static let revisionNames = ["White", "Blue", "Pink", "Yellow", "Green", "Goldenrod"]

    static func revisionName(draft number: Int) -> String {
        revisionNames[(max(1, number) - 1) % revisionNames.count]
    }

    static func revisionColor(draft number: Int) -> NSColor {
        revisionLadder[(max(1, number) - 1) % revisionLadder.count]
    }
}
