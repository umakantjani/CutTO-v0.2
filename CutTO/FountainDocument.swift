import Foundation
import UniformTypeIdentifiers

extension UTType {
    static var fountain: UTType {
        UTType(importedAs: "org.fountain-format.fountain")
    }
}

enum Fountain {
    static let freshScript = "Title: Untitled\nAuthor: Umakant\n\nFADE IN:\n\n"
}
