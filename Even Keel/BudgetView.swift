import SwiftUI

struct BudgetView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var markingUnusual = false
    @State private var headerVisible = true
    @State private var editor: LimitEditorSelection?
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 28

    var body: some View {
        GeometryReader { frame in
            ScrollView {
                VStack(spacing: 0) {
                    BudgetHeader(width: frame.size.width,
                                 isVisible: headerVisible && model.tab == .budget && editor == nil)
                        .onGeometryChange(for: Bool.self) {
                            $0.frame(in: .scrollView).maxY > 44
                        } action: { headerVisible = $0 }

                    VStack(alignment: .leading, spacing: 0) {
                        if model.canSuggestPlan {
                            SuggestedPlanCard().padding(.bottom, Space.md)
                        }
                        heading
                        categoryRows(model.expenseCategories)
                        strandedHiddenRows(totals: model.month.totals)

                        RowGroup(title: "Around the plan") {
                            recurringRow
                            goalsRow
                            loansRow
                            categoriesRow
                            if model.hasPlan { rolloverToggle }
                            unusualMonthRow
                        }
                        .padding(.top, Space.lg)
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 11)
                    .padding(.bottom, Space.lg)
                    .readableColumn(1040)
                    .background(HomeColors.paper, in: UnevenRoundedRectangle(
                        topLeadingRadius: 30, topTrailingRadius: 30
                    ))
                }
                .appAnimation(.snappy(duration: 0.3), value: model.selectedMonth)
            }
            .background(HomeColors.paper.ignoresSafeArea())
        }
        .navigationTitle("Budget")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $markingUnusual) { UnusualMonthSheet().environmentObject(model) }
        .sheet(item: $editor) { selection in
            BudgetLimitEditor(selection: selection)
        }
    }

    private var heading: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                             : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            Text("Categories")
                .font(.system(size: headingSize, weight: .bold, design: .serif))
                .foregroundStyle(HomeColors.ink)
                .accessibilityAddTraits(.isHeader)
            if !stacked { Spacer(minLength: 0) }
            Button {
                editor = LimitEditorSelection()
            } label: {
                Label("Edit limits", systemImage: "square.and.pencil")
                    .font(.callout.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(HomeColors.action)
        }
        .padding(.bottom, 5)
    }

    private func categoryRows(_ categories: [Bucket]) -> some View {
        AdaptiveCards(spacing: 0) {
            ForEach(categories) { bucket in
                BudgetRow(bucket: bucket, actual: model.month.totals[bucket.id] ?? 0) {
                    editor = LimitEditorSelection(bucketID: bucket.id)
                }
                .padding(.horizontal, 12)
            }
        }
        .padding(.horizontal, -12)
    }

    /// Way into the category editor.
    private var categoriesRow: some View {
        NavigationLink(value: Route.categories) {
            RowLabel(symbol: "square.grid.2x2.fill",
                     title: Text("Categories"),
                     subtitle: Text("Rename them, recolour them, add your own"))
        }
        .buttonStyle(.row)
    }

    /// Hidden categories that still hold a limit or this month's spending.
    ///
    /// Hiding doesn't touch the arithmetic — the limit still counts toward the
    /// planned total and the spending still counts toward what's gone. If these
    /// rows weren't surfaced somewhere, that money would be inside the totals
    /// with no row on the screen that accounts for it, which is the sort of
    /// discrepancy that makes people stop trusting the whole app.
    @ViewBuilder
    private func strandedHiddenRows(totals: [String: Double]) -> some View {
        let stranded = model.hiddenCategories(for: .expense)
            .filter { (model.caps[$0.id] ?? 0) > 0 || (totals[$0.id] ?? 0) > 0 }
        if !stranded.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: 6) {
                    Image(systemName: "eye.slash.fill")
                        .appFont(10, weight: .semibold)
                    Text("Hidden, but still counting")
                        .appFont(12, weight: .semibold)
                }
                .foregroundStyle(Palette.sub)

                Text("These aren't offered when you log something, but they still hold a limit or this month's spending, so they're still part of the totals above.")
                    .appFont(11.5)
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)

                categoryRows(stranded)
            }
            .padding(.top, Space.xs)
        }
    }

    /// Carrying an underspend forward. Off by default, because it changes what
    /// every other number on this screen means and that should be a choice
    /// somebody made rather than one they inherited.
    private var rolloverToggle: some View {
        GroupedRow(separatorInset: Space.md + 32 + Space.sm) {
            Toggle(isOn: Binding(get: { model.rolloverEnabled },
                                 set: { model.setRollover($0) })) {
                HStack(spacing: Space.sm) {
                    IconTile(symbol: "arrow.turn.down.right", color: Palette.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Carry the leftovers over").appFont(14, weight: .medium)
                        Text(model.rolloverEnabled
                             ? "Whatever you don't spend gets added to next month."
                             : "Each month starts fresh from the same plan.")
                            .appFont(11.5).foregroundStyle(Palette.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// The escape hatch for a month that genuinely wasn't typical.
    private var unusualMonthRow: some View {
        Button { markingUnusual = true } label: {
            RowLabel(symbol: model.isSelectedMonthUnusual
                     ? "calendar.badge.exclamationmark" : "calendar",
                     color: model.isSelectedMonthUnusual ? Palette.moodJoy : Palette.sub,
                     title: Text(model.isSelectedMonthUnusual
                                 ? "\(model.monthTitle) is marked unusual"
                                 : "Was this month strange?"),
                     subtitle: !model.isSelectedMonthUnusual
                        ? Text("A move, a wedding, a hospital bill: say so and it won't skew anything.")
                        : model.selectedMonthReason.isEmpty
                        ? Text("It won't count against your streak or averages.")
                        : Text(model.selectedMonthReason))
        }
        .buttonStyle(.row)
    }

    /// Way into what's being saved for. Sits above `loansRow` on purpose: the
    /// two are the same shape of thing — a balance moving toward a number — and
    /// the one that's going the right way should be read first.
    private var goalsRow: some View {
        NavigationLink(value: Route.goals) {
            RowLabel(symbol: "target", title: Text("Saving for"),
                     subtitle: Text(goalsSubtitle(open: model.openGoals)))
        }
        .buttonStyle(.row)
    }

    /// Counts only what's still outstanding, so a household that has reached
    /// everything it set out to reach isn't told it has three goals running.
    private func goalsSubtitle(open: [Goal]) -> String {
        guard !model.goals.isEmpty else { return String(localized: "An emergency fund, a deposit, a trip") }
        guard !open.isEmpty else {
            return String(localized: "All \(model.goals.count) goals reached · \(Fmt.money(model.totalSaved)) put by")
        }
        let remaining = open.reduce(0) { $0 + $1.remaining }
        return String(localized: "\(Fmt.money(model.totalSaved)) put by · \(Fmt.money(remaining)) to go")
    }

    private var loansRow: some View {
        NavigationLink(value: Route.loans) {
            RowLabel(symbol: "graduationcap.fill", color: Palette.moodRoutine,
                     title: Text("Owed"),
                     subtitle: Text(model.loans.isEmpty
                                    ? "Track student loans and other balances"
                                    : "\(Fmt.money(model.totalOwed)) across ^[\(model.loans.count) balance](inflect: true)"))
        }
        .buttonStyle(.row)
    }

    /// Entry point to the repeating items — bills are budget planning, not
    /// day-to-day logging, so they live here rather than behind the + button.
    private var recurringRow: some View {
        let active = model.recurring.filter(\.isActive)
        let monthly = active.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
        return NavigationLink(value: Route.recurring) {
            RowLabel(symbol: "repeat", color: Palette.purple,
                     title: Text("Repeating"),
                     subtitle: Text(active.isEmpty
                                    ? "Add rent, subscriptions and paydays"
                                    : "^[\(active.count) item](inflect: true) · \(Fmt.money(monthly)) of bills a month"))
        }
        .buttonStyle(.row)
    }
}

private struct BudgetRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var moving = false
    let bucket: Bucket
    let actual: Double
    let edit: () -> Void

    private var cap: Double { model.caps[bucket.id] ?? 0 }
    private var over: Bool { cap > 0 && actual - cap >= 0.005 }

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            if !typeSize.prefersStackedLayout {
                Button(action: edit) {
                    CategoryTile(bucket: bucket, size: 58)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                        .frame(width: 58, height: 58)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 5) {
                Button(action: edit) {
                    VStack(alignment: .leading, spacing: 9) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                name
                                Spacer(minLength: 0)
                                amounts
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                name
                                amounts
                            }
                        }
                        if cap > 0 {
                            HomeMeter(fraction: actual / cap, color: bucket.color, track: bucket.tint)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: cap > 0 ? .topLeading : .bottomLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit this spending limit")

                status
            }
        }
        .padding(.vertical, 10)
        .foregroundStyle(HomeColors.ink)
        .overlay(alignment: .bottom) { Divider() }
        .sheet(isPresented: $moving) { MoveMoneySheet(destination: bucket) }
    }

    private var name: some View {
        Text(bucket.label).font(.body.weight(.bold))
    }

    private var amounts: some View {
        HStack(spacing: 5) {
            Text(Fmt.money(actual)).fontWeight(.bold)
            if cap > 0 {
                Text("of \(Fmt.money(cap))").foregroundStyle(HomeColors.secondary)
            }
        }
        .font(.body)
        .contentTransition(.numericText())
        .appAnimation(.easeInOut(duration: 0.35), value: actual)
    }

    private var status: some View {
        let stacked = typeSize >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                             : AnyLayout(HStackLayout(spacing: 4))
        let delta = abs(cap - actual)
        let value = delta >= 0.005 && delta < 1 ? Fmt.money2(delta) : Fmt.money(delta)
        return layout {
            if cap <= 0 {
                Text("No limit set")
            } else if over {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true)
                    Text("\(value) over")
                }
                .foregroundStyle(Palette.overText)
                .fontWeight(.bold)
                if model.isCurrentMonth {
                    if !stacked { Spacer(minLength: 0) }
                    Button { moving = true } label: {
                        Label("Move money", systemImage: "arrow.left.arrow.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(HomeColors.ink)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(HomeColors.action.opacity(0.14), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -9)
                    .accessibilityHint("Moves room from another category to \(bucket.label)")
                }
            } else {
                Text("\(value) left")
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(HomeColors.secondary)
    }
}

#Preview {
    PreviewShell { BudgetView() }
}

#Preview("Budget — light") {
    PreviewShell(scheme: .light) { BudgetView() }
}
