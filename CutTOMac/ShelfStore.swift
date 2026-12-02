import SwiftUI
import AppKit

/// A pinned desk: a folder the writer pointed CutTO at. CutTO only looks.
struct Desk: Identifiable, Equatable {
    let id: URL
    var name: String { id.lastPathComponent }
    var scripts: [ScriptRef] = []
    /// Foreign paper: PDFs lying on the desk. They open in the Reader, never the editor.
    var papers: [URL] = []

    static func == (lhs: Desk, rhs: Desk) -> Bool {
        lhs.id == rhs.id && lhs.scripts == rhs.scripts && lhs.papers == rhs.papers
            && lhs.scripts.map(\.drafts) == rhs.scripts.map(\.drafts)
            && lhs.scripts.map(\.title) == rhs.scripts.map(\.title)
    }
}

/// One row of RECENT: a script, wherever it lives, by its working draft.
struct RecentScript: Identifiable, Equatable {
    let id: URL          // the script's folder on a pinned desk, or the loose file
    let url: URL         // the working draft
    let title: String
    let place: String    // the desk's name, or the loose file's folder
    let date: Date
    let draft: Int
    let loose: Bool
}

/// The Shelf on the Mac: the folders the writer pinned, kept as an array of
/// security-scoped bookmarks. Unpinning never deletes. CutTO never owns a library.
@MainActor
final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()

    @Published private(set) var desks: [Desk] = []
    @Published var lastError: String?
    /// Every script CutTO knows about, newest first — the RECENT tab and
    /// File > Open Recent, always the same list.
    @Published private(set) var recentScripts: [RecentScript] = []

    private let bookmarksKey = "cutto.deskBookmarks"
    private let legacyRecentsKey = "cutto.recentBookmarks"
    private let looseKey = "cutto.recentLoose"
    private let openedKey = "cutto.recentOpened"
    private let removedKey = "cutto.recentRemoved"
    /// Loose files opened on this Mac, each with the bookmark that reopens it.
    private var loose: [LooseFile] = []
    /// What the last look found of each loose file; a file not here is missing.
    private var looseFacts: [URL: LooseFacts] = [:]
    /// When a pinned-desk script was last opened here, by its path.
    private var opened: [String: Date] = [:]
    /// When a pinned-desk script was removed from Recent; it returns when it changes.
    private var removed: [String: Date] = [:]
    private var recentAccess: Set<URL> = []
    private var watchers: [URL: FileWatcher] = [:]
    private var models: [URL: WeakModel] = [:]
    private var refreshTask: Task<Void, Never>?

    private init() {
        restoreRecents()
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
    func pinWithPanel(startingAt folder: URL? = nil) {
        let panel = NSOpenPanel()
        panel.directoryURL = folder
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
        rebuildRecents()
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
        for url in recentAccess { url.stopAccessingSecurityScopedResource() }
    }

    // MARK: - Recent (one store: the RECENT tab and File > Open Recent)

    private struct LooseFile {
        let url: URL
        let bookmark: Data
        var opened: Date
    }

    struct LooseFacts: Equatable {
        let modified: Date
        let title: String
    }

    static let recentDays = 30
    static let recentRows = 50

    /// A loose .fountain was opened: it goes to the top of Recent, with a
    /// security-scoped bookmark so it reopens after a relaunch.
    func noteLoose(_ url: URL) {
        let file = url.standardizedFileURL
        guard file.pathExtension.lowercased() != "pdf" else { return }
        if let index = loose.firstIndex(where: { $0.url == file }) {
            loose[index].opened = Date()
        } else {
            guard let data = try? file.bookmarkData(options: .withSecurityScope,
                                                    includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
            loose.append(LooseFile(url: file, bookmark: data, opened: Date()))
        }
        looseFacts[file] = Self.facts(of: [file])[file]
        storeLoose()
        rebuildRecents()
    }

    /// A script on a pinned desk was opened: it goes to the top of Recent.
    func noteOpened(_ script: ScriptRef) {
        opened[script.id.standardizedFileURL.path] = Date()
        UserDefaults.standard.set(opened, forKey: openedKey)
        rebuildRecents()
    }

    /// Remove from Recent never touches the file. A loose file is forgotten;
    /// a pinned-desk script comes back the next time it changes.
    func removeFromRecent(_ recent: RecentScript) {
        if recent.loose {
            loose.removeAll { $0.url == recent.id }
            storeLoose()
        } else {
            removed[recent.id.standardizedFileURL.path] = Date()
            UserDefaults.standard.set(removed, forKey: removedKey)
        }
        rebuildRecents()
    }

    func clearRecents() {
        for recent in recentScripts { removeFromRecent(recent) }
    }

    private func storeLoose() {
        let stored: [[String: Any]] = loose.map { ["bookmark": $0.bookmark, "opened": $0.opened] }
        UserDefaults.standard.set(stored, forKey: looseKey)
    }

    private func restoreRecents() {
        opened = UserDefaults.standard.dictionary(forKey: openedKey) as? [String: Date] ?? [:]
        removed = UserDefaults.standard.dictionary(forKey: removedKey) as? [String: Date] ?? [:]
        var entries: [(Data, Date)] = (UserDefaults.standard.array(forKey: looseKey) as? [[String: Any]] ?? [])
            .compactMap { entry in
                guard let data = entry["bookmark"] as? Data else { return nil }
                return (data, entry["opened"] as? Date ?? .distantPast)
            }
        // Open Recent's old list joins the one store.
        for data in UserDefaults.standard.array(forKey: legacyRecentsKey) as? [Data] ?? [] {
            entries.append((data, .distantPast))
        }
        UserDefaults.standard.removeObject(forKey: legacyRecentsKey)

        for (data, date) in entries {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            let file = url.standardizedFileURL
            guard file.pathExtension.lowercased() != "pdf", !loose.contains(where: { $0.url == file }) else { continue }
            if url.startAccessingSecurityScopedResource() { recentAccess.insert(url) }
            let fresh = stale ? (try? file.bookmarkData(options: .withSecurityScope,
                                                        includingResourceValuesForKeys: nil, relativeTo: nil)) : nil
            loose.append(LooseFile(url: file, bookmark: fresh ?? data, opened: date))
        }
        storeLoose()
        looseFacts = Self.facts(of: loose.map(\.url))
        rebuildRecents()
    }

    /// Modification time and title of each loose file that is still there.
    private nonisolated static func facts(of files: [URL]) -> [URL: LooseFacts] {
        var found: [URL: LooseFacts] = [:]
        for file in files {
            // Asked of the disk each time: a URL remembers what it was told before.
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            found[file] = LooseFacts(modified: attributes[.modificationDate] as? Date ?? .distantPast,
                                     title: Shelf.title(of: file))
        }
        return found
    }

    /// The list: pinned-desk scripts by modification time (or when opened
    /// here, if later), loose files by last opened or last modified. One
    /// row a script, the last 30 days or 50 rows, missing files left out.
    private func rebuildRecents() {
        var rows: [RecentScript] = []
        var shelved: Set<String> = []
        for desk in desks {
            for script in desk.scripts {
                let path = script.id.standardizedFileURL.path
                for draft in script.drafts { shelved.insert(draft.url.standardizedFileURL.path) }
                let date = max(script.modified, opened[path] ?? .distantPast)
                if let gone = removed[path], date <= gone { continue }
                rows.append(RecentScript(id: script.id, url: script.url, title: script.title, place: desk.name,
                                         date: date, draft: script.workingNumber, loose: false))
            }
        }
        for file in loose where !shelved.contains(file.url.path) {
            guard let facts = looseFacts[file.url] else { continue }      // moved or deleted: it drops off
            rows.append(RecentScript(id: file.url, url: file.url, title: facts.title,
                                     place: file.url.deletingLastPathComponent().lastPathComponent,
                                     date: max(file.opened, facts.modified), draft: 1, loose: true))
        }
        let horizon = Calendar.current.date(byAdding: .day, value: -Self.recentDays, to: Date()) ?? .distantPast
        let list = Array(rows.filter { $0.date >= horizon }.sorted { $0.date > $1.date }.prefix(Self.recentRows))
        if list != recentScripts { recentScripts = list }
    }

    // MARK: - Looking

    /// Scan every desk off the main thread — a folder in iCloud Drive can be slow to answer.
    func refresh() {
        refreshTask?.cancel()
        let folders = desks.map(\.id)
        let files = loose.map(\.url)
        refreshTask = Task { [weak self] in
            let (scanned, facts) = await Task.detached(priority: .userInitiated) {
                (folders.map { ($0, Shelf.scan($0), Self.papers(in: $0)) }, Self.facts(of: files))
            }.value
            guard !Task.isCancelled, let self else { return }
            // Only the files this look covered; one opened meanwhile keeps its facts.
            for file in files { self.looseFacts[file] = facts[file] }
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
        apply([(folder, Shelf.scan(folder), Self.papers(in: folder))])
    }

    private nonisolated static func papers(in folder: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return items.filter { $0.pathExtension.lowercased() == "pdf" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private func apply(_ scanned: [(URL, [ScriptRef], [URL])]) {
        var next = desks
        for (folder, scripts, papers) in scanned {
            if let index = next.firstIndex(where: { $0.id == folder }) {
                next[index].scripts = scripts
                next[index].papers = papers
            }
        }
        if next != desks { desks = next }
        rebuildRecents()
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
}
