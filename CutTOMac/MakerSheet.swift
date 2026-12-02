import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The Maker: the day the script leaves for other hands. A PDF at print
/// metrics, Final Draft (.fdx), and exactly one field — the Stamp.
struct MakerSheet: View {
    let title: String
    let text: String
    /// Writes the stamp back to the working draft; nil for a sealed draft.
    var onStamp: ((String) -> Void)?
    /// States the outcome in the status strip.
    var onFact: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var stamp = ""
    @ObservedObject private var pro = ProStore.shared
    @State private var showPaywall = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("THE MAKER")
                .font(.system(size: 10, weight: .semibold))
                .kerning(1.0)
                .foregroundStyle(Color.chromeSoftColor)

            VStack(alignment: .leading, spacing: 5) {
                Text("Stamp this draft")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.chromeColor)
                TextField("", text: $stamp)
                    .textFieldStyle(.roundedBorder)
                    .disabled(onStamp == nil)
                    .onSubmit(commitStamp)
                Text(onStamp == nil
                     ? "A sealed draft keeps the stamp it was sealed with."
                     : "Printed across every page, beneath the text. Empty lifts it.")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.chromeSoftColor)
            }

            HStack(spacing: 8) {
                Button("PDF") { export(pdf: true) }
                    .keyboardShortcut(.defaultAction)
                // Final Draft is part of Pro. Without it the button opens the
                // honest sheet; the PDF is always free.
                Button("Final Draft (.fdx)") {
                    if pro.isPro { export(pdf: false) } else { showPaywall = true }
                }
                .accessibilityLabel(pro.isPro ? "Final Draft export" : "Final Draft export — part of Pro")
                Spacer()
                Button("Done") {
                    commitStamp()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(Color.deskRaisedColor)
        .onAppear { stamp = FountainStamp.value(in: text) ?? "" }
        .sheet(isPresented: $showPaywall) {
            PaywallView(engine: nil)
        }
    }

    /// The text as it will leave: with the stamp as the field now reads.
    private var stampedText: String {
        guard onStamp != nil else { return text }
        return FountainStamp.setting(stamp, in: text, title: title)
    }

    private func commitStamp() {
        guard let onStamp, (FountainStamp.value(in: text) ?? "") != stamp.trimmingCharacters(in: .whitespaces) else { return }
        onStamp(stamp)
    }

    private func export(pdf: Bool) {
        commitStamp()
        let outgoing = stampedText
        let safeName = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)

        let panel = NSSavePanel()
        panel.nameFieldStringValue = (safeName.isEmpty ? "Script" : safeName) + (pdf ? ".pdf" : ".fdx")
        panel.allowedContentTypes = [pdf ? .pdf : (UTType(filenameExtension: "fdx") ?? .xml)]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let document = Paginator.paginate(outgoing)
        let data: Data? = pdf
            ? Maker.pdfData(document: document, stamp: FountainStamp.value(in: outgoing))
            : Maker.fdxDocument(title: title, text: outgoing).data(using: .utf8)
        do {
            guard let data else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: url, options: .atomic)
            let pages = document.pages.count
            onFact("Exported. \(pages) \(pages == 1 ? "page" : "pages").")
            dismiss()
        } catch {
            onFact("Couldn't export. \(error.localizedDescription)")
        }
    }
}
