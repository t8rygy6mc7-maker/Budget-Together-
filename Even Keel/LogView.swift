import SwiftUI

struct LogView: View {
    @EnvironmentObject var model: AppModel

    /// `nil` means both directions.
    @State private var kindFilter: EntryKind?
    /// `nil` means everyone.
    @State private var memberFilter: String?
    @State private var editing: Entry?
    @State private var query = ""
    /// Whether the search reaches past the month on screen. Only ever set by
    /// the user, from the offer in the empty state — widening silently would
    /// put March's dinners under a July heading with no explanation.
    @State private var allMonths = false

    /// One day's entries with its running totals, kept apart by direction so a
    /// day's spending isn't quietly netted against a paycheque.
    private struct DayGroup: Identifiable {
        let date: String
        let spent: Double
        let earned: Double
        let items: [Entry]
        var id: String { date }
    }

    /// Whether a search is actually narrowing anything. Blank spaces don't
    /// count — a stray space shouldn't switch the screen into search mode.
    private var isSearching: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The search reaches every month only when there's something to search
    /// for. Clearing the box drops back to the month on screen on its own,
    /// rather than leaving a scope the user can no longer see the effect of.
    private var searchesEverything: Bool { allMonths && isSearching }

    @State private var headerVisible = true
    @State private var motion = LogbookMotion.still
    @State private var pendingWriting = false
    @FocusState private var searching: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title) private var daySize: CGFloat = 26

    var body: some View {
        let entries = filtered(model.search(query, monthOnly: !searchesEverything))
        GeometryReader { frame in
            List {
                LogHeader(width: frame.size.width, topInset: frame.safeAreaInsets.top,
                          compact: searching || isSearching, isVisible: headerVisible && model.tab == .log,
                          motion: motion, sides: frame.safeAreaInsets) {
                    searchBar
                } filters: {
                    VStack(alignment: .leading, spacing: 10) {
                        presenceLine
                        kindPicker
                        searchSummary(entries.count)
                    }
                }
                .onGeometryChange(for: Bool.self) {
                    $0.frame(in: .scrollView).maxY > 130
                } action: { headerVisible = $0 }
                .logListRow()

                if entries.isEmpty {
                    emptyState.readableColumn().logListRow()
                }

                ForEach(groups(of: entries)) { group in
                    dayHeader(group)
                        .padding(.horizontal, 20)
                        .padding(.top, group.id == entries.first?.date ? 4 : 14)
                        .padding(.bottom, 6)
                        .readableColumn(840)
                        .logListRow()
                    ForEach(group.items) { row($0) }
                }
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(HomeColors.paper)
            .ignoresSafeArea(.container, edges: .top)
            .appAnimation(.easeInOut(duration: 0.25), value: kindFilter)
            .appAnimation(.easeInOut(duration: 0.25), value: memberFilter)
        }
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: isSearching) { if !isSearching { allMonths = false } }
        .onChange(of: model.members.map(\.id)) {
            if let memberFilter, !model.members.contains(where: { $0.id == memberFilter }) {
                self.memberFilter = nil
            }
        }
        .onChange(of: model.monthKey) { old, new in
            guard model.tab == .log, !reduceMotion else { return }
            motion = .turn(start: Date.timeIntervalSinceReferenceDate, forward: new > old)
        }
        .onReceive(model.entryAdded) { id in
            guard model.tab == .log, !reduceMotion, model.month.entries.contains(where: { $0.id == id }) else { return }
            if model.isAddingEntry {
                pendingWriting = true
            } else {
                motion = .write(start: Date.timeIntervalSinceReferenceDate)
            }
        }
        .onChange(of: model.isAddingEntry) {
            if !model.isAddingEntry && pendingWriting {
                pendingWriting = false
                motion = .write(start: Date.timeIntervalSinceReferenceDate + 0.32)
            }
        }
        .sheet(item: $editing) { entry in
            AddSheet(editing: entry).environmentObject(model)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Search places, notes, people", text: $query,
                          prompt: Text("Search places, notes, people").foregroundColor(HomeColors.secondary))
                    .focused($searching)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { searching = false }
                if searching || !query.isEmpty {
                    Button {
                        query = ""
                        searching = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").frame(minWidth: 34, minHeight: 44)
                    }
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(HomeColors.paper, in: Capsule())
            if model.members.count > 1 {
                personFilter
                    .labelStyle(.iconOnly)
                    .accessibilityValue(memberFilter.map { model.member($0).name } ?? String(localized: "Everyone"))
            }
        }
        .buttonStyle(.plain)
        .font(.body)
        .foregroundStyle(HomeColors.ink)
        .tint(HomeColors.action)
    }

    private func dayHeader(_ group: DayGroup) -> some View {
        AdaptiveRow(spacing: 8) {
            Text(searchesEverything ? Fmt.dayTitle(group.date)
                                    : Fmt.dateLabel(group.date, today: model.today))
                .font(.system(size: daySize, weight: .bold, design: .serif))
                .foregroundStyle(HomeColors.ink)
        } figures: {
            if group.earned > 0 {
                Text("+" + Fmt.money2(group.earned)).foregroundStyle(Palette.green)
            }
            if group.spent > 0 {
                Text(Fmt.money2(group.spent)).foregroundStyle(HomeColors.secondary)
            }
        }
        .font(.body.weight(.medium))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// One entry. Tap to edit, swipe to delete, and everything again on a long
    /// press. Each row used to carry its own small ✕, a tap away from anything
    /// else on the row. A swipe can't happen by accident, and the undo offer is
    /// still there if it does.
    private func row(_ entry: Entry) -> some View {
        EntryRow(entry: entry, edit: { editing = entry })
            .padding(.vertical, 7)
            .overlay(alignment: .bottom) {
                Rectangle().fill(HomeColors.ink.opacity(0.14)).frame(height: 0.5)
            }
            .padding(.horizontal, 20)
            .readableColumn(840)
            .logListRow()
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) { model.delete(entry.id) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .contextMenu {
                Button { editing = entry } label: { Label("Edit", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) { model.delete(entry.id) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }

    // MARK: - Search

    /// What a search found. It changes the question from "how big is this
    /// month" to "how many did I find", and the answer has to name the scope or
    /// a number from every month reads as a number from this one.
    @ViewBuilder
    private func searchSummary(_ count: Int) -> some View {
        if isSearching {
            Text(searchesEverything ? "\(count) matches across every month"
                                    : "\(count) matches in \(model.monthTitle)")
                .appFont(13, weight: .medium)
                .foregroundStyle(Palette.sub)
        }
        if searchesEverything {
            Button {
                withAppAnimation(.easeOut(duration: 0.18)) { allMonths = false }
            } label: {
                Label("Back to \(model.monthTitle)", systemImage: "calendar.badge.minus")
                    .appFont(11.5, weight: .semibold)
            }
            .inlineActionStyle()
        }
    }

    // MARK: - Nothing to show

    /// Four different nothings, which are four different problems: an empty
    /// month, a search that found nothing anywhere, a search that found
    /// nothing *here*, and filters hiding what a search did find. Only the
    /// last two have a useful next move, and they're not the same move.
    @ViewBuilder
    private var emptyState: some View {
        let elsewhere = isSearching && !searchesEverything
            ? model.matchesOutsideMonth(query) : 0
        let unfiltered = model.search(query, monthOnly: !searchesEverything)

        if isSearching, !unfiltered.isEmpty {
            EmptyState(
                symbol: "line.3.horizontal.decrease.circle",
                title: "Nothing matches those filters",
                message: "\(unfiltered.count) matches for “\(query)”, just not with these filters on.",
                actionTitle: "Clear filters",
                action: { kindFilter = nil; memberFilter = nil }
            )
        } else if isSearching, elsewhere > 0 {
            EmptyState(
                symbol: "magnifyingglass",
                title: "Nothing here for “\(query)”",
                message: "\(elsewhere) matches in other months, though.",
                actionTitle: "Search every month",
                action: { withAppAnimation(.easeOut(duration: 0.18)) { allMonths = true } }
            )
        } else if isSearching {
            EmptyState(
                symbol: "magnifyingglass",
                title: "Nothing for “\(query)”",
                message: searchesEverything
                    ? "Nothing in any month matches that. Try a shop, a note, an amount or someone's name."
                    : "Try a shop, a note, an amount or someone's name.",
                actionTitle: "Clear search",
                action: { query = ""; allMonths = false }
            )
        } else if model.month.entries.isEmpty {
            EmptyState(
                symbol: "calendar.badge.plus",
                title: model.isCurrentMonth ? "This month is a blank page"
                                            : "Nothing was logged in \(model.monthTitle)",
                message: model.isCurrentMonth
                    ? "Everything anyone adds shows up here, newest first, with a note about why if they left one."
                    : "You can still step back to a month that has something in it.",
                actionTitle: model.isCurrentMonth ? "Add something" : nil,
                action: model.isCurrentMonth ? { model.isAddingEntry = true } : nil
            )
        } else {
            EmptyState(
                symbol: "line.3.horizontal.decrease.circle",
                title: "Nothing matches those filters",
                message: "There are \(model.month.entries.count) entries this month, just not with these filters on.",
                actionTitle: "Clear filters",
                action: { kindFilter = nil; memberFilter = nil }
            )
        }
    }

    // MARK: - Filters

    private var kindPicker: some View {
        let layout = typeSize.prefersStackedLayout ? AnyLayout(VStackLayout(spacing: 2))
                                                   : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach([nil, EntryKind.expense, EntryKind.income], id: \.self) { kind in
                let selected = kind == kindFilter
                Button {
                    kindFilter = kind
                } label: {
                    Text(kind?.label ?? String(localized: "All"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(selected ? HomeColors.paper : HomeColors.ink)
                        .background(selected ? HomeColors.action : .clear, in: Capsule())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(HomeColors.action.opacity(0.13), in: RoundedRectangle(cornerRadius: 22))
    }

    @ViewBuilder
    private var presenceLine: some View {
        let others = model.othersActiveToday
        if !others.isEmpty {
            HStack(spacing: 8) {
                HStack(spacing: -6) {
                    ForEach(others) { MemberAvatar(member: $0, size: 20, ring: HomeColors.paper) }
                }
                Text(others.count == 1
                     ? "\(others[0].name) added something today"
                     : "\(others.count) people added something today")
                    .appFont(12)
                    .foregroundStyle(HomeColors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var personFilter: some View {
        Menu {
            Picker("Show", selection: $memberFilter) {
                Text("Everyone").tag(String?.none)
                ForEach(model.members) { Text($0.name).tag(String?.some($0.id)) }
            }
        } label: {
            Label("Filter by person", systemImage: memberFilter == nil
                  ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                .frame(minWidth: 44, minHeight: 44)
                .background(HomeColors.paper, in: Circle())
                .contentShape(Circle())
        }
    }

    private func filtered(_ entries: [Entry]) -> [Entry] {
        entries.filter { entry in
            (kindFilter == nil || entry.kind == kindFilter)
                && (memberFilter == nil || entry.memberID == memberFilter)
        }
    }

    /// Buckets entries by day. `entries` arrives newest-first from the store, so
    /// tracking first-seen order keeps the days in that same order.
    private func groups(of entries: [Entry]) -> [DayGroup] {
        var order: [String] = []
        var byDay: [String: [Entry]] = [:]
        for entry in entries {
            if byDay[entry.date] == nil { order.append(entry.date) }
            byDay[entry.date, default: []].append(entry)
        }
        return order.map { date in
            let items = byDay[date] ?? []
            return DayGroup(
                date: date,
                spent: items.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount },
                earned: items.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount },
                items: items
            )
        }
    }
}

private extension View {
    func logListRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

#Preview {
    PreviewShell { LogView() }
}

#Preview("Log — light") {
    PreviewShell(scheme: .light) { LogView() }
}
