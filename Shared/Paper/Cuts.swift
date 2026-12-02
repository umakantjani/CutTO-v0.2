import Foundation

/// A cut: where one printed page ends and the next begins, placed in the
/// writer's own text. The Paginator makes the pages; this only reads off
/// where they break, so an editor's page N is the PDF's page N.
struct PageCut: Equatable {
    /// The first character of the lower page (UTF-16, in the paginated text).
    var location: Int
    /// The lower page's number, as print numbers it: the first cut opens page 2.
    let page: Int
    /// Print sets (MORE) at the foot of the upper page.
    let more: Bool
    /// Print sets these rows — NAME (CONT'D) — at the head of the lower page.
    let contd: [String]
    /// Rows print leaves empty at the foot of the upper page.
    let fill: Int
}

extension Paginator {
    /// The cuts between the script's body pages. The title page is not a
    /// cut: the first falls after page 1 of the body.
    static func cuts(in document: ScriptDocument) -> [PageCut] {
        let body = document.hasTitlePage ? Array(document.pages.dropFirst()) : document.pages
        guard body.count > 1 else { return [] }
        var cuts: [PageCut] = []
        for index in 1..<body.count {
            let upper = body[index - 1], lower = body[index]
            guard let location = lower.first(where: { !$0.ghost && $0.source != nil })?.source else { continue }
            if let last = cuts.last, location <= last.location { continue }
            cuts.append(PageCut(
                location: location,
                page: index + 1,
                more: upper.last?.ghost == true,
                contd: lower.prefix(while: { $0.ghost }).map { $0.text.trimmingCharacters(in: .whitespaces) },
                fill: max(0, linesPerPage - upper.count)
            ))
        }
        return cuts
    }

    static func cuts(in text: String) -> [PageCut] {
        cuts(in: paginate(text))
    }

    /// Rows print leaves empty at the foot of the last page.
    static func lastFill(in document: ScriptDocument) -> Int {
        let body = document.hasTitlePage ? Array(document.pages.dropFirst()) : document.pages
        return max(0, linesPerPage - (body.last?.count ?? 0))
    }
}
