import SwiftUI

/// Keep every number in the header on the same basis, including when the
/// user switches to fun money or goes back to a finished month.
struct HomeBalance {
    let hasPlan: Bool
    let fun: Bool
    let current: Bool
    let spent: Double
    let plan: Double
    let daily: Double?

    init(model: AppModel) {
        hasPlan = model.hasPlan
        fun = model.isSimplified && model.hasPlan
        current = model.isCurrentMonth
        spent = fun ? model.funSpent : model.spent
        plan = fun ? model.funMoney : model.plannedTotal
        daily = current && hasPlan && plan > spent
            ? (fun ? model.funDaily : model.safeDaily) : nil
    }

    var amount: Double { hasPlan ? abs(plan - spent) : spent }
    var over: Bool { hasPlan && (spent - plan) >= 0.005 }
    var used: Double { plan > 0 ? min(1, spent / plan) : (spent > 0 ? 1 : 0) }

    var label: LocalizedStringResource {
        if !hasPlan { return current ? "spent this month" : "spent in total" }
        if over { return fun ? "over the fun money limit" : "over budget" }
        if fun { return current ? "free to spend" : "fun money left over" }
        return current ? "left this month" : "left over"
    }
}

struct HomeHeader: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var showPeople: Bool
    let morph: Namespace.ID
    let width: CGFloat
    let isVisible: Bool
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 26
    @ScaledMetric(relativeTo: .largeTitle) private var amountSize: CGFloat = 72

    var body: some View {
        TimelineView(.everyMinute) { tick in
            let hour = Calendar.current.component(.hour, from: tick.date)
            let light = HomeLight(hour: hour)
            let balance = HomeBalance(model: model)
            let artHeight = min(500, max(350, width))
            let stacked = typeSize.prefersStackedLayout
            let boatSize = min(213, width * (stacked ? 0.32 : 0.405))
            let margin = max(18, min(32, width * 0.055))
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    CoastalControls(title: "Even Keel", showPeople: $showPeople, morph: morph)
                    Text(model.isCurrentMonth ? greeting(at: hour) : model.monthTitle)
                        .font(.system(size: titleSize, weight: .semibold, design: .serif))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    amount(balance)
                        .padding(.top, stacked ? -8 : -15)
                        .padding(.trailing, stacked ? 0 : boatSize - 1)
                }
                .foregroundStyle(HomeColors.ink)
                .padding(.horizontal, margin)
                .padding(.bottom, stacked ? max(boatSize + 42, artHeight * 0.30) : artHeight * 0.28)
                .readableColumn(1040)
                .background {
                    CoastalScene(light: light, artHeight: artHeight, subject: .boat(size: boatSize),
                                 isVisible: isVisible)
                        .padding(.top, -120)
                        .appAnimation(.easeInOut(duration: 1.4), value: light)
                }

                totals(balance)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 4 + 30)
                    .readableColumn(1040)
                    .background(light.sea)
                    .padding(.bottom, -30)
            }
        }
    }

    private func greeting(at hour: Int) -> String {
        let name = model.me?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let named = !name.isEmpty && name.caseInsensitiveCompare(Member.placeholderName) != .orderedSame
            && name.caseInsensitiveCompare(Member.localPlaceholderName) != .orderedSame
        switch hour {
        case 5..<12:
            return named ? String(localized: "Good morning, \(name)") : String(localized: "Good morning")
        case 12..<17:
            return named ? String(localized: "Good afternoon, \(name)") : String(localized: "Good afternoon")
        default:
            return named ? String(localized: "Good evening, \(name)") : String(localized: "Good evening")
        }
    }

    private func amount(_ balance: HomeBalance) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(balance.amount >= 0.005 && balance.amount < 1 ? Fmt.money2(balance.amount) : Fmt.money(balance.amount))
                .font(.system(size: amountSize, weight: .heavy))
                .tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.25)
                .contentTransition(.numericText())
            Text(balance.label)
                .font(.title3.weight(.medium))
                .padding(.top, typeSize.prefersStackedLayout ? 0 : -7)
                .fixedSize(horizontal: false, vertical: true)
            if let daily = balance.daily {
                Label("About \(Fmt.money(daily)) a day", systemImage: "calendar")
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .appAnimation(.snappy(duration: 0.35), value: balance.amount)
    }

    private func totals(_ balance: HomeBalance) -> some View {
        Button {
            if balance.hasPlan { model.reveal(.budget) }
            else { model.tab = .log }
        } label: {
            VStack(spacing: 5) {
                if balance.hasPlan {
                    HomeMeter(fraction: balance.used, color: HomeColors.mint,
                              track: .white.opacity(0.23), height: 9)
                }
                AdaptiveRow {
                    if balance.hasPlan {
                        Text("\(Fmt.money(balance.spent)) spent")
                    } else {
                        Text("\(Fmt.money(model.earned)) income")
                    }
                } figures: {
                    if balance.hasPlan {
                        Text(balance.fun ? "\(Fmt.money(balance.plan)) fun money" : "\(Fmt.money(balance.plan)) budget")
                    } else {
                        Label("View log", systemImage: "list.bullet")
                    }
                }
                .font(.body.weight(.medium))
                .foregroundStyle(.white)
            }
            .frame(minHeight: 44, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(balance.hasPlan ? "Opens your budget" : "Opens your log")
    }
}

struct HomeMeter: View {
    let fraction: Double
    let color: Color
    let track: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(track)
                .overlay(alignment: .leading) {
                    Capsule().fill(color)
                        .frame(width: geo.size.width * max(0, min(1, fraction)))
                }
        }
        .frame(height: height)
        .appAnimation(.easeInOut(duration: 0.5), value: fraction)
        .accessibilityHidden(true)
    }
}

