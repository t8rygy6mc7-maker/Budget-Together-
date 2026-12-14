import SwiftUI

struct StatsHeading: View {
    let title: LocalizedStringResource
    @ScaledMetric(relativeTo: .title) private var size: CGFloat = 27

    var body: some View {
        Text(title)
            .font(.system(size: size, weight: .bold, design: .serif))
            .accessibilityAddTraits(.isHeader)
    }
}

/// Both series share a baseline and a scale. A missing income entry leaves
/// the outline absent, even when that month has spending.
struct TrendChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false
    @ScaledMetric(relativeTo: .footnote) private var swatch: CGFloat = 14
    let points: [MonthPoint]
    private let height: CGFloat = 106

    var body: some View {
        let peak = points.map { max($0.spent, $0.earned) }.max() ?? 0
        VStack(alignment: .leading, spacing: 11) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    StatsHeading(title: "Last \(points.count) months").fixedSize()
                    Spacer(minLength: 0)
                    legend.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    StatsHeading(title: "Last \(points.count) months")
                    legend
                }
            }
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(points) { point in
                    let selected = point.id == points.last?.id
                    VStack(spacing: 3) {
                        ZStack(alignment: .bottom) {
                            if point.earned > 0 {
                                Capsule().strokeBorder(Palette.green.opacity(0.75), lineWidth: 1.5)
                                    .frame(width: 27, height: bar(point.earned, peak))
                            }
                            Capsule().fill(Palette.teal.opacity(0.93))
                                .frame(width: 14, height: bar(point.spent, peak))
                        }
                        .frame(height: height, alignment: .bottom)
                        .scaleEffect(y: revealed || reduceMotion ? 1 : 0, anchor: .bottom)
                        .appAnimation(.easeOut(duration: 0.62), value: revealed)
                        .appAnimation(.easeInOut(duration: 0.35), value: point.spent)
                        .appAnimation(.easeInOut(duration: 0.35), value: point.earned)
                        Text(point.label)
                            .font(.footnote.weight(selected ? .bold : .medium))
                            .foregroundStyle(selected ? HomeColors.ink : HomeColors.secondary)
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .padding(.vertical, 4)
                            .frame(maxWidth: 48)
                            .background(HomeColors.action.opacity(selected ? 0.14 : 0), in: Capsule())
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(point.label): spent \(Fmt.money(point.spent)), income \(Fmt.money(point.earned))")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
        .onAppear { revealed = true }
        .onDisappear { revealed = false }
    }

    private var legend: some View {
        HStack(spacing: 7) {
            Capsule().fill(Palette.teal).frame(width: swatch * 0.55, height: swatch)
            Text("Spent")
            Capsule().strokeBorder(Palette.green.opacity(0.8), lineWidth: 1.5)
                .frame(width: swatch * 0.86, height: swatch)
                .padding(.leading, 6)
            Text("Income")
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(HomeColors.secondary)
    }

    private func bar(_ value: Double, _ peak: Double) -> CGFloat {
        guard value > 0, peak > 0 else { return 0 }
        return max(3, height * value / peak)
    }
}

struct CategoryBreakdown: View {
    @State private var expanded = false
    let items: [BucketTotal]
    let total: Double
    private let previewCount = 3

    var body: some View {
        let visible = items.prefix(expanded ? items.count : previewCount)
        VStack(alignment: .leading, spacing: 0) {
            AdaptiveRow {
                StatsHeading(title: "By category")
            } figures: {
                if items.count > previewCount {
                    Button {
                        withAppAnimation(.snappy(duration: 0.33)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Text(expanded ? "Show less" : "See all")
                            Image(systemName: expanded ? "chevron.up" : "chevron.forward")
                        }
                        .font(.callout.weight(.medium))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(HomeColors.action)
                    .accessibilityHint("Shows or hides the remaining categories")
                }
            }
            StatsSplitBar(parts: items.map { ($0.total, $0.bucket.color) }, gap: 2)
                .padding(.top, 9)
                .padding(.bottom, 12)
            ForEach(visible) { item in
                let percent = total > 0 ? item.total / total * 100 : 0
                AdaptiveRow(spacing: 11) {
                    CategoryTile(bucket: item.bucket, size: 49)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .frame(width: 49, height: 49)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    Text(item.bucket.label).font(.body.weight(.semibold))
                } figures: {
                    Text(Fmt.money(item.total)).font(.body.weight(.bold))
                    Text(Fmt.share(percent))
                        .foregroundStyle(HomeColors.secondary)
                        .figureColumn(width: 44)
                }
                .padding(.vertical, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.bucket.label), \(Fmt.money(item.total)), \(Fmt.share(percent, spoken: true)) of spending")
                if item.id != visible.last?.id { Divider().padding(.leading, 49) }
            }
        }
    }
}

/// Revealing a mask keeps the final proportions and hairline gaps intact
/// throughout the animation, even for very small shares.
struct StatsSplitBar: View {
    let parts: [(value: Double, color: Color)]
    var gap: CGFloat = 0
    @State private var revealed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let positive = parts.filter { $0.value > 0 }
        let total = positive.reduce(0) { $0 + $1.value }
        GeometryReader { geo in
            let count = CGFloat(max(1, positive.count))
            let spacing = min(gap, geo.size.width / count * 0.15)
            let room = max(0, geo.size.width - spacing * (count - 1))
            HStack(spacing: spacing) {
                ForEach(positive.indices, id: \.self) { index in
                    let part = positive[index]
                    part.color.frame(width: room * part.value / total)
                }
            }
            .clipShape(Capsule())
            .mask(alignment: .leading) {
                Rectangle()
                    .frame(width: revealed || reduceMotion ? geo.size.width : 0)
                    .appAnimation(.easeInOut(duration: 0.65).delay(0.12), value: revealed)
            }
        }
        .frame(height: 15)
        .onAppear { revealed = true }
        .onDisappear { revealed = false }
        .accessibilityHidden(true)
    }
}
