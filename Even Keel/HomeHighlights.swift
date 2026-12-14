import SwiftUI

/// One useful next step, with the same limits, exceptions and available
/// sources as the Budget tab. Historical months never offer to move money.
struct HomeInsight: View {
    @EnvironmentObject private var model: AppModel
    @State private var moving: Bucket?

    static func overLimit(in model: AppModel) -> BucketTotal? {
        guard model.isCurrentMonth, !model.isSimplified, !model.isSelectedMonthUnusual else { return nil }
        return model.month.ranked.first { item in
            guard let limit = model.caps[item.bucket.id], limit > 0 else { return false }
            return item.total - limit >= 0.005
        }
    }

    var body: some View {
        action
            .buttonStyle(.plain)
            .padding(.vertical, 13)
            .overlay(alignment: .bottom) { Divider() }
            .sheet(item: $moving) { MoveMoneySheet(destination: $0) }
    }

    @ViewBuilder private var action: some View {
        if !model.isCurrentMonth {
            Button { model.goToCurrentMonth() } label: {
                message(model.month.entries.isEmpty ? "Nothing logged this month" : "That month is done",
                        link: "Back to this month")
            }
        } else if model.isSelectedMonthUnusual {
            Button { model.reveal(.budget) } label: {
                message("You marked this month as unusual", link: "Review budget")
            }
        } else if model.month.entries.isEmpty {
            Button { model.isAddingEntry = true } label: {
                message("Nothing logged yet this month", link: "Add a transaction")
            }
        } else if !model.hasPlan {
            Button { model.reveal(.budget) } label: {
                message("Tracking without limits", link: "Set a budget")
            }
        } else if let item = Self.overLimit(in: model) {
            let extra = item.total - (model.caps[item.bucket.id] ?? 0)
            let amount = extra < 1 ? Fmt.money2(extra) : Fmt.money(extra)
            let canMove = !model.donorBuckets(excluding: item.bucket.id).isEmpty
            Button {
                if canMove { moving = item.bucket }
                else { model.reveal(.budget) }
            } label: {
                message("\(item.bucket.label) is \(amount) over", link: canMove ? "Move money" : "Review limits")
            }
        } else if !model.isSimplified, model.forecast.isReliable, model.forecast.isOverPlan {
            NavigationLink(value: Route.insights) {
                message("On pace to spend \(Fmt.money(model.forecast.projected))", link: "See forecast")
            }
        } else {
            Button { model.reveal(.budget) } label: {
                message("^[\(model.daysLeft) day](inflect: true) left this month", link: "Review budget")
            }
        }
    }

    private func message(_ headline: LocalizedStringResource, link: LocalizedStringResource) -> some View {
        HStack(spacing: 15) {
            Image("HomeCompass")
                .resizable().scaledToFit()
                .frame(width: 65, height: 65)
                .shadow(color: .brown.opacity(0.18), radius: 3, y: 3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.system(.title3, design: .serif, weight: .bold))
                HomeLinkLabel(title: link)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private struct HomeLinkLabel: View {
    let title: LocalizedStringResource

    var body: some View {
        HStack(spacing: 5) {
            Text(title).font(.callout.weight(.medium))
            Image(systemName: "chevron.forward").font(.footnote.bold()).accessibilityHidden(true)
        }
        .foregroundStyle(HomeColors.action)
    }
}

private struct HomeSectionTitle: View {
    let title: LocalizedStringResource
    @ScaledMetric(relativeTo: .title) private var size = 26.0

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title).font(.system(size: size, weight: .semibold, design: .serif))
                Spacer()
                HomeLinkLabel(title: "See all")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: size, weight: .semibold, design: .serif))
                HomeLinkLabel(title: "See all")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityAddTraits(.isHeader)
    }
}

struct HomeGoal: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let goal = model.openGoals.first ?? model.goals.first {
                NavigationLink(value: Route.goals) {
                    HomeSectionTitle(title: model.members.count > 1 ? "Shared goal" : "Savings goal")
                }
                NavigationLink(value: Route.goals) {
                    landscape {
                        Text(goal.name).font(.title3.bold())
                        Text("\(Text(Fmt.money(goal.saved)).bold()) of \(Fmt.money(goal.target))")
                            .font(.body)
                        HStack(spacing: 8) {
                            HomeMeter(fraction: goal.fraction, color: HomeColors.action,
                                      track: HomeColors.action.opacity(0.25))
                            Text(goal.isComplete ? "Reached" : "\(Int(goal.fraction * 100))%")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(HomeColors.action)
                                .fixedSize()
                        }
                        .padding(.top, 4)
                    }
                }
                .accessibilityHint("Opens savings goals")
            } else {
                Button { adding = true } label: {
                    landscape {
                        Text("What are you saving for?")
                            .font(.system(.title3, design: .serif, weight: .bold))
                        HomeLinkLabel(title: "Add a goal")
                    }
                }
                .padding(.top, 10)
            }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $adding) { GoalForm(goal: nil) }
    }

    private func landscape<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let stacked = typeSize.prefersStackedLayout
        return VStack(alignment: .leading, spacing: 6, content: content)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .padding(16)
            .padding(.trailing, stacked ? 0 : 137)
            .background(alignment: .bottomTrailing) {
                if !stacked {
                    Image("HomeLighthouse")
                        .resizable().scaledToFit()
                        .frame(width: 193)
                        .accessibilityHidden(true)
                }
            }
            .background(LinearGradient(colors: [Color(dark: "193934", light: "E5F1E5"),
                                                 Color(dark: "113739", light: "CDEFE7")],
                                       startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct HomeActivity: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: Entry?

    var body: some View {
        if !model.month.entries.isEmpty {
            VStack(spacing: 0) {
                Button { model.tab = .log } label: {
                    HomeSectionTitle(title: "Recent activity")
                }
                ForEach(model.month.entries.prefix(4)) { entry in
                    if model.month.entries.first?.id != entry.id { Divider() }
                    Button { editing = entry } label: {
                        row(entry)
                    }
                    .accessibilityHint("Edit transaction")
                }
            }
            .buttonStyle(.plain)
            .sheet(item: $editing) { AddSheet(editing: $0) }
        }
    }

    private func row(_ entry: Entry) -> some View {
        let member = model.member(entry.memberID)
        let who = member.id == model.me?.id ? String(localized: "You") : member.name
        let date = Fmt.day(from: entry.date).map { Fmt.shortDayLabel($0) } ?? entry.date
        return AdaptiveRow(spacing: 13) {
            CategoryTile(bucket: Bucket.named(entry.bucket), size: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.place).font(.body.bold()).lineLimit(2)
                HStack(spacing: 5) {
                    Text("\(who) · \(date)")
                        .accessibilityLabel("\(who), \(date), \(Bucket.named(entry.bucket).label)")
                    if entry.isPrivate { Image(systemName: "lock.fill").accessibilityLabel("Private") }
                    if entry.belowTheLine {
                        Image(systemName: "minus.diamond.fill").accessibilityLabel("Set aside")
                    }
                    if let mood = entry.mood {
                        Image(systemName: mood.symbol).accessibilityLabel(mood.label)
                    }
                    if entry.hasNote { Image(systemName: "text.bubble.fill").accessibilityLabel("Has a note") }
                }
                .font(.subheadline)
                .foregroundStyle(HomeColors.secondary)
            }
        } figures: {
            Text(entry.signedAmount)
                .font(.headline.bold()).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(entry.kind == .income ? HomeColors.action : HomeColors.ink)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}
