import SwiftUI
import UIKit

/// The Reader: the script as a printed draft — title page, true screenplay
/// measures, 55 lines a page, page numbers, bold skeleton. Read-only.
/// The share tools hand over real exports: a PDF at print metrics (a page is
/// a minute) and, with Pro, Final Draft (.fdx) — the day the script leaves
/// for other hands.
struct PreviewView: View {
    let text: String
    let title: String
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var pro = ProStore.shared
    @State private var pdfURL: URL?
    @State private var fdxURL: URL?
    @State private var showPaywall = false

    var body: some View {
        let document = Paginator.paginate(text)
        GeometryReader { geo in
            // The page IS the PDF's page: US Letter (612×792), scaled to the room.
            // The font size comes from the HEIGHT — 55 lines fill the text block
            // exactly — and 61 columns then fit the width with margin to spare.
            let pageWidth = min(geo.size.width - 24, 620)
            let s = pageWidth / 612
            let pageHeight = 792 * s
            let lineRatio = Tokens.script(100).lineHeight / 100
            let fontSize = (660 * s) / (55 * lineRatio)
            ZStack {
                Color.deskColor.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 26) {
                        ForEach(Array(document.pages.enumerated()), id: \.offset) { index, page in
                            let bodyNumber = index - (document.hasTitlePage ? 1 : 0) + 1
                            ZStack(alignment: .topLeading) {
                                Color.paperColor
                                Text(Paginator.attributed(page, size: fontSize))
                                    .font(Font(Tokens.script(fontSize)))
                                    .lineSpacing(0)
                                    .foregroundColor(.inkColor)
                                    .padding(.top, 66 * s)
                                    .padding(.leading, 108 * s)
                                if bodyNumber >= 2 {
                                    Text("\(bodyNumber).")
                                        .font(Font(Tokens.script(fontSize)))
                                        .foregroundColor(.inkSoftColor)
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                        .padding(.top, 36 * s)
                                        .padding(.trailing, 72 * s)
                                }
                            }
                            .frame(width: pageWidth, height: pageHeight)
                            .shadow(color: .black.opacity(0.16), radius: 5, y: 2)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 10) {
                if let pdfURL {
                    ShareLink(item: pdfURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.chromeColor)
                            .frame(width: 34, height: 34)
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Share as PDF")
                }
                if pro.isPro, let fdxURL {
                    ShareLink(item: fdxURL) {
                        fdxGlyph
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Share as Final Draft")
                } else if !pro.isPro {
                    Button {
                        showPaywall = true
                    } label: {
                        fdxGlyph
                    }
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                    .accessibilityLabel("Final Draft export — part of Pro")
                }
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.chromeColor)
                        .frame(width: 34, height: 34)
                }
                .background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.55), lineWidth: 1))
                .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                .accessibilityLabel("Close the Reader")
            }
            .padding(.top, 14)
            .padding(.trailing, 14)
        }
        .onAppear {
            // Reading is paper's job — the keyboard has no business here.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            pdfURL = Maker.pdf(title: title, document: Paginator.paginate(text))
            fdxURL = Maker.fdx(title: title, text: text)
        }
        .sheet(isPresented: $showPaywall) {
            PaywallView(engine: nil)
        }
        .statusBarHidden(true)
    }

    private var fdxGlyph: some View {
        Text("FDX")
            .font(.custom("CourierPrime-Bold", size: 9))
            .kerning(0.5)
            .foregroundColor(.chromeColor)
            .frame(width: 34, height: 34)
    }
}
