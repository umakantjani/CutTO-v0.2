import SwiftUI

/// Two places, like the canvas says: the Stack (a full screen of title pages on the desk),
/// and the editor — Companion | Page split at the hinge when unfolded, the Page alone when folded.
/// The Margin's library tool closes the script and returns to the Stack. No mazes.
struct RootView: View {
    @EnvironmentObject var library: LibraryStore
    @State private var openModel: EditorModel?

    var body: some View {
        ZStack {
            if let model = openModel {
                EditorSplit(model: model) {
                    model.save()
                    model.close()
                    openModel = nil
                    library.refresh()
                }
                .transition(.opacity)
            } else {
                StackView { ref in
                    let model = EditorModel(ref: ref)
                    model.open()
                    withAnimation(.easeOut(duration: 0.2)) { openModel = model }
                }
                .transition(.opacity)
            }
        }
        .tint(.accentBlue)
        // The writer's room has no clock: the system status readouts are hidden
        // throughout the app, and the Margin disc lives where they were.
        .statusBarHidden(true)
    }
}

/// The Spread: our own split, never the system's, so the pane never floats over
/// the paper. Wider than tall → Companion | Page at the hinge. Taller than wide →
/// Companion above the Page (HIG: a split arrangement goes vertical when tall).
/// The Spine (compact width): the Page alone. The Margin's companion tool hides
/// the pane entirely — the whole display for the writer.
struct EditorSplit: View {
    @ObservedObject var model: EditorModel
    var onClose: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontal
    @State private var paneHidden = false

    var body: some View {
        GeometryReader { geo in
            if horizontal == .compact || paneHidden {
                PageContainer(model: model, onLibrary: onClose)
            } else if geo.size.height > geo.size.width {
                VStack(spacing: 0) {
                    CompanionPane(model: model)
                        .frame(height: geo.size.height * 0.42)
                    Rectangle()
                        .fill(Color.hairlineDeskColor)
                        .frame(height: 1)
                        .ignoresSafeArea()
                    PageContainer(model: model, onLibrary: onClose)
                }
            } else {
                HStack(spacing: 0) {
                    CompanionPane(model: model)
                        .frame(width: geo.size.width / 2)
                    Rectangle()
                        .fill(Color.hairlineDeskColor)
                        .frame(width: 1)
                        .ignoresSafeArea()
                    PageContainer(model: model, onLibrary: onClose)
                }
            }
        }
        .animation(.easeOut(duration: 0.24), value: paneHidden)
        .onReceive(NotificationCenter.default.publisher(for: .cutToPaneToggle)) { _ in
            paneHidden.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .cutToRoomOpen)) { _ in
            paneHidden = false
        }
    }
}
