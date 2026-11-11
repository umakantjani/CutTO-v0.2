import SwiftUI

/// The Scenes tab of the Companion: every slugline in order. Tap to turn the page to it.
struct SceneRail: View {
    let scenes: [SceneMark]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(scenes) { scene in
                    Button {
                        NotificationCenter.default.post(
                            name: .cutToScrollToRange,
                            object: nil,
                            userInfo: ["range": NSValue(range: scene.range)]
                        )
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text("\(scene.number)")
                                .frame(width: 26, alignment: .leading)
                                .foregroundColor(.chromeSoftColor)
                            Text(scene.title)
                                .foregroundColor(.chromeColor)
                                .lineLimit(1)
                        }
                        .font(.custom("CourierPrime-Regular", size: 12))
                        .padding(.vertical, 9)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)

                    Rectangle()
                        .fill(Color.hairlineDeskColor)
                        .frame(height: 1)
                        .padding(.leading, 12)
                }

                if scenes.isEmpty {
                    Text("No scenes yet. Type INT. or EXT. on the page.")
                        .font(.system(size: 12))
                        .foregroundColor(.chromeSoftColor)
                        .padding(16)
                }
            }
        }
        .background(Color.deskRaisedColor)
        .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
    }
}
