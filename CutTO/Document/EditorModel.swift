import SwiftUI
import UIKit

/// UIDocument keeps the file coordinated and autosaved (iCloud-safe);
/// EditorModel is the observable face the views bind to.
final class FountainUIDocument: UIDocument {
    var text: String = ""

    override func contents(forType typeName: String) throws -> Any {
        Data(text.utf8)
    }

    override func load(fromContents contents: Any, ofType typeName: String?) throws {
        guard let data = contents as? Data else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }
}

@MainActor
final class EditorModel: ObservableObject, Identifiable {
    let id: URL
    let url: URL
    let displayTitle: String
    let draftCount: Int
    /// The Room's sidecar — sessions live beside the script, never inside the Fountain.
    let roomURL: URL

    @Published var text: String = ""
    @Published var scenes: [SceneMark] = []
    @Published var isLoaded = false

    private let document: FountainUIDocument
    private var opening = false

    init(ref: ScriptRef) {
        self.id = ref.url
        self.url = ref.url
        self.displayTitle = ref.title
        self.draftCount = ref.draftCount
        if let folder = ref.folderURL {
            self.roomURL = folder.appendingPathComponent("Script.room")
        } else {
            self.roomURL = ref.url.deletingPathExtension().appendingPathExtension("room")
        }
        self.document = FountainUIDocument(fileURL: ref.url)
    }

    func open() {
        guard !isLoaded, !opening else { return }
        opening = true
        document.open { [weak self] success in
            guard let self else { return }
            Task { @MainActor in
                self.opening = false
                if success {
                    self.text = self.document.text
                    self.isLoaded = true
                }
            }
        }
    }

    /// Call whenever the view-layer text changes.
    func textEdited(_ newText: String) {
        guard newText != document.text else { return }
        text = newText
        document.text = newText
        document.updateChangeCount(.done)
    }

    /// Replace the whole text programmatically (CROW pinning etc.).
    func replaceText(_ newText: String) {
        text = newText
        document.text = newText
        document.updateChangeCount(.done)
    }

    func save() {
        guard isLoaded else { return }
        document.autosave(completionHandler: nil)
    }

    func close() {
        document.close(completionHandler: nil)
    }
}
