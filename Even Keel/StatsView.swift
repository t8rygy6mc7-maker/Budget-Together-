import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var headerVisible = true

    var body: some View {
        GeometryReader { frame in
            ScrollView {
                VStack(spacing: 0) {
                    StatsHeader(width: frame.size.width, isVisible: headerVisible && model.tab == .stats)
                        .onGeometryChange(for: Bool.self) {
                            $0.frame(in: .scrollView).maxY > 44
                        } action: { headerVisible = $0 }

                    breakdowns
                        // Replay the chart reveal and collapse the category list on a new month.
                        .id(model.monthKey)
                        .foregroundStyle(HomeColors.ink)
                        .padding(.horizontal, 20)
                        .padding(.top, 17)
                        .padding(.bottom, Space.lg)
                        .readableColumn(1040)
                        .background(HomeColors.paper, in: UnevenRoundedRectangle(
                            topLeadingRadius: 30, topTrailingRadius: 30
                        ))
                }
            }
            .background(HomeColors.paper.ignoresSafeArea())
        }
        .navigationTitle("Stats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder private var breakdowns: some View {
        let month = model.month
        let people = model.memberTotals
        if month.ranked.isEmpty && month.incomeRanked.isEmpty {
            EmptyState(
                symbol: "chart.pie",
                title: model.isCurrentMonth
                    ? "Nothing to chart yet"
                    : "Nothing was logged in \(model.monthTitle)",
                message: model.isCurrentMonth
                    ? "This fills in on its own as you log things. A week or so is usually enough for the patterns to be worth looking at."
                    : "Step back to a month with entries in it to see how it went.",
                actionTitle: model.isCurrentMonth ? "Add something" : nil,
                action: model.isCurrentMonth ? { model.isAddingEntry = true } : nil
            )
        } else {
            AdaptiveCards(spacing: 22) {
                TrendChart(points: model.history)
                    .padding(.bottom, 16)
                    .overlay(alignment: .bottom) { Divider() }
                if !month.ranked.isEmpty {
                    CategoryBreakdown(items: month.ranked, total: month.spent)
                }
                if people.count > 1 && month.spent > 0 {
                    household(people)
                }
                if month.spent > 0 {
                    MoodCard(totals: month.byMood, tagged: month.moodTagged, spent: month.spent)
                }
                if !month.incomeRanked.isEmpty {
                    income
                }
            }
        }
    }

    private func household(_ people: [MemberTotal]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            StatsHeading(title: "Who spent what")
            StatsSplitBar(parts: people.map { ($0.total, $0.member.color) })
            ForEach(people) { person in
                let share = model.spent > 0 ? person.total / model.spent * 100 : 0
                AdaptiveRow(spacing: 11) {
                    Circle().fill(person.member.color).frame(width: 11, height: 11)
                    Text(person.member.name).fontWeight(.semibold)
                } figures: {
                    Text(Fmt.money(person.total)).fontWeight(.bold)
                    Text(person.total == 0 ? "0%" : Fmt.share(share))
                        .foregroundStyle(HomeColors.secondary)
                        .figureColumn(width: 44)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var income: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveRow {
                StatsHeading(title: "Where it came from")
            } figures: {
                Text("+" + Fmt.money(model.earned)).fontWeight(.bold)
                    .foregroundStyle(HomeColors.action)
            }
            ForEach(model.month.incomeRanked) { item in
                AdaptiveRow {
                    CategoryTile(bucket: item.bucket)
                    Text(item.bucket.label).fontWeight(.medium)
                } figures: {
                    Text("+" + Fmt.money(item.total)).fontWeight(.semibold)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// What was driving the spending, when the user said. Shows nothing until a few
/// entries are tagged — a breakdown of one coffee is noise dressed as insight.
struct MoodCard: View {
    let totals: [MoodTotal]
    let tagged: Double
    let spent: Double

    /// Below this many tagged entries the split isn't worth reading.
    private static let minimumEntries = 3

    var body: some View {
        let count = totals.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: Space.sm) {
            StatsHeading(title: "What drove it")

            if count < Self.minimumEntries {
                Text("Tag a few spends with how they felt and the pattern shows up here.")
                    .font(.body)
                    .foregroundStyle(HomeColors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if let note = prompt {
                    Text(note)
                        .font(.body.weight(.medium))
                        .foregroundStyle(HomeColors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ForEach(totals) { item in
                    VStack(spacing: 6) {
                        AdaptiveRow(spacing: 9) {
                            IconTile(symbol: item.mood.symbol, color: item.mood.color)
                            Text(item.mood.label).font(.body.weight(.medium))
                        } figures: {
                            Text(Fmt.money(item.total)).font(.body.weight(.semibold))
                            Text("^[\(item.count) buy](inflect: true)")
                                .font(.footnote).foregroundStyle(HomeColors.secondary)
                                .figureColumn(width: 56)
                        }
                        ProgressBar(pct: item.total / max(tagged, 1) * 100,
                                    fill: item.mood.color, height: 6)
                    }
                }

                // Tagging is partial by design, so say what share this covers.
                Text("Based on \(Fmt.money(tagged)) of \(Fmt.money(spent)) tagged.")
                    .font(.footnote).foregroundStyle(HomeColors.secondary)
            }
        }
    }

    /// A single observation, not a verdict — and only when the mood in question
    /// is actually the biggest driver.
    private var prompt: String? {
        guard let top = totals.first, top.mood.isWorthNoticing,
              tagged > 0, top.total / tagged >= 0.3 else { return nil }
        return String(localized: "\(top.mood.label) accounts for \(Fmt.whole(top.total / tagged * 100))% of what you tagged: \(Fmt.money(top.total)) across \(top.count) buys.")
    }
}

#Preview {
    PreviewShell { StatsView() }
}

#Preview("Stats — light") {
    PreviewShell(scheme: .light) { StatsView() }
}
