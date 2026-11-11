import SwiftUI

/// The Reel: a script's drafts, walked backward.
/// Sealed drafts open as pages — never as the editor. Nothing is ever lost.
struct ReelView: View {
    let script: ScriptRef
    var onOpenWorking: () -> Void
    var onSeal: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pages: SealedPages?

    var body: some View {
        VStack(spacing: 0) {
            Text("THE REEL")
                .font(.custom("CourierPrime-Regular", size: 10))
                .kerning(1.2)
                .foregroundColor(.chromeSoftColor)
                .padding(.top, 16)
            Text(script.title.uppercased())
                .font(.custom("CourierPrime-Bold", size: 13))
                .kerning(0.5)
                .foregroundColor(.chromeColor)
                .padding(.top, 3)

            List {
                ForEach(Array(script.drafts.reversed())) { draft in
                    Button {
                        tap(draft)
                    } label: {
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(Color(Tokens.revisionLadder[(draft.number - 1) % Tokens.revisionLadder.count]))
                                .frame(width: 12, height: 12)
                                .overlay(Rectangle().strokeBorder(
                                    draft.isWorking ? Color.accentBlue : Color(UIColor(rgb: 0xC9C6BC)),
                                    lineWidth: draft.isWorking ? 1.5 : 1
                                ))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Draft \(draft.number)")
                                    .font(.custom("CourierPrime-Bold", size: 13))
                                    .foregroundColor(.inkColor)
                                Text(draft.isWorking ? "writing" : "sealed — opens as pages")
                                    .font(.system(size: 10))
                                    .foregroundColor(.chromeSoftColor)
                            }
                            Spacer()
                            Text(draft.modified.formatted(.dateTime.day().month()))
                                .font(.system(size: 11))
                                .foregroundColor(.chromeSoftColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            Button {
                dismiss()
                onSeal()
            } label: {
                Text("SEAL DRAFT \(script.workingNumber) · START DRAFT \(script.workingNumber + 1)")
                    .font(.custom("CourierPrime-Regular", size: 11))
                    .kerning(0.5)
                    .foregroundColor(.accentBlue)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity)
                    .overlay(Rectangle().stroke(Color.accentBlue, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(16)
        }
        .background(Color.deskColor.ignoresSafeArea())
        .statusBarHidden(true)
        .sheet(item: $pages) { p in
            PreviewView(text: p.text, title: p.title)
        }
    }

    private func tap(_ draft: DraftRef) {
        if draft.isWorking {
            dismiss()
            onOpenWorking()
        } else {
            let text = (try? String(contentsOf: draft.url, encoding: .utf8)) ?? ""
            pages = SealedPages(title: "\(script.title) — Draft \(draft.number)", text: text)
        }
    }
}

private struct SealedPages: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}
