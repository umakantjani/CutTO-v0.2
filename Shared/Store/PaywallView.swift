import SwiftUI

/// The honest paywall — a decision aid, not a pitch. It appears only after
/// the ten free asks are spent, and it shows outputs from those asks, so the
/// writer decides from their own evidence. NOT NOW weighs the same as ENABLE.
/// No countdowns, no crossed-out prices, no nagging after a pass.
struct PaywallView: View {
    /// The table's engine, when the paywall rises from the Room — its sessions
    /// fill the samples section. From the Reader (the .fdx door) there is no
    /// table at hand, so the samples simply explain themselves.
    var engine: RoomEngine?
    @ObservedObject private var pro = ProStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.deskColor.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("TABLE READ")
                        .font(.custom("CourierPrime-Bold", size: 19))
                        .kerning(1)
                        .foregroundColor(.inkColor)
                    Text("A story editor behind the hinge. It reads the scene under your caret and talks like a colleague who has read it twice.")
                        .font(.system(size: 12))
                        .foregroundColor(.chromeColor)
                        .padding(.top, 6)

                    fact("WHAT IT DOES",
                         "Pitches three turns for the scene. Answers your notes. Proposes beats that land as blue ink — ✓ dries them, ✕ lifts them.")
                    fact("WHAT IT NEVER DOES",
                         "Writes in black. Prints. Sends a page anywhere you didn't choose.")
                    fact("WHAT IT COSTS AFTER THIS",
                         "The Claude chair runs on your own Anthropic key — usage bills to you, typically under a cent an ask. The house chair is free, on-device, and works on a plane.")
                    fact("WHAT PRO INCLUDES",
                         "Table Read, and the Maker's Final Draft (.fdx) export — one purchase covers both. No second purchase, ever.")
                    fact("IF YOU PASS",
                         "Everything else in CutTO stays yours, forever. No nagging.")

                    samples

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(pro.priceText)
                            .font(.custom("CourierPrime-Bold", size: 17))
                            .foregroundColor(.inkColor)
                        Text("once · no subscription · Family Sharing on")
                            .font(.system(size: 11))
                            .foregroundColor(.chromeSoftColor)
                    }
                    .padding(.top, 18)

                    HStack(spacing: 8) {
                        Button {
                            Task { await pro.purchase() }
                        } label: {
                            Text(pro.purchasing ? "ENABLING…" : "ENABLE TABLE READ")
                                .font(.system(size: 11, weight: .medium))
                                .kerning(0.8)
                                .foregroundColor(.paperColor)
                                .padding(.vertical, 9)
                                .padding(.horizontal, 16)
                                .background(Color.accentBlue)
                        }
                        .buttonStyle(.plain)
                        .disabled(pro.purchasing)
                        Button {
                            dismiss()
                        } label: {
                            Text("NOT NOW")
                                .font(.system(size: 11, weight: .medium))
                                .kerning(0.8)
                                .foregroundColor(.chromeColor)
                                .padding(.vertical, 9)
                                .padding(.horizontal, 16)
                                .overlay(Rectangle().stroke(Color.hairlineDeskColor, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 10)

                    Button {
                        Task { await pro.restore() }
                    } label: {
                        Text("Restore purchase")
                            .font(.system(size: 10))
                            .underline()
                            .foregroundColor(.chromeSoftColor)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)

                    if let error = pro.lastError {
                        Text(error)
                            .font(.system(size: 10))
                            .foregroundColor(.chromeSoftColor)
                            .padding(.top, 6)
                    }

                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(Color(Tokens.revBluePaper))
                            .frame(width: 7, height: 7)
                            .overlay(Rectangle().strokeBorder(Color.accentBlue, lineWidth: 1.5))
                        Text(trialLine)
                            .font(.custom("CourierPrime-Regular", size: 10.5))
                            .foregroundColor(.chromeColor)
                    }
                    .padding(.top, 16)
                }
                .padding(22)
                .background(Color.paperColor)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                .padding(18)
            }
        }
        .onChange(of: pro.isPro) { _, owned in
            if owned { dismiss() }
        }
        #if os(iOS)
        .statusBarHidden(true)
        #else
        .frame(width: 460, height: 640)
        #endif
    }

    private func fact(_ label: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 9))
                .kerning(1)
                .foregroundColor(Color(PlatformColor(rgb: 0x8A877C)))
            Text(body)
                .font(.custom("CourierPrime-Regular", size: 11.5))
                .foregroundColor(.inkColor)
        }
        .padding(.top, 14)
    }

    // MARK: - Real outputs from the writer's own free asks

    @ViewBuilder
    private var samples: some View {
        let pitches = engine?.session.messages.reversed().first(where: { ($0.pitches?.isEmpty == false) })?.pitches
        let proposal = engine?.session.messages.reversed().first(where: { $0.proposal != nil })?.proposal

        VStack(alignment: .leading, spacing: 8) {
            Text("FROM YOUR FREE ASKS — REAL OUTPUTS, NOT MOCKUPS")
                .font(.system(size: 9))
                .kerning(1)
                .foregroundColor(Color(PlatformColor(rgb: 0x8A877C)))

            if pitches == nil && proposal == nil {
                Text("Your free asks fill this space with real outputs from your own script. If they aren't worth having, don't pay.")
                    .font(.custom("CourierPrime-Regular", size: 11))
                    .foregroundColor(.inkSoftColor)
            }
            if let pitches {
                VStack(alignment: .leading, spacing: 5) {
                    Text("THREE TURNS")
                        .font(.custom("CourierPrime-Regular", size: 9))
                        .kerning(1)
                        .foregroundColor(.inkSoftColor)
                    ForEach(Array(pitches.prefix(3).enumerated()), id: \.offset) { index, pitch in
                        HStack(alignment: .top, spacing: 6) {
                            Text("\(index + 1).")
                                .font(.custom("CourierPrime-Regular", size: 10.5))
                                .foregroundColor(.inkSoftColor)
                            Text(pitch)
                                .font(.custom("CourierPrime-Regular", size: 10.5))
                                .foregroundColor(.inkColor)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(Rectangle().stroke(Color(Tokens.paperHairline), lineWidth: 1))
            }
            if let proposal {
                VStack(alignment: .leading, spacing: 5) {
                    Text("A PROPOSAL, STILL BLUE")
                        .font(.custom("CourierPrime-Regular", size: 9))
                        .kerning(1)
                        .foregroundColor(.inkSoftColor)
                    Text(proposal)
                        .font(.custom("CourierPrime-Regular", size: 10.5))
                        .foregroundColor(.accentBlue)
                    Text("Only your hand commits black ink — the purchase changes nothing about who owns the pages.")
                        .font(.system(size: 9))
                        .foregroundColor(.chromeSoftColor)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(Rectangle().stroke(Color(Tokens.paperHairline), lineWidth: 1))
            }
        }
        .padding(.top, 16)
    }

    private var trialLine: String {
        if pro.asksLeft == 0 {
            return "Ten asks were free. You have used ten. The decision is yours now — either way, back to the page."
        }
        return "\(pro.asksUsed) of 10 free asks used so far. Keep going — decide later."
    }
}
