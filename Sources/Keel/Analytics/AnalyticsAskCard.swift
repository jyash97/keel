// AnalyticsAskCard.swift
// Layer: UI / Analytics. The one-time card at the top of the Now tab: "Help improve Keel?" with "Share stats"
// and "No thanks". Either button removes it for good (the choice is saved, so it never comes back). Drawn only
// in a build with a PostHog key, only while nobody has decided, only after the introduction. Pure rendering of
// AnalyticsViewModel; both buttons are KeelButtonStyle buttons (they carry their own hit area).
import SwiftUI

struct AnalyticsAskCard: View {
    @ObservedObject var vm: AnalyticsViewModel

    var body: some View {
        if let card = vm.askCard {
            RowGroup {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: Sp.tileGap) {
                        IconTile(systemName: "chart.bar")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.title)
                                .font(Typo.name)
                                .foregroundStyle(Tk.text)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(card.body)
                                .font(Typo.meta)
                                .foregroundStyle(Tk.text2)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Button(card.decline) { vm.answerAsk(share: false) }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                        Button(card.accept) { vm.answerAsk(share: true) }
                            .buttonStyle(KeelButtonStyle(kind: .primary))
                    }
                }
                .padding(Sp.rowH)
            }
        }
    }
}