private extension View {
    @ViewBuilder func homePeopleSource(_ namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            matchedTransitionSource(id: "people", in: namespace)
        } else {
            self
        }
    }
}

/// Shared heading, month selection and household controls for Home and Budget.
struct CoastalControls: View {
    @EnvironmentObject private var model: AppModel
    @ScaledMetric(relativeTo: .title) private var titleSize: CGFloat = 26
    let title: LocalizedStringResource
    @Binding var showPeople: Bool
    let morph: Namespace.ID

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                wordmark.fixedSize()
                Spacer(minLength: 0)
                selectors.fixedSize()
            }
            HStack(spacing: 4) {
                HStack(spacing: 5) {
                    HomeMark().frame(width: 27, height: 15).accessibilityHidden(true)
                    Text(title).font(.system(.title2, design: .serif, weight: .bold))
                }.fixedSize()
                Spacer(minLength: 0)
                selectors.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
                wordmark
                selectors
            }
        }
    }

    private var wordmark: some View {
        HStack(spacing: 8) {
            HomeMark().frame(width: 36, height: 19).accessibilityHidden(true)
            Text(title)
                .font(.system(size: titleSize, weight: .bold, design: .serif))
        }
    }

    private var selectors: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Previous month", systemImage: "chevron.backward") { step(-1) }
                if model.canGoForward {
                    Button("Next month", systemImage: "chevron.forward") { step(1) }
                    Button("This month", systemImage: "calendar") {
                        Haptics.selected()
                        model.goToCurrentMonth()
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(Fmt.monthName(model.selectedMonth))
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1).minimumScaleFactor(0.65)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(HomeColors.paper.opacity(0.45), in: Capsule())
                .overlay { Capsule().strokeBorder(HomeColors.ink.opacity(0.12)) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Change month")
            .accessibilityValue(model.monthTitle)
            .accessibilityAdjustableAction { direction in
                if direction == .decrement { step(-1) }
                else if model.canGoForward { step(1) }
            }
            Button { showPeople = true } label: {
                HStack(spacing: -6) {
                    ForEach(model.members.prefix(3)) { member in
                        MemberAvatar(member: member, size: 31)
                    }
                    if model.members.count > 3 {
                        Text("+\(model.members.count - 3)")
                            .font(.caption.bold())
                            .frame(width: 32, height: 32)
                            .background(HomeColors.paper, in: Circle())
                    } else if model.members.isEmpty {
                        Image(systemName: "person.crop.circle").font(.title)
                    }
                }
                .dynamicTypeSize(...DynamicTypeSize.large)
                .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .homePeopleSource(morph)
            .accessibilityLabel("People and settings")
            .accessibilityValue("^[\(model.members.count) person](inflect: true) on this budget")
        }
        .buttonStyle(.plain)
    }

    private func step(_ delta: Int) {
        Haptics.selected()
        model.stepMonth(delta)
    }
}
