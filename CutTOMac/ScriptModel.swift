import SwiftUI

/// One .fountain file, open on the desk: coordinated reads and writes,
/// autosave once the keys go quiet, and an eye on the file for changes
/// arriving from elsewhere. The file is the whole truth; this is its face.
@MainActor
final class ScriptModel: ObservableObject {
    let url: URL

    @Published var text = "" {
        didSet { if isLoaded, !applyingFile { edited() } }
    }
    @Published private(set) var isLoaded = false
    @Published private(set) var savedAt: Date?
    @Published private(set) var problem: String?
    /// The file changed elsewhere while this page had unsaved edits.
    /// Last writer wins — but never silently.
    @Published private(set) var contested = false

    private var dirty = false
    private var applyingFile = false
    private var saveTask: Task<Void, Never>?
    private var watcher: FileWatcher?

    init(url: URL) {
        self.url = url
        load()
        watcher = FileWatcher(url: url) { [weak self] in
            Task { @MainActor in self?.fileChangedElsewhere() }
        }
    }

    deinit {
        watcher?.stop()
    }

    // MARK: - Reading

    private func load() {
        let url = url
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Self.read(url) }.value
            guard let self else { return }
            switch result {
            case .success(let contents):
                self.apply(contents)
                self.isLoaded = true
                self.problem = nil
            case .failure(let error):
                self.problem = "Couldn't open the script. \(error.localizedDescription)"
            }
        }
    }

    /// The file changed under us. If nothing here is unsaved, take it;
    /// if the writer is mid-sentence, their page wins at the next save.
    private func fileChangedElsewhere() {
        guard isLoaded else { return }
        guard !dirty else {
            contested = true
            return
        }
        let url = url
        Task { [weak self] in
            let result = await Task.detached { Self.read(url) }.value
            guard let self, !self.dirty, case .success(let contents) = result, contents != self.text else { return }
            self.apply(contents)
        }
    }

    private func apply(_ contents: String) {
        applyingFile = true
        text = contents
        applyingFile = false
    }

    private nonisolated static func read(_ url: URL) -> Result<String, Error> {
        var coordinationError: NSError?
        var result: Result<String, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { source in
            do {
                let data = try Data(contentsOf: source)
                result = .success(String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1)
                    ?? "")
            } catch {
                result = .failure(error)
            }
        }
        if let coordinationError { return .failure(coordinationError) }
        return result
    }

    // MARK: - Writing

    private func edited() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Write the page to its file now. Safe to call when nothing changed.
    func saveNow() {
        saveTask?.cancel()
        guard isLoaded else { return }
        guard dirty else {
            if savedAt == nil { savedAt = Date() }   // ⌘S on a clean page is still a fact
            return
        }
        let data = Data(text.utf8)
        var coordinationError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: watcher).coordinate(
            writingItemAt: url, options: [], error: &coordinationError
        ) { destination in
            do {
                try data.write(to: destination, options: .atomic)
            } catch {
                // A lone file opened from Finder has no room beside it for
                // an atomic swap inside the sandbox — write it in place.
                do { try data.write(to: destination) } catch { writeError = error }
            }
        }
        if let failure = (writeError as NSError?) ?? coordinationError {
            problem = "Couldn't save. \(failure.localizedDescription)"
        } else {
            dirty = false
            contested = false
            savedAt = Date()
            problem = nil
        }
    }
}
