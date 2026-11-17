// UsageBars.swift
// Layer: UI / DesignSystem. The daily usage chart: 14 bars, one per day, each the share of the weekly
// limit used that day. Hand-drawn from plain shapes (no Swift Charts, so no extra framework in memory),
// fixed size, no GeometryReader. The one motion: a bar whose number changes (today's, as the day goes on), or every
// bar when the scale changes, glides to its new height in 250 ms (Motion.open; instant with Reduce Motion, never on
// first appear). Nothing else in the chart animates, whatever animation the screen around it runs.
//
// Reading it:
//   - bar height = points of the weekly limit used that day; the scale is 0 ... max(20, the tallest bar or
//     the pace line, rounded up to 5), so a quiet week is not stretched to look busy;
//   - bars are neutral grey (colour is only for meaning); the account colour is only the legend dot;
//   - today's bar is outlined: the day is not over;
//   - a day Keel did not read is a one-point tick on the baseline, not a zero;
//   - a small dot above a bar: the 5-hour limit passed 90% that day;
//   - the dashed line is the even pace: points per day that would use exactly what is left by the reset;
//   - the letters under the bars are the weekdays (every other day in the compact size).
// The headline sentence ("58% of week used · on pace") is NOT drawn here: the screen places it.
// Accessibility: one element that reads "Last 14 days: Monday 18 percent, ...".
import SwiftUI

struct UsageBars: View {
    let model: UsageChartModel
    /// 48 pt tall bars and every other weekday letter, or 96 pt and all of them.
    var compact: Bool = true
    /// The account's colour dot and name above the bars. Turn off when the screen already names the account.
    var showsLegend: Bool = true
    /// The width of the bars, fixed (a 348 pt panel has room for the default).
    var totalWidth: CGFloat = 300
    // Not private: a private property would make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private let dotLane: CGFloat = 7
    private let barGap: CGFloat = 4

    private var plotHeight: CGFloat { compact ? 48 : 96 }
    private var slot: CGFloat { totalWidth / CGFloat(max(model.bars.count, 1)) }
    private var barWidth: CGFloat { max(slot - barGap, 2) }

    /// The top of the scale: at least 20 points, the tallest bar or the pace line rounded up to 5.
    private var yMax: Double {
        let tallest = model.bars.filter { $0.hasReading }.map { $0.percent }.max() ?? 0
        let top = max(tallest, model.paceLine ?? 0)
        return max(20, (top / 5).rounded(.up) * 5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsLegend { legend }
            ZStack(alignment: .bottomLeading) {
                Rectangle()
                    .fill(Tk.line)
                    .frame(width: totalWidth, height: 1)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(model.bars) { bar in
                        column(bar)
                    }
                }
                paceLine
            }
            .frame(width: totalWidth, height: plotHeight + dotLane, alignment: .bottomLeading)
            HStack(spacing: 0) {
                ForEach(Array(model.bars.enumerated()), id: \.element.id) { index, bar in
                    weekdayLetter(bar, index: index)
                }
            }
            .frame(width: totalWidth, alignment: .leading)
        }
        .frame(width: totalWidth, alignment: .leading)
        // No animation from outside (a tab crossfade, a list change); a bar's own height change is animated below.
        .transaction { $0.animation = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.accessibilitySummary)
    }

    // MARK: - Parts

    private var legend: some View {
        HStack(spacing: 6) {
            if model.isCodex {
                HollowDot()
            } else {
                StatusDot(color: Tk.profileColor(model.colorIndex))
            }
            Text(model.accountName)
                .font(Typo.label)
                .foregroundStyle(Tk.text2)
                .lineLimit(1)
        }
    }

    private func column(_ bar: UsageDayBar) -> some View {
        VStack(spacing: 2) {
            if bar.hit5hLimit {
                Circle()
                    .fill(Tk.text2)
                    .frame(width: 5, height: 5)
            }
            barShape(bar)
        }
        .frame(width: slot, height: plotHeight + dotLane, alignment: .bottom)
    }

    @ViewBuilder
    private func barShape(_ bar: UsageDayBar) -> some View {
        if !bar.hasReading {
            Rectangle()
                .fill(Tk.text3.opacity(0.4))
                .frame(width: barWidth, height: 1)
        } else if bar.isToday {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(Tk.text2, lineWidth: 1)
                .frame(width: barWidth, height: barHeight(bar))
                // Keyed on the bar's share of the scale: a new number or a new scale glides, "Last 14 days"
                // (a taller chart, same shares) does not.
                .animation(reduceMotion ? nil : Motion.open, value: barShare(bar))
        } else {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Tk.text3)
                .frame(width: barWidth, height: barHeight(bar))
                // Keyed on the bar's share of the scale: a new number or a new scale glides, "Last 14 days"
                // (a taller chart, same shares) does not.
                .animation(reduceMotion ? nil : Motion.open, value: barShare(bar))
        }
    }

    /// Height of a bar that has a reading: in proportion, never under 2 pt so a quiet day is still seen.
    private func barHeight(_ bar: UsageDayBar) -> CGFloat {
        max(CGFloat(barShare(bar)) * plotHeight, 2)
    }

    /// The bar's share of the scale, 0 ... 1.
    private func barShare(_ bar: UsageDayBar) -> Double {
        min(max(bar.percent, 0), yMax) / yMax
    }

    @ViewBuilder
    private var paceLine: some View {
        if let pace = model.paceLine, pace > 0 {
            let y = plotHeight - CGFloat(min(pace, yMax) / yMax) * plotHeight
            Path { path in
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: totalWidth, y: y))
            }
            .stroke(Tk.text2, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .frame(width: totalWidth, height: plotHeight)
        }
    }

    private func weekdayLetter(_ bar: UsageDayBar, index: Int) -> some View {
        // Compact: today's letter and every other one going back; expanded: all of them.
        let shown = !compact || (model.bars.count - 1 - index) % 2 == 0
        let calendar = Calendar.current
        let symbols = calendar.veryShortWeekdaySymbols
        let weekday = min(max(calendar.component(.weekday, from: bar.day) - 1, 0), max(symbols.count - 1, 0))
        return Text(shown && !symbols.isEmpty ? symbols[weekday] : " ")
            .font(Typo.caption)
            .foregroundStyle(Tk.text3)
            .frame(width: slot)
    }
}

/// Shown instead of the chart when no account has a reading yet.
struct EmptyUsageNote: View {
    var body: some View {
        Text("Daily usage starts today. Keel keeps 14 days on this Mac.")
            .font(Typo.meta)
            .foregroundStyle(Tk.text2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}
