import CloudKit
import Combine
import SwiftUI

/// Everything the screens derive from the current month's entries, computed in
/// one pass whenever the data changes. Previously each of these was a computed
/// property that re-scanned every entry on every SwiftUI body evaluation.
struct MonthDigest {
    /// This month's entries, both directions, newest first.
    var entries: [Entry] = []
    /// Bucket id → amount spent. Buckets with no spending are absent.
    var totals: [String: Double] = [:]
    /// Buckets with spending, biggest first — drives the bubbles and charts.
    var ranked: [BucketTotal] = []
    var spent: Double = 0
    /// Money in. Never folded into `spent`, `totals` or `ranked`.
    var earned: Double = 0
    /// Income sources with amounts, biggest first.
    var incomeRanked: [BucketTotal] = []
    /// `Member.id` → amount spent.
    var byMember: [String: Double] = [:]
    /// Tagged spending only, biggest first. Untagged entries are simply absent.
    var byMood: [MoodTotal] = []
    /// How much of the month's spending carries a mood tag — the analysis is
    /// only worth showing once enough of it does.
    var moodTagged: Double = 0
    /// Spending in discretionary categories, for anti-budget mode.
    var discretionarySpent: Double = 0
    /// Day of month → spending, for the under-pace streak.
    var byDay: [Int: Double] = [:]
    /// Same-scope total for the previous month, for the rollover.
    var previousSpent: Double = 0
    /// The previous month up to the same day of the month — what the header
    /// comparison measures a month still in progress against. Equal to
    /// `previousSpent` when the digest wasn't cut off at a day.
    var previousSpentToDate: Double = 0
    /// One-off spending the user has set aside from the plan. Deliberately
    /// *not* folded into `spent` — but tracked, and shown, because money that
    /// left the account has to appear somewhere.
    var belowTheLine: Double = 0
    var belowTheLineCount: Int = 0

    /// What the household actually kept this month.
    var net: Double { earned - spent }
}

/// One month's totals, for the trend chart.
struct MonthPoint: Identifiable {
    let key: String      // "yyyy-MM"
    let label: String    // "Jul"
    let spent: Double
    let earned: Double
    var id: String { key }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var tab: Tab = .home
    /// Drives the add sheet. Lives here rather than in `RootView` so an empty
    /// state anywhere in the app can offer the tap that fills it.
    @Published var isAddingEntry = false
    /// Local saves only. Edits, incoming sync and undo should not replay the quill.
    let entryAdded = PassthroughSubject<String, Never>()
    /// Mirrors of the persisted store, republished whenever data changes
    /// locally or arrives from the partner's device.
    @Published private(set) var month = MonthDigest()
    @Published var caps: [String: Double] = [:]
    /// Everyone sharing the budget, oldest first.
    @Published private(set) var members: [Member] = []
    /// Which month every screen is showing. Defaults to the live one.
    @Published private(set) var selectedMonth = Date()
    /// Bills and paydays that repeat monthly, soonest day first.
    @Published private(set) var recurring: [Recurring] = []
    /// Loans and other balances owed, oldest first.
    @Published private(set) var loans: [Loan] = []
    /// What's being saved toward, oldest first.
    @Published private(set) var goals: [Goal] = []
    /// Challenges with their live standing, newest window first.
    @Published private(set) var challenges: [ChallengeProgress] = []
    /// Totals for the months leading up to `selectedMonth`, oldest first.
    @Published private(set) var history: [MonthPoint] = []
    /// Streaks and badges, derived fresh on every reload.
    @Published private(set) var wins = Wins()
    /// Badges earned since the wins sheet was last opened on this device.
    @Published private(set) var newBadgeIDs: Set<String> = []
    /// Where this month lands if nothing changes.
    @Published private(set) var forecast = Forecast()
    /// What to do about it. Rule-based today; the engine is swappable.
    @Published private(set) var suggestions: [Suggestion] = []
    /// Repeating charges found in the ledger.
    @Published private(set) var subscriptions: [DetectedSubscription] = []
    /// Every category including hidden ones, spending first, in user order.
    /// The published copy exists so views re-render; the actual lookups still
    /// go through `Bucket.named(_:)` and the registry behind it.
    @Published private(set) var categories: [Bucket] = []
    /// Entry id → everyone's reactions to it.
    @Published private(set) var reactions: [String: [Reaction]] = [:]
    /// Months the household has marked unrepresentative, keyed "yyyy-MM".
    @Published private(set) var monthFlags: [String: MonthFlag] = [:]
    /// Whether the app is running on the throwaway "look around first" data.
    @Published private(set) var isSampleHousehold = false
    /// Whether an unspent remainder carries into the next month.
    @Published private(set) var rolloverEnabled = false
    /// The most recent reversible change, and the line offered about it.
    @Published private(set) var undoPrompt: UndoPrompt?

    private let suggestionEngine: SuggestionEngine = RuleSuggestionEngine()
    /// Rebuilt on every reload from the household's own entries.
    private(set) var categorizer: CategorySuggesting = HistoryCategorizer(entries: [])
    private let queryEngine: QueryEngine = RuleQueryEngine()
    /// Full history, kept for questions that reach past the selected month.
    private var allEntries: [Entry] = []
    /// Anti-budget mode: one number instead of eight. A per-device view
    /// preference, so one partner simplifying doesn't simplify for everyone.
    @Published var isSimplified = UserDefaults.standard.bool(forKey: "antiBudgetMode") {
        didSet { UserDefaults.standard.set(isSimplified, forKey: "antiBudgetMode") }
    }
    /// Light/dark/system. Per-device like `isSimplified` — one partner reading
    /// in bed shouldn't flip the other partner's phone to dark.
    // Parenthesised: without it Swift reads the `didSet` brace as a trailing
    // closure on `.system`.
    @Published var appearance: Appearance = (UserDefaults.standard
        .string(forKey: "appearance")
        .flatMap(Appearance.init(rawValue:)) ?? .system) {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "appearance") }
    }
    /// Whether this device has joined/created a household yet. Drives the
    /// pairing gate in `RootView`.
    @Published private(set) var hasHousehold = false

    /// What iCloud is doing with this household's data. Starts as `.checking`
    /// because the account question can only be answered by asking iCloud.
    @Published private(set) var cloudStatus: CloudStatus = .checking

    private let store: BudgetStore
    private var membersByID: [String: Member] = [:]

    /// Caps used to seed a freshly created household. These total $3,110, which
    /// is wrong for most people and very wrong for some — `caps(forMonthlyTotal:)`
    /// rescales them to whatever the user actually has.
    static let defaultCaps: [String: Double] = [
        "housing": 1300, "food": 500, "transport": 250, "fun": 200,
        "shopping": 250, "personal": 150, "subs": 60, "savings": 400,
    ]

    static let defaultTotal: Double = defaultCaps.values.reduce(0, +)

    /// The default split scaled to a real monthly figure, rounded to whole
    /// dollars. Someone budgeting $600 a month gets a plan in their own units
    /// rather than one built for a $3,000 household.
    static func caps(forMonthlyTotal total: Double) -> [String: Double] {
        guard total > 0 else { return defaultCaps }
        let factor = total / defaultTotal
        return defaultCaps.mapValues { ($0 * factor).rounded() }
    }

    convenience init() { self.init(store: BudgetStore.shared) }

    init(store: BudgetStore) {
        self.store = store
        store.onChange = { [weak self] in self?.reload() }
        reload()
    }

    // MARK: - Pairing

    /// Creates the budget, with its creator as the first member and this
    /// device as theirs. `monthlyTotal` is genuinely optional: with
    /// nothing supplied the budget starts with **no limits at all** rather than
    /// a scaled guess, and the app runs in plain logging mode until there's
    /// enough real spending to propose limits from. Being asked to commit to a
    /// number before you've seen the app is the single most off-putting thing a
    /// budgeting app can do, and it was the first screen.
    func createHousehold(name: String, ownerName: String = "You",
                         monthlyTotal: Double? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let owner = ownerName.trimmingCharacters(in: .whitespaces)
        store.createHousehold(name: trimmed.isEmpty ? String(localized: "Together", comment: "Default budget name") : trimmed,
                              ownerName: owner.isEmpty ? "You" : owner,
                              defaultCaps: monthlyTotal.map(Self.caps(forMonthlyTotal:)) ?? [:])
        reload()
    }

    /// Fills the app with a worked example so it can be looked at before any
    /// decision is made about it. Nothing here survives "Start my own".
    func startLookingAround() {
        store.createHousehold(name: String(localized: "Sample budget"), ownerName: "You",
                              defaultCaps: Self.defaultCaps, isSample: true)
        var seatIDs = store.loadSnapshot().members.map(\.id)
        for (index, name) in ["Sam", "Alex"].enumerated() {
            if let member = store.addMember(name: name, colorIndex: index + 1) {
                seatIDs.append(member.id)
            }
        }
        guard !seatIDs.isEmpty else { return }
        for entry in Self.demoEntries {
            let seat = Int(entry.memberID) ?? 0
            store.addEntry(id: entry.id, date: entry.date, place: entry.place,
                           amount: entry.amount, bucket: entry.bucket,
                           memberID: seatIDs[seat % seatIDs.count], kind: entry.kind,
                           mood: entry.mood, note: entry.note,
                           createdAt: entry.createdAt)
        }
        reload()
    }

    /// Throws the sample away and returns to the welcome screen, so the user's
    /// own first entry isn't logged into a demo household alongside Sam's rent.
    func discardSampleAndStartOver() {
        store.deleteSampleHousehold()
        selectedMonth = Date()
        tab = .home
        dismissUndo()
        reload()
    }

    // MARK: - People

    /// This device's member, when it's known which one that is.
    var me: Member? { store.localMemberID.flatMap { membersByID[$0] } }

    /// Whether this device still has to say which member it is.
    ///
    /// Worth surfacing rather than leaving to be discovered, because everything
    /// keyed on "who am I" degrades quietly while it's unanswered: reactions
    /// can't be attributed and so aren't offered, `othersActiveToday` counts
    /// the user among the others and greets them for their own spending, and
    /// both `defaultMemberID` and `LogSpendIntent` file a new entry under
    /// whoever happens to be first in the household instead of under them.
    ///
    /// Only asked once there's more than one person, since with a household of
    /// one there's nothing to be wrong about.
    var needsLocalMember: Bool { members.count > 1 && me == nil }

    /// The member an entry belongs to, falling back to a grey placeholder so a
    /// row whose member was deleted elsewhere still renders.
    func member(_ id: String) -> Member { membersByID[id] ?? .unknown }

    /// Who a new entry should be attributed to by default.
    var defaultMemberID: String? { me?.id ?? members.first?.id }

    /// Everyone with what they've spent this month, in household order. Members
    /// who haven't spent anything are included with a zero, so the legend shows
    /// the whole household rather than only the active half of it.
    var memberTotals: [MemberTotal] {
        members.map { MemberTotal(member: $0, total: month.byMember[$0.id] ?? 0) }
    }

    /// First unused avatar colour, so a small household never repeats one.
    private var nextColorIndex: Int {
        let used = Set(members.map(\.colorIndex))
        return (0..<MemberStyle.all.count).first { !used.contains($0) } ?? members.count
    }

    func addMember(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        store.addMember(name: trimmed, colorIndex: nextColorIndex)
        reload()
    }

    func rename(_ id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed != membersByID[id]?.name else { return }
        store.updateMember(id: id, name: trimmed)
        reload()
    }

    /// Steps a member to the next avatar colour — the whole colour picker, in
    /// one tap.
    func cycleColor(_ id: String) {
        guard let member = membersByID[id] else { return }
        store.updateMember(id: id, colorIndex: (member.colorIndex + 1) % MemberStyle.all.count)
        reload()
    }

    /// Marks a member as this device's person.
    ///
    /// On a budget nobody has been invited into this is what it always was: a
    /// line in this device's preferences and nothing more. Once the budget is
    /// shared it also stamps the seat with this device's iCloud account, which
    /// is what stops two people claiming the same name and what lets somebody's
    /// iPad recognise its own seat without being asked a second time.
    ///
    /// Returns whether the seat was taken, so whoever asked can stay open on
    /// a refusal rather than close over an unanswered question.
    @discardableResult
    func setMe(_ id: String) -> Bool {
        guard store.claimMember(id: id) else {
            seatConflict = membersByID[id]?.name
            return false
        }
        reload()
        return true
    }

    /// Clears the "that seat is taken" message.
    func dismissSeatConflict() { seatConflict = nil }

    /// Everything this member logged goes with them — `entryCount(for:)` is what
    /// the confirmation dialog warns with. Reversible for the same reason
    /// everything else is: this is the single most expensive tap in the app.
    func removeMember(_ id: String) {
        guard let member = membersByID[id] else { return }
        let theirs = allEntries.filter { $0.memberID == id }
        offerUndo(.deletedMember(member, entries: theirs, wasMe: me?.id == id),
                  message: theirs.isEmpty ? "Removed \(member.name)."
                                          : "Removed \(member.name) and \(theirs.count) entries.")
        store.deleteMember(id: id)
        reload()
    }

    func entryCount(for id: String) -> Int { store.entryCount(memberID: id) }

    // MARK: - Sharing

    /// Every budget this device can open. More than one only happens once
    /// somebody who already had their own has been invited into another.
    @Published private(set) var households: [BudgetStore.HouseholdSummary] = []
    /// Everyone on the current budget's share, owner first. Empty when it
    /// hasn't been shared, which is the normal state.
    @Published private(set) var participants: [BudgetStore.ShareParticipant] = []
    /// Whether the current budget has been shared with anybody.
    @Published private(set) var isShared = false
    /// Whether this device may invite people. Only the owner can — a
    /// participant can't reshare, and a button that always fails is worse than
    /// no button.
    @Published private(set) var canInvite = false
    /// The name on a seat somebody else's iCloud account already sits in.
    @Published private(set) var seatConflict: String?
    /// What's become of an invite this device just opened.
    @Published private(set) var joining: JoinState = .idle
    /// A live share waiting to go in front of the user. Set by `prepareInvite`,
    /// consumed by the system share sheet.
    @Published var pendingShare: PreparedShare?
    /// Why an invite couldn't be made, in the app's own voice.
    @Published private(set) var shareError: String?

    enum JoinState: Equatable {
        case idle
        case joining
        case joined(String)
        case failed(String)
    }

    /// A minted `CKShare` and what it takes to present one.
    struct PreparedShare: Identifiable {
        let share: CKShare
        let container: CKContainer
        let title: String
        var id: String { share.recordID.recordName }
    }

    var currentHouseholdID: String? { store.selectedHouseholdID }
    var householdName: String { store.householdName }

    /// Whether this device is in a shared budget without having said which
    /// person on it is holding the phone. Everything keyed on "who am I"
    /// degrades quietly while that's unanswered — see `needsLocalMember`.
    var needsSeatClaim: Bool { isShared && me == nil }

    /// Seats nobody's phone is behind yet. What a joiner picks from.
    var unclaimedSeats: [Member] { members.filter { !$0.isClaimed } }

    /// Re-reads who's on the budget and whether it's shared. Cheap: the share
    /// record sits alongside the objects it covers, so this is a local lookup
    /// rather than a round trip.
    private func refreshSharing() {
        households = store.households()
        guard let id = currentHouseholdID else {
            participants = []
            isShared = false
            canInvite = false
            return
        }
        participants = store.participants(forHouseholdID: id)
        isShared = !participants.isEmpty
        canInvite = store.canInvite(toHouseholdID: id)
    }

    /// Points this device at a different budget it's already in.
    func switchHousehold(to id: String) {
        guard id != currentHouseholdID else { return }
        store.switchHousehold(to: id)
        selectedMonth = Date()
        tab = .home
        dismissUndo()
        reload()
    }

    /// Mints the share — or fetches the one this budget already has — and
    /// hands it to the system sheet.
    ///
    /// Deliberately done before the sheet is presented rather than inside its
    /// preparation handler, so a failure arrives as a sentence the user can act
    /// on instead of a spinner in a system sheet that dismisses itself.
    func prepareInvite() async {
        guard let id = currentHouseholdID else { return }
        shareError = nil
        do {
            let (share, container) = try await store.share(householdID: id)
            pendingShare = PreparedShare(share: share, container: container,
                                         title: store.householdName)
        } catch {
            shareError = error.localizedDescription
        }
    }

    func dismissShareError() { shareError = nil }

    /// Ends the share. Everyone who joined loses the budget; the owner keeps
    /// every row of it.
    func stopSharing() async {
        guard let id = currentHouseholdID else { return }
        do { try await store.stopSharing(householdID: id) }
        catch { shareError = error.localizedDescription }
        reload()
    }

    /// Leaves a budget somebody else owns. Their copy is untouched — including
    /// everything this person logged into it, which was always theirs.
    func leaveSharedBudget() async {
        guard let id = currentHouseholdID else { return }
        do { try await store.leaveShare(householdID: id) }
        catch { shareError = error.localizedDescription }
        selectedMonth = Date()
        tab = .home
        dismissUndo()
        reload()
    }

    /// Takes an invite the user has just opened, and opens the budget behind it.
    func accept(_ metadata: CKShare.Metadata) async {
        guard store.isCloudSyncActive else {
            joining = .failed(String(localized: "This phone isn't syncing with iCloud, so it can't join a shared budget. Sign in to iCloud in Settings and open the invite again."))
            return
        }
        joining = .joining
        do {
            guard let id = try await store.acceptShare(metadata) else {
                // Accepted, but the rows haven't mirrored down yet. Not an
                // error — saying so is better than a spinner that never ends.
                joining = .failed(String(localized: "You've joined, but the budget hasn't arrived on this phone yet. It'll appear shortly."))
                reload()
                return
            }
            store.switchHousehold(to: id)
            selectedMonth = Date()
            tab = .home
            reload()
            joining = .joined(store.householdName)
        } catch {
            joining = .failed(error.localizedDescription)
        }
    }

    func dismissJoinResult() { joining = .idle }

    /// Joins by adding yourself, for a budget whose owner didn't leave a seat
    /// with your name on it — which is most of them, since inviting somebody
    /// doesn't require having typed their name in first.
    func joinAsNewMember(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        guard let member = store.addMember(name: trimmed, colorIndex: nextColorIndex) else { return }
        store.claimMember(id: member.id)
        reload()
    }

    /// Asks iCloud who this device is, then lines the answer up with this
    /// device's seat. Runs at launch: without it the person who created the
    /// budget has an unclaimed seat, and their own second device sits at "which
    /// one of these is you?" being offered a seat it already owns.
    func adoptCloudIdentity() async {
        await store.refreshCloudUserRecordName()
        guard hasHousehold else { return }
        store.reconcileLocalMember()
        reload()
    }

    // MARK: - Live date context

    /// How many months of history the trend chart shows.
    private static let historyLength = 6

    var today: String { Fmt.isoDay(Date()) }
    var monthTitle: String { Fmt.monthTitle(selectedMonth) }
    var monthKey: String { Fmt.isoMonth(selectedMonth) }
    var previousMonthName: String { Fmt.monthName(Self.month(before: selectedMonth)) }

    /// Whether the selected month is the live one. Pace, safe-daily and
    /// days-left only mean anything when it is.
    var isCurrentMonth: Bool { monthKey == Fmt.isoMonth(Date()) }

    /// Days the rest of the month's money has to cover, today included —
    /// today isn't over, so it's still a day to spend in.
    ///
    /// This used to count from tomorrow, which disagreed with itself at both
    /// ends: the 29th and the 30th both said "1 day to go", and the weekly
    /// figure multiplied a tomorrow-onward daily allowance by a today-onward
    /// count of days, overstating the week by a day's worth. Ask already
    /// counted this way.
    var daysLeft: Int {
        let cal = Calendar.current
        let now = Date()
        let total = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        return max(1, total - cal.component(.day, from: now) + 1)
    }

    /// There's nothing to show past the current month, so forward stops there.
    var canGoForward: Bool { !isCurrentMonth }

    func stepMonth(_ delta: Int) {
        guard let next = Calendar.current.date(byAdding: .month, value: delta, to: selectedMonth)
        else { return }
        // Never walk into the future.
        guard Fmt.isoMonth(next) <= Fmt.isoMonth(Date()) else { return }
        selectedMonth = next
        reload()
    }

    func goToCurrentMonth() {
        guard !isCurrentMonth else { return }
        selectedMonth = Date()
        reload()
    }

    /// The day the mirrors were last rebuilt on, and whether the month on
    /// screen was the live one at the time.
    private var loadedDay = ""
    private var wasShowingLiveMonth = true

    /// Catches the app up when it comes forward on a later day than it last
    /// looked at.
    ///
    /// Nothing else would. iOS keeps the app in memory for days, and every
    /// figure that depends on "today" — the streak, the forecast, which
    /// challenges are running, which bills have come due — is worked out at
    /// reload, which only a write or a sync ever triggered. Left open on the
    /// 31st and picked up on the 1st, the app sat on last month calling it
    /// finished, and filed the next thing logged into a month that wasn't on
    /// screen.
    ///
    /// Someone who had deliberately stepped back to an earlier month stays
    /// there; only a screen that was following the live month moves with it.
    /// That half lives in `reload`, so a sync that happens to land first on
    /// the new day can't use up the chance to make the move.
    func refreshIfDayChanged() {
        guard Fmt.isoDay(Date()) != loadedDay else { return }
        reload()
    }

    private static func month(before date: Date) -> Date {
        Calendar.current.date(byAdding: .month, value: -1, to: date) ?? date
    }

    // MARK: - Derived values

    var spent: Double { month.spent }
    var earned: Double { month.earned }
    var net: Double { month.net }
    var capTotal: Double { caps.values.reduce(0, +) }

    // MARK: Anti-budget

    /// Standing commitments — rent, subscriptions, savings transfers. In
    /// anti-budget mode these are treated as handled, not as decisions.
    var committed: Double {
        // Hidden included, to stay consistent with `capTotal`: hiding a
        // category doesn't clear its limit, so its money is still spoken for.
        CategoryRegistry.allIncludingHidden
            .filter { $0.kind == .expense && $0.cadence == .fixed }
            .reduce(0) { $0 + (caps[$1.id] ?? 0) }
    }

    /// Everything not already spoken for: the only number anti-budget mode shows.
    var funMoney: Double { max(0, capTotal - committed) }
    var funSpent: Double { month.discretionarySpent }
    var funLeft: Double { funMoney - funSpent }
    var funDaily: Double {
        max(0, funLeft - reservedForBills(discretionaryOnly: true)) / Double(daysLeft)
    }

    /// Where the fun money lands if the rest of the month goes like the part
    /// so far. The run-rate half of `Forecast` only: bills stay out of it,
    /// because the simplified view's whole premise is that they're handled.
    var funProjected: Double {
        guard isCurrentMonth else { return funSpent }
        let cal = Calendar.current
        let now = Date()
        let today = cal.component(.day, from: now)
        let days = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        return funSpent / Double(max(today, 1)) * Double(days)
    }

    /// Even spread of the live month's plan across its days — the yardstick a
    /// daily streak is measured against.
    ///
    /// The live month's, whichever month is on screen, because the streak is
    /// always the live month's too. Reading the selected month instead meant
    /// that browsing back to February re-judged this month's days against
    /// February's plan and February's length, and the streak changed under
    /// someone who had only gone to look at something.
    var dailyAllowance: Double {
        let days = Calendar.current.range(of: .day, in: .month, for: Date())?.count ?? 30
        return liveCaps.values.reduce(0, +) / Double(days)
    }

    /// The live month's limits, whichever month is on screen. `caps` itself
    /// when that *is* the live month, so an edit shows up before the reload
    /// that follows it; otherwise the copy that reload worked out.
    private var liveCaps: [String: Double] { isCurrentMonth ? caps : loadedLiveCaps }
    private var loadedLiveCaps: [String: Double] = [:]
    var left: Double { max(0, plannedTotal - spent) }
    var safeDaily: Double { max(0, left - reservedForBills()) / Double(daysLeft) }

    // MARK: Bills still to come
    //
    // `left` is the plan minus what's been spent, and a bill that posts on the
    // 20th hasn't been spent on the 3rd. So for most of the month the rent was
    // counted as money to spread across the remaining days, and "a day from
    // here" was at its most generous exactly when it was least true.
    //
    // The bills come out of the *daily* figure and nowhere else. What's left
    // of the plan is still what's left of the plan — that's the number Budget
    // shows against the planned total — but nobody should be told they can
    // spend the rent at a rate of $40 a day.
    //
    // This is the opposite call from goals (see below), and for a reason: a
    // goal contribution is an intention the app never sees happen, while a
    // recurring bill is an entry the app is going to write itself.

    /// Recurring bills due later this month that haven't posted, soonest first.
    /// Always the live month's, like the forecast: a bill is only "still to
    /// come" relative to today.
    var billsStillToCome: [Recurring] {
        let now = Date()
        let today = Calendar.current.component(.day, from: now)
        return recurring
            .filter { $0.isStillToCome(in: Fmt.isoMonth(now), after: today) }
            .sorted { $0.dayOfMonth < $1.dayOfMonth }
    }

    /// How much of what's left those bills will take.
    ///
    /// Each bill is held against its own category's remaining room and no
    /// further. A bill filed under a category with no limit was never in the
    /// plan, so there's nothing of the plan's to hold back for it; and one
    /// bigger than its category has left can only claim what's there — the
    /// rest will show up as that category going past its limit, which is a
    /// different message and already has its own place.
    ///
    /// `discretionaryOnly` is for the simplified view, whose figure leaves the
    /// fixed categories out wholesale and so only needs the rest.
    func billReserve(discretionaryOnly: Bool = false) -> (amount: Double, bills: [Recurring]) {
        guard isCurrentMonth else { return (0, []) }
        var amount = 0.0
        var counted: [Recurring] = []
        for (bucket, bills) in Dictionary(grouping: billsStillToCome, by: \.bucket) {
            if discretionaryOnly, Bucket.named(bucket).cadence == .fixed { continue }
            let room = max(0, (caps[bucket] ?? 0) - (month.totals[bucket] ?? 0))
            guard room > 0 else { continue }
            amount += min(bills.reduce(0) { $0 + $1.amount }, room)
            counted += bills
        }
        return (amount, counted.sorted { $0.dayOfMonth < $1.dayOfMonth })
    }

    func reservedForBills(discretionaryOnly: Bool = false) -> Double {
        billReserve(discretionaryOnly: discretionaryOnly).amount
    }

    // MARK: Goals against the plan
    //
    // A goal's monthly contribution used to live on its own sheet and reach
    // nothing else: it wasn't in `committed`, so it didn't reduce `funMoney`,
    // and it wasn't in `plannedTotal`. Somebody putting $300 a month toward an
    // emergency fund had $300 less to spend and safe-to-spend didn't know it.
    //
    // The fix is deliberately *not* to fold the contribution into `committed`.
    // A contribution is an intention, not a booked expense — no money has left
    // the account — and quietly shrinking someone's spending money on the
    // strength of a figure they typed once would be the app inventing a debit
    // it never saw. That is the same class of lie as a progress bar that
    // guesses, which `Goal` already refuses to draw.
    //
    // So the promise is stated beside the spending figure rather than silently
    // subtracted from it. Both numbers now appear together, in the right
    // relationship, and the reader does the reconciling the app declines to do
    // on their behalf. `funLeft` and `left` are untouched: every streak, badge
    // and forecast that reads them keeps measuring what was actually spent.

    /// What would be left if this month's goal contributions were honoured in
    /// full. May go negative — that's the useful case, and the one worth
    /// showing, so it isn't clamped.
    var funLeftAfterGoals: Double { funLeft - promisedToGoals }

    /// The same subtraction against the whole plan rather than the fun money.
    var leftAfterGoals: Double { left - promisedToGoals }

    // MARK: Weekly framing
    //
    // A month is a long, abstract unit — "$840 left" over 19 days is hard to
    // convert into a decision at a till. A week is a thing people can actually
    // hold in their heads, so the same allowance is offered in both units and
    // the user can lead with whichever they think in.

    /// Days remaining in the current week, today included.
    var daysLeftInWeek: Int {
        guard isCurrentMonth else { return 7 }
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: Date())
        let firstDay = calendar.firstWeekday
        let elapsed = (weekday - firstDay + 7) % 7
        // Never promise more days than the month itself has left.
        return max(1, min(7 - elapsed, daysLeft))
    }

    /// What's safe to spend between now and the end of the week.
    var weeklyAllowance: Double { safeDaily * Double(daysLeftInWeek) }

    /// The same, out of the fun money — what the simplified view has to quote,
    /// or its weekly line promises more than the figure above it says is free
    /// for the whole rest of the month.
    var funWeeklyAllowance: Double { funDaily * Double(daysLeftInWeek) }

    /// Whether the weekly figure actually tells you anything the monthly one
    /// didn't. In the last few days of a month the two coincide, and repeating
    /// the same number under a different label is noise pretending to be help.
    var weeklyFramingIsUseful: Bool {
        isCurrentMonth && daysLeft > daysLeftInWeek
    }

    /// Spending since the start of the current week. One-offs stay out, as
    /// they do from every other spending figure; `discretionaryOnly` leaves out
    /// the fixed bills too, for the simplified view that treats them as handled.
    func spentThisWeek(discretionaryOnly: Bool = false) -> Double {
        guard isCurrentMonth else { return 0 }
        let calendar = Calendar.current
        guard let weekStart = calendar.dateInterval(of: .weekOfYear, for: Date())?.start
        else { return 0 }
        let startKey = Fmt.isoDay(weekStart)
        return month.entries
            .filter { $0.kind == .expense && !$0.belowTheLine && $0.date >= startKey }
            .filter { !discretionaryOnly || Bucket.named($0.bucket).cadence == .variable }
            .reduce(0) { $0 + $1.amount }
    }

    /// Change in spending against the previous month. `nil` when there's nothing
    /// to compare against, so the header can omit the badge rather than show a
    /// meaningless figure.
    var monthOverMonth: (percent: Int, isDown: Bool)? {
        let previousKey = Fmt.isoMonth(Self.month(before: selectedMonth))
        // Comparing against a month the user has told us was strange produces a
        // number that's technically correct and completely misleading.
        guard !isUnusual(previousKey), !isSelectedMonthUnusual else { return nil }
        // A month in progress is measured against last month *to the same
        // day*. Against last month's whole total, every month read as a steep
        // drop until its last week — "↓ 60% vs August" on the 8th, in the
        // encouraging colour, about a month that was going exactly the same.
        //
        // And not at all for the first few days, the same quiet spell the
        // pace maths keeps (DESIGN-NOTES §2): two receipts against two
        // receipts is decided by which side of the 1st the rent landed on.
        if isCurrentMonth,
           Calendar.current.component(.day, from: Date()) < Self.minimumDaysForComparison {
            return nil
        }
        let previous = isCurrentMonth ? month.previousSpentToDate : month.previousSpent
        guard previous > 0 else { return nil }
        let change = Fmt.whole(((month.spent - previous) / previous) * 100)
        guard change != 0 else { return nil }
        return (abs(change), change < 0)
    }

    /// Days into a month before it's compared with the last one.
    private static let minimumDaysForComparison = 5

    /// Below this many purchases the ranking turns over with every entry, and a
    /// "takeaway" is really just the last thing somebody bought wearing a
    /// percentage.
    private static let minimumEntriesForTakeaway = 4

    /// One readable thing about where the month's money actually went, for the
    /// line under the total. `nil` whenever the honest answer is "not enough to
    /// say yet" — with two purchases logged, "Food & Drink is 100% of the
    /// total" is arithmetic dressed up as a pattern.
    var spendTakeaway: String? {
        guard spent > 0 else { return nil }
        let logged = month.entries.filter { $0.kind == .expense && !$0.belowTheLine }
        guard logged.count >= Self.minimumEntriesForTakeaway else { return nil }
        return Copy.takeaway(shares: month.ranked.map {
            (label: $0.bucket.label, share: $0.total / spent * 100)
        })
    }

    // MARK: - Bindings & mutations (write through to the store)

    /// Sets a category's limit for the month on screen. 0 means no limit.
    ///
    /// Clamped rather than trusted: a negative limit propagates into
    /// `capTotal`, `left`, `safeDaily` and the pace maths as a silently
    /// nonsensical plan, and a paste or a Shortcut can hand over anything.
    func setCap(_ id: String, to amount: Double) {
        let newValue = amount.isFinite ? min(max(amount, 0), Fmt.maxAmount) : 0
        caps[id] = newValue                 // optimistic UI update
        store.setCap(bucket: id, month: monthKey, amount: newValue)
        // A new limit deserves a fresh judgement — raising a limit should
        // let the 80% warning fire again against the new headroom.
        Notifier.shared.resetCapAlerts(bucketID: id, month: monthKey)
    }

    // MARK: - Forgiveness
    //
    // Budgets break. An app that can only report the breakage trains people to
    // stop looking; these are the three ways out that a spreadsheet doesn't
    // have — move the money, carry the slack forward, or say the month was
    // strange and have the app believe you.

    /// Moves headroom from one category to another for the selected month. The
    /// plan total is unchanged: this is a reallocation, not a raise, which is
    /// what makes it an honest answer to being over in one place.
    func moveBudget(from source: String, to destination: String, amount: Double) {
        guard amount > 0, source != destination else { return }
        let fromPrevious = caps[source] ?? 0
        let toPrevious = caps[destination] ?? 0
        guard fromPrevious >= amount else { return }

        offerUndo(.capsMoved(from: source, to: destination, month: monthKey,
                             fromPrevious: fromPrevious, toPrevious: toPrevious),
                  message: "Moved \(Fmt.money(amount)) to \(Bucket.named(destination).label).")
        store.setCap(bucket: source, month: monthKey, amount: fromPrevious - amount)
        store.setCap(bucket: destination, month: monthKey, amount: toPrevious + amount)
        Notifier.shared.resetCapAlerts(bucketID: destination, month: monthKey)
        Haptics.saved()
        reload()
    }

    /// How much could be taken from a category without pushing it over what's
    /// already been spent there — you can't lend out money you've spent.
    func movableAmount(from bucketID: String) -> Double {
        max(0, (caps[bucketID] ?? 0) - (month.totals[bucketID] ?? 0))
    }

    /// Categories with headroom to lend, biggest first.
    func donorBuckets(excluding bucketID: String) -> [(bucket: Bucket, available: Double)] {
        Bucket.all
            .filter { $0.id != bucketID }
            .map { ($0, movableAmount(from: $0.id)) }
            .filter { $0.1 >= 5 }
            .sorted { $0.1 > $1.1 }
    }

    func setRollover(_ enabled: Bool) {
        store.setRollover(enabled)
        reload()
    }

    /// What last month left on the table, carried in when rollover is on. Only
    /// ever positive — carrying an *overspend* forward would be a punishment
    /// mechanic, and this feature exists to be the opposite of one.
    var rollover: Double {
        guard rolloverEnabled, isCurrentMonth, previousPlanTotal > 0 else { return 0 }
        return max(0, previousPlanTotal - month.previousSpent)
    }

    /// Last month's plan total, worked out at reload. `rollover` sits under
    /// `left`, which half of Home reads, and it used to go to the store for
    /// this on every one of those reads.
    private var previousPlanTotal: Double = 0

    /// The plan as it actually stands this month, rollover included.
    var plannedTotal: Double { capTotal + rollover }

    // MARK: Unusual months

    func isUnusual(_ monthKey: String) -> Bool { monthFlags[monthKey]?.isUnusual ?? false }
    var isSelectedMonthUnusual: Bool { isUnusual(monthKey) }
    var selectedMonthReason: String { monthFlags[monthKey]?.reason ?? "" }

    /// Marks the selected month as unrepresentative. It keeps its entries and
    /// its totals — it happened — but drops out of streaks, badges and the
    /// month-over-month comparison.
    func markMonthUnusual(_ isUnusual: Bool, reason: String = "") {
        store.setMonthFlag(month: monthKey, isUnusual: isUnusual, reason: reason)
        reload()
    }

    // MARK: Suggested limits

    /// Whether there's enough real spending to propose a plan from: ten
    /// expenses, across at least a fortnight. Ten is roughly where the
    /// categories stop being noise. The fortnight is what the copy has always
    /// promised — "once it's seen a few weeks" — and what stops one busy first
    /// weekend being stretched into a month.
    var canSuggestPlan: Bool {
        guard !hasPlan else { return false }
        let expenses = planningExpenses
        return expenses.count >= 10 && daysCovered(by: expenses) >= Self.minimumDaysForSuggestion
    }

    private static let minimumDaysForSuggestion = 14
    private static let averageMonthLength = 30.44

    /// The spending a plan is measured against — so, not one-offs. A laptop
    /// marked as never part of the plan shouldn't become a Shopping limit.
    private var planningExpenses: [Entry] {
        allEntries.filter { $0.kind == .expense && !$0.belowTheLine }
    }

    /// Days from the earliest of these entries to today, both ends included.
    private func daysCovered(by entries: [Entry]) -> Int {
        guard let first = entries.compactMap({ Fmt.day(from: $0.date) }).min() else { return 0 }
        return (Calendar.current.dateComponents([.day], from: first, to: Date()).day ?? 0) + 1
    }

    /// Limits derived from what the household has actually spent, rather than
    /// from a number they had to invent before they'd seen the app. Each
    /// category is its own average monthly spend, rounded up to something
    /// memorable, with a little headroom so the first month isn't a failure by
    /// construction.
    ///
    /// Averaged over the time the history actually covers, not the calendar
    /// months it touches. Counting months treated a household that started on
    /// the 12th as having a whole month behind it, and proposed limits the size
    /// of a fortnight's spending — the exact first-month failure the headroom
    /// is there to prevent.
    func suggestedPlan() -> [String: Double] {
        let expenses = planningExpenses
        guard !expenses.isEmpty else { return Self.defaultCaps }

        var byBucket: [String: Double] = [:]
        var monthsSeen: [String: Set<String>] = [:]
        for entry in expenses {
            byBucket[entry.bucket, default: 0] += entry.amount
            monthsSeen[entry.bucket, default: []].insert(String(entry.date.prefix(7)))
        }
        // Floored at the fortnight `canSuggestPlan` waits for, so the stretch
        // from part of a month to a whole one is never more than about double.
        let covered = Double(max(daysCovered(by: expenses), Self.minimumDaysForSuggestion))
        let months = covered / Self.averageMonthLength

        // Only propose limits for categories that are actually on offer —
        // suggesting one for a category the user has hidden would put a number
        // on the plan with no row anywhere to change it.
        let offerable = Set(expenseCategories.map(\.id))
        var plan: [String: Double] = [:]
        for (bucket, total) in byBucket where offerable.contains(bucket) {
            // A fixed bill lands once a month whatever day logging began, so it
            // averages over the months it turned up in. Stretched by days like
            // everything else, rent logged in someone's first fortnight would
            // come back as two rents a month.
            let span = Bucket.named(bucket).cadence == .fixed
                ? Double(max(monthsSeen[bucket]?.count ?? 1, 1))
                : months
            let monthly = total / span * 1.1        // 10% headroom
            guard monthly >= 1 else { continue }
            // Round to a figure someone would actually say out loud.
            let step: Double = monthly < 100 ? 10 : (monthly < 500 ? 25 : 50)
            plan[bucket] = (monthly / step).rounded(.up) * step
        }
        return plan
    }

    /// Writes a whole plan at once, for the suggestion flow and onboarding.
    func applyPlan(_ plan: [String: Double]) {
        for (bucket, amount) in plan {
            store.setCap(bucket: bucket, month: monthKey, amount: amount)
        }
        Haptics.saved()
        reload()
    }

    /// `day` is when the money went, which is often not when it's logged —
    /// last night's dinner, typed in over breakfast. Never later than today:
    /// every screen treats a future entry as impossible, and counts it anyway.
    func addEntry(place: String, amount: Double, bucket: String,
                  memberID: String, kind: EntryKind = .expense, mood: Mood? = nil,
                  note: String = "", belowTheLine: Bool = false,
                  isPrivate: Bool = false, on day: Date = Date()) {
        let id = UUID().uuidString
        store.addEntry(id: id, date: Fmt.isoDay(min(day, Date())), place: place,
                       amount: amount, bucket: bucket, memberID: memberID,
                       kind: kind, mood: mood, note: note,
                       belowTheLine: belowTheLine, isPrivate: isPrivate)
        Haptics.saved()
        reload()
        entryAdded.send(id)
    }

    /// `day` moves the entry to another date; `nil` leaves it where it was.
    func updateEntry(_ entry: Entry, place: String, amount: Double, bucket: String,
                     memberID: String, kind: EntryKind, mood: Mood?, note: String,
                     belowTheLine: Bool, isPrivate: Bool, on day: Date? = nil) {
        offerUndo(.editedEntry(before: entry), message: "Changes to \(entry.place) saved.")
        store.updateEntry(id: entry.id,
                          date: day.map { Fmt.isoDay(min($0, Date())) } ?? entry.date,
                          place: place, amount: amount,
                          bucket: bucket, memberID: memberID, kind: kind, mood: mood,
                          note: note, belowTheLine: belowTheLine, isPrivate: isPrivate)
        Haptics.saved()
        reload()
    }

    func delete(_ id: String) {
        guard let entry = allEntries.first(where: { $0.id == id }) else { return }
        offerUndo(.deletedEntry(entry, reactions: reactions[id] ?? []),
                  message: "Deleted \(entry.place).")
        store.delete(id: id)
        Haptics.undone()
        reload()
    }

    // MARK: - Undo
    //
    // Every destructive action in the app routes through here. The point isn't
    // really recovery — most deletions are deliberate — it's that people tap
    // more freely, and explore more, when they can see that a mistake costs one
    // tap to fix. An app you're afraid to touch is an app you stop opening.

    /// What's on offer in the toast. `id` changes on every new prompt so the
    /// dismissal timer restarts rather than inheriting the last one's deadline.
    struct UndoPrompt: Identifiable, Equatable {
        let id = UUID()
        let message: String
    }

    /// The inverse of whatever was just done. Stored as data rather than a
    /// closure so nothing captures `self` and the whole thing stays inspectable.
    private enum UndoableChange {
        case deletedEntry(Entry, reactions: [Reaction])
        case editedEntry(before: Entry)
        case deletedRecurring(Recurring)
        case deletedLoan(Loan)
        case deletedGoal(Goal)
        case deletedMember(Member, entries: [Entry], wasMe: Bool)
        case capsMoved(from: String, to: String, month: String,
                       fromPrevious: Double, toPrevious: Double)
        case categoryChanged(before: Bucket)
        case categoryDeleted(Bucket)
    }

    private var pendingUndo: UndoableChange?
    private var undoExpiry: Task<Void, Never>?

    /// How long the offer stands. This was 7s and that turned out to be too
    /// quick: the window has to cover noticing the toast, reading it, deciding,
    /// and then reaching the button — and it's covering part of the list the
    /// whole time, so a miss means tapping whatever was underneath.
    private static let undoWindow: Duration = .seconds(12)

    private func offerUndo(_ change: UndoableChange, message: LocalizedStringResource) {
        pendingUndo = change
        undoPrompt = UndoPrompt(message: String(localized: message))
        undoExpiry?.cancel()
        undoExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.undoWindow)
            guard !Task.isCancelled else { return }
            self?.dismissUndo()
        }
    }

    func dismissUndo() {
        undoExpiry?.cancel()
        undoExpiry = nil
        pendingUndo = nil
        // Deliberately not `withAppAnimation`: this drives the toast's removal,
        // and the toast is the one view that still wants animating under Reduce
        // Motion — it swaps its slide for a cross-fade rather than dropping to
        // nothing (see `UndoToast`). Suppressing the animation here would take
        // the fade away too and make it vanish mid-read.
        withAnimation(.easeOut(duration: 0.2)) { undoPrompt = nil }
    }

    func undo() {
        guard let change = pendingUndo else { return }
        switch change {
        case let .deletedEntry(entry, reactions):
            restore(entry)
            for reaction in reactions {
                store.toggleReaction(entryID: entry.id, memberID: reaction.memberID,
                                     kind: reaction.kind)
            }

        case let .editedEntry(before):
            store.updateEntry(id: before.id, date: before.date, place: before.place,
                              amount: before.amount, bucket: before.bucket,
                              memberID: before.memberID, kind: before.kind,
                              mood: before.mood, note: before.note,
                              belowTheLine: before.belowTheLine,
                              isPrivate: before.isPrivate)

        case let .deletedRecurring(item):
            store.saveRecurring(item)

        case let .deletedLoan(loan):
            store.saveLoan(loan)

        case let .deletedGoal(goal):
            store.saveGoal(goal)

        case let .deletedMember(member, entries, wasMe):
            // The member row has to exist again before its entries can point at
            // it, and the id must be the original or every entry orphans.
            store.restoreMember(member)
            entries.forEach(restore)
            // Removing yourself also made this device forget which member it
            // is, and putting the row back doesn't remind it.
            if wasMe { store.localMemberID = member.id }

        case let .capsMoved(from, to, month, fromPrevious, toPrevious):
            store.setCap(bucket: from, month: month, amount: fromPrevious)
            store.setCap(bucket: to, month: month, amount: toPrevious)

        // Both restore by id, so an edit and a delete are the same write —
        // `saveCategory` inserts when the row is gone and updates when it isn't.
        case let .categoryChanged(before):
            store.saveCategory(before)

        case let .categoryDeleted(bucket):
            store.saveCategory(bucket)
        }
        Haptics.undone()
        dismissUndo()
        reload()
    }

    private func restore(_ entry: Entry) {
        store.addEntry(id: entry.id, date: entry.date, place: entry.place,
                       amount: entry.amount, bucket: entry.bucket,
                       memberID: entry.memberID, kind: entry.kind, mood: entry.mood,
                       note: entry.note, belowTheLine: entry.belowTheLine,
                       isPrivate: entry.isPrivate, createdAt: entry.createdAt)
    }

    // MARK: - Your data
    //
    // The two obligations that come with keeping everything on-device: a way
    // to take it with you, and a way to destroy it. Both operate on the whole
    // ledger, not the selected month.

    /// A file ready for the share sheet.
    struct ExportFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    func exportCSV() -> ExportFile? {
        let csv = DataExport.csv(entries: store.loadSnapshot().entries) { [weak self] id in
            self?.member(id).name ?? String(localized: "Someone")
        }
        guard let data = csv.data(using: .utf8) else { return nil }
        let name = DataExport.filename(budget: store.householdName, ext: "csv")
        return DataExport.writeTemporary(data, named: name).map(ExportFile.init)
    }

    func exportJSON() -> ExportFile? {
        let snapshot = store.loadSnapshot()
        guard let data = DataExport.json(
            name: store.householdName,
            entries: snapshot.entries,
            categories: snapshot.categories,
            members: snapshot.members,
            caps: store.allCaps(),
            recurring: snapshot.recurring,
            loans: snapshot.loans,
            goals: snapshot.goals,
            challenges: snapshot.challenges,
            monthFlags: snapshot.monthFlags,
            reactions: snapshot.reactions,
            rolloverEnabled: snapshot.rolloverEnabled
        ) else { return nil }
        let name = DataExport.filename(budget: store.householdName, ext: "json")
        return DataExport.writeTemporary(data, named: name).map(ExportFile.init)
    }

    /// How many entries are marked private, for the export warning.
    ///
    /// A private entry is the one thing the app promises nobody else will see,
    /// and an export is the one place that promise passes out of the app's
    /// hands. The file has to keep them — a backup that quietly drops rows
    /// isn't a backup — so the export screen says so instead, and only when
    /// there's actually something to say.
    ///
    /// Note the promise is "nobody else sees it", not "it stays on this phone".
    /// A private entry is kept out of the *shared* store, so no one you invited
    /// can reach it — but it still lives in the owner's own private database
    /// and mirrors to their other devices. Earlier copy on the welcome and
    /// export screens claimed the stronger thing, which the privacy policy
    /// then contradicted.
    var privateEntryCount: Int { allEntries.filter(\.isPrivate).count }

    /// How much there is to lose, for the confirmation copy. Vague warnings get
    /// dismissed; a count of what's about to go does not.
    var dataFootprint: (entries: Int, people: Int, months: Int) {
        let months = Set(allEntries.map { String($0.date.prefix(7)) })
        return (allEntries.count, members.count, months.count)
    }

    /// Destroys everything, irreversibly — in iCloud where it's mirrored
    /// there, then on this device. Deliberately offers no undo: `offerUndo` is
    /// for slips, and this one is guarded by typing the word instead.
    ///
    /// The outcome is the real answer rather than an assumption that nothing
    /// threw. If iCloud couldn't be cleared, nothing has been deleted and the
    /// app is exactly as it was.
    func eraseEverything() async -> BudgetStore.EraseOutcome {
        dismissUndo()
        let outcome = await store.eraseEverything()
        if case .cloudUnreachable = outcome { return outcome }
        // An export is the most complete copy the app ever makes. Leaving one
        // in the temporary directory would mean the single most revealing file
        // is the one thing that survives being erased.
        DataExport.purgeAllExports()
        // So is a reminder that names the rent, or a banner still sitting in
        // Notification Centre saying what a category has cost this month.
        Notifier.shared.removeAll()
        revealedTabs = []
        isSimplified = false
        selectedMonth = Date()
        tab = .home
        reload()
        return outcome
    }

    // MARK: - Categories
    //
    // Categories are the household's own list, not a fixed eight. Built-ins are
    // seeded rows like any other and can be renamed, recoloured, re-iconed,
    // reordered, hidden and reset — the one thing that never changes is a
    // category's id, because every entry, cap, recurring item and challenge in
    // the ledger points at it.

    func categories(for kind: EntryKind, includeHidden: Bool = false) -> [Bucket] {
        categories.filter { $0.kind == kind && (includeHidden || !$0.isHidden) }
    }

    var expenseCategories: [Bucket] { categories(for: .expense) }
    func hiddenCategories(for kind: EntryKind) -> [Bucket] {
        categories.filter { $0.kind == kind && $0.isHidden }
    }

    /// A blank category ready to be filled in, pre-styled so it looks like part
    /// of the set rather than a placeholder the user has to decorate.
    func draftCategory(for kind: EntryKind) -> Bucket {
        let colour = CategoryColor.leastUsed(among: categories.filter { $0.kind == kind })
        let next = (categories.filter { $0.kind == kind }.map(\.sortOrder).max() ?? -1) + 1
        return Bucket(id: "cat-" + UUID().uuidString, label: "", hex: colour.hex,
                      light: colour.light,
                      symbol: kind == .income ? "banknote.fill" : "tag.fill",
                      cadence: .variable, kind: kind, isBuiltIn: false, sortOrder: next)
    }

    /// Creates or updates. Rejects an empty name rather than storing one, since
    /// a nameless category is unpickable everywhere it appears.
    func saveCategory(_ bucket: Bucket) {
        let trimmed = bucket.label.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let existing = categories.first { $0.id == bucket.id }
        if let existing {
            offerUndo(.categoryChanged(before: existing),
                      message: "Updated \(existing.label).")
        }
        store.saveCategory(Bucket(id: bucket.id, label: trimmed, hex: bucket.hex,
                                  light: bucket.lightHex, symbol: bucket.symbol,
                                  cadence: bucket.cadence, kind: bucket.kind,
                                  isHidden: bucket.isHidden, isBuiltIn: bucket.isBuiltIn,
                                  sortOrder: bucket.sortOrder))
        Haptics.saved()
        reload()
    }

    /// Hiding is the safe counterpart to deleting: the category stops being
    /// offered anywhere, but every entry ever filed under it keeps rendering as
    /// itself and keeps counting toward the month's totals.
    /// Whether hiding this one would leave its direction with nothing to pick.
    /// The add sheet has to be able to offer *something*, so the last visible
    /// category in a list stays — the same reason the last person on the budget
    /// can't be removed.
    func canHideCategory(_ id: String) -> Bool {
        guard let bucket = categories.first(where: { $0.id == id }) else { return false }
        return bucket.isHidden || categories(for: bucket.kind).count > 1
    }

    func setCategoryHidden(_ hidden: Bool, id: String) {
        guard let bucket = categories.first(where: { $0.id == id }),
              !hidden || canHideCategory(id) else { return }
        offerUndo(.categoryChanged(before: bucket),
                  message: hidden ? "Hid \(bucket.label)." : "\(bucket.label) is back.")
        store.saveCategory(Bucket(id: bucket.id, label: bucket.label, hex: bucket.hex,
                                  light: bucket.lightHex, symbol: bucket.symbol,
                                  cadence: bucket.cadence, kind: bucket.kind,
                                  isHidden: hidden, isBuiltIn: bucket.isBuiltIn,
                                  sortOrder: bucket.sortOrder))
        Haptics.selected()
        reload()
    }

    /// What still points at a category, and therefore whether deleting it would
    /// leave holes in the ledger. Asks the store, so it's for the moment of
    /// deciding — a row that only wants to say how much is filed under it
    /// should use `entryCount(inCategory:)`.
    func categoryUsage(_ id: String) -> (entries: Int, caps: Int,
                                         recurring: Int, challenges: Int) {
        store.references(categoryID: id)
    }

    /// How many entries are filed under a category, from the ledger already in
    /// memory. The category list shows this on every row, every time it draws.
    func entryCount(inCategory id: String) -> Int { entryCountByBucket[id] ?? 0 }

    private var entryCountByBucket: [String: Int] = [:]

    /// Whether this category can be removed outright rather than hidden. A
    /// built-in never can — resetting it is the equivalent, and its id may be
    /// referenced by the keyword categoriser.
    func canDeleteCategory(_ id: String) -> Bool {
        guard let bucket = categories.first(where: { $0.id == id }), !bucket.isBuiltIn,
              // Deleting the last visible one would leave nothing to file
              // against, exactly as hiding it would.
              bucket.isHidden || categories(for: bucket.kind).count > 1
        else { return false }
        let usage = categoryUsage(id)
        return usage.entries == 0 && usage.caps == 0
            && usage.recurring == 0 && usage.challenges == 0
    }

    func deleteCategory(_ id: String) {
        guard canDeleteCategory(id),
              let bucket = categories.first(where: { $0.id == id }) else { return }
        offerUndo(.categoryDeleted(bucket), message: "Deleted \(bucket.label).")
        store.deleteCategory(id: id)
        reload()
    }

    /// Puts a built-in back to the label, colour, icon and cadence it shipped
    /// with. Its position and whether it's hidden are left alone — those are
    /// arrangement, not identity.
    func resetCategory(_ id: String) {
        guard let current = categories.first(where: { $0.id == id }),
              let seed = Bucket.builtIn(id) else { return }
        offerUndo(.categoryChanged(before: current), message: "Reset \(current.label).")
        store.saveCategory(Bucket(id: seed.id, label: seed.label, hex: seed.hex,
                                  light: seed.lightHex, symbol: seed.symbol,
                                  cadence: seed.cadence, kind: seed.kind,
                                  isHidden: current.isHidden, isBuiltIn: true,
                                  sortOrder: current.sortOrder))
        Haptics.saved()
        reload()
    }

    /// Applies a drag reorder within one direction's list.
    func moveCategories(for kind: EntryKind, from source: IndexSet, to destination: Int) {
        var visible = categories(for: kind)
        visible.move(fromOffsets: source, toOffset: destination)
        let renumbered = visible.enumerated().map { index, bucket in
            Bucket(id: bucket.id, label: bucket.label, hex: bucket.hex,
                   light: bucket.lightHex, symbol: bucket.symbol, cadence: bucket.cadence,
                   kind: bucket.kind, isHidden: bucket.isHidden,
                   isBuiltIn: bucket.isBuiltIn, sortOrder: index)
        }
        store.saveCategoryOrder(renumbered)
        Haptics.selected()
        reload()
    }

    // MARK: - Shortcuts

    /// A place the household logs often, with the amount it's usually for.
    struct PlaceShortcut: Identifiable {
        let place: String
        let bucket: Bucket
        let typicalAmount: Double
        var id: String { place }
    }

    /// The handful of places worth a one-tap button, most-logged first.
    ///
    /// Built from the household's own ledger rather than a canned list of
    /// "common purchases" — the whole value is that it says *Blue Bottle*, and a
    /// generic list never will. Needs two sightings before a place qualifies, so
    /// a one-off doesn't take up a slot.
    func frequentPlaces(for kind: EntryKind, limit: Int = 4) -> [PlaceShortcut] {
        var seen: [String: (count: Int, amounts: [Double], bucket: String, last: Date)] = [:]
        for entry in allEntries where entry.kind == kind && !entry.place.isEmpty {
            let key = entry.place.lowercased()
            var row = seen[key] ?? (0, [], entry.bucket, .distantPast)
            row.count += 1
            row.amounts.append(entry.amount)
            // Most recent sighting wins the category and the display spelling.
            if entry.createdAt > row.last {
                row.bucket = entry.bucket
                row.last = entry.createdAt
            }
            seen[key] = row
        }

        return seen
            .filter { $0.value.count >= 2 }
            .sorted {
                $0.value.count != $1.value.count ? $0.value.count > $1.value.count
                                                 : $0.value.last > $1.value.last
            }
            .prefix(limit)
            .map { key, row in
                PlaceShortcut(
                    place: displayName(for: key),
                    bucket: Bucket.named(row.bucket),
                    // Median, not mean: one big grocery run shouldn't drag the
                    // suggested amount away from what it usually is.
                    typicalAmount: median(row.amounts)
                )
            }
    }

    /// The most recent spelling the household actually used for a place.
    private func displayName(for lowercased: String) -> String {
        allEntries.first { $0.place.lowercased() == lowercased }?.place ?? lowercased
    }

    private func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }

    /// Everyone *other than this device's owner* who has logged something
    /// today, in household order. Drives the presence line in the log.
    ///
    /// Judged by when the entry was made, not the day it's filed under: the
    /// line says somebody *added* something today, and yesterday's receipts
    /// typed in this morning are exactly that.
    var othersActiveToday: [Member] {
        let me = store.localMemberID
        let calendar = Calendar.current
        let active = Set(
            allEntries
                .filter { calendar.isDateInToday($0.createdAt) && $0.memberID != me }
                .map(\.memberID)
        )
        return members.filter { active.contains($0.id) }
    }

    // MARK: - Reactions

    /// Everyone's reactions to an entry, oldest first.
    func reactions(for entryID: String) -> [Reaction] { reactions[entryID] ?? [] }

    /// This device's own reaction to an entry, if any.
    func myReaction(to entryID: String) -> ReactionKind? {
        guard let me = store.localMemberID else { return nil }
        return reactions(for: entryID).first { $0.memberID == me }?.kind
    }

    /// Tapping the same reaction again clears it; a different one replaces it.
    func react(to entryID: String, with kind: ReactionKind) {
        guard let me = store.localMemberID else { return }
        Haptics.selected()
        store.toggleReaction(entryID: entryID, memberID: me, kind: kind)
        reload()
    }

    // MARK: - Sync

    /// Rebuilds the published mirrors from the persisted store, for whichever
    /// month is selected.
    func reload() {
        // A new day since the last look. A screen that was following the live
        // month goes on following it — see `refreshIfDayChanged`.
        let now = Date()
        let day = Fmt.isoDay(now)
        if day != loadedDay {
            if wasShowingLiveMonth { selectedMonth = now }
            loadedDay = day
        }

        hasHousehold = store.hasHousehold
        // Anything due on or before today gets written before we read, so the
        // month's totals already include it.
        if hasHousehold { postDueRecurring() }

        let snapshot = store.loadSnapshot(capsFor: monthKey)
        // The registry has to be current *before* anything below reads a
        // category — the digest classifies spending by cadence, and the wins
        // and insights that follow it both resolve buckets by id.
        CategoryRegistry.replace(with: snapshot.categories)
        if snapshot.categories != categories {
            categories = snapshot.categories
            // Categories are user data, so the options behind the Siri/Shortcuts
            // category parameter move when they do — and only then. Told on
            // every reload, the system was being asked to re-read them after
            // each entry logged.
            BudgetShortcuts.refresh()
        }
        caps = snapshot.caps
        if snapshot.recurring != recurring {
            // Whatever changed them: an edit here, an undo, a partner adding
            // a bill on their phone, another budget being opened, an erase.
            Notifier.shared.scheduleBillReminders(snapshot.recurring)
        }
        recurring = snapshot.recurring
        loans = snapshot.loans
        goals = snapshot.goals
        challenges = ChallengeScorer.score(snapshot.challenges,
                                           entries: snapshot.entries, today: today)
        members = snapshot.members
        membersByID = Dictionary(uniqueKeysWithValues: snapshot.members.map { ($0.id, $0) })
        // Who else is on this budget, and whether it's shared at all. Sits with
        // the members it describes so a partner accepting an invite shows up on
        // the same pass that brings their first entry down.
        refreshSharing()
        reactions = snapshot.reactions
        monthFlags = snapshot.monthFlags
        isSampleHousehold = snapshot.isSample
        rolloverEnabled = snapshot.rolloverEnabled
        let previousKey = Fmt.isoMonth(Self.month(before: selectedMonth))
        month = Self.digest(snapshot.entries,
                            month: monthKey,
                            previous: previousKey,
                            previousThroughDay: isCurrentMonth
                                ? Calendar.current.component(.day, from: now) : nil)
        history = Self.history(snapshot.entries, endingAt: selectedMonth,
                               length: Self.historyLength)

        // Every limit ever set, read once. The wins judge each closed month by
        // it, and it answers for the two other months the screens ask about —
        // the live one and the one before the one on screen — without a trip
        // to the store for each.
        let capRows = store.allCaps()
        previousPlanTotal = Self.limits(in: previousKey, from: capRows).values.reduce(0, +)

        // Streaks, the forecast and the limit alerts all describe the live
        // month, whichever month is being browsed. When that's the month on
        // screen it's already digested; when it isn't, it's digested here,
        // once, rather than by each of the three that want it.
        let liveKey = Fmt.isoMonth(now)
        let live = isCurrentMonth ? month : Self.digest(snapshot.entries, month: liveKey)
        loadedLiveCaps = isCurrentMonth ? caps : Self.limits(in: liveKey, from: capRows)

        wins = buildWins(snapshot.entries, live: live, capRows: capRows)
        refreshNewBadges()
        allEntries = snapshot.entries
        entryCountByBucket = snapshot.entries.reduce(into: [:]) { $0[$1.bucket, default: 0] += 1 }
        categorizer = HistoryCategorizer(entries: snapshot.entries)
        buildInsights(snapshot.entries, live: live)
        // Alerts judge the live month even while an earlier one is on screen —
        // otherwise browsing history would mute them.
        Notifier.shared.checkCaps(totals: live.totals, caps: liveCaps, month: liveKey)
        // A tab that's just been hidden can't be left selected under the user.
        if !visibleTabs.contains(tab) { tab = .home }
        wasShowingLiveMonth = isCurrentMonth
    }

    // MARK: - Progressive disclosure

    /// Total entries the household has ever logged, across every month.
    var totalEntryCount: Int { allEntries.count }

    /// Whether any real spending limits have been set. Empty caps aren't a
    /// broken state — they're the starting state, since the app no longer asks
    /// for a budget before it will open.
    var hasPlan: Bool { caps.values.contains { $0 > 0 } }

    /// Tabs the user has explicitly asked for before they'd earned their place
    /// in the bar. Once revealed, a tab stays put — having it vanish again
    /// under someone who just used it would be worse than never hiding it.
    @Published private(set) var revealedTabs: Set<Tab> = []

    /// Which tabs the bar shows. Budget and Stats stay out of the way
    /// until there's something in them worth opening; both are still reachable
    /// from Home before that, so nothing is actually locked away.
    ///
    /// They arrive as a pair, never one at a time: two new places to look reads
    /// as the app opening up, and the two are about the same thing.
    var visibleTabs: [Tab] {
        [.home, .log] + (showsFullBar ? [.budget, .stats] : [])
    }

    /// Whether the household has earned the second pair of tabs. The threshold
    /// is the later of the two the pair used to have separately — a Stats tab
    /// over three entries is a chart of nothing — so Budget now waits for it
    /// too. Nothing is lost by that: Home links straight into Budget until
    /// then, and taking that link reveals the pair.
    private var showsFullBar: Bool {
        totalEntryCount >= 5 || !revealedTabs.isEmpty
    }

    /// Opens a tab that isn't in the bar yet, and keeps it there.
    func reveal(_ tab: Tab) {
        revealedTabs.insert(tab)
        self.tab = tab
    }

    /// Forecast, suggestions and subscription detection. Like wins, these always
    /// describe the live month — advice about a month that already ended is just
    /// noise.
    private func buildInsights(_ entries: [Entry], live current: MonthDigest) {
        let currentKey = Fmt.isoMonth(Date())
        let limits = liveCaps
        let calendar = Calendar.current
        let daysInMonth = calendar.range(of: .day, in: .month, for: Date())?.count ?? 30
        let today = calendar.component(.day, from: Date())

        forecast = Forecast.make(
            spent: current.spent, today: today,
            daysInMonth: daysInMonth, plan: limits.values.reduce(0, +),
            recurring: recurring, currentMonthKey: currentKey
        )

        suggestions = suggestionEngine.suggestions(for: SuggestionInput(
            forecast: forecast,
            ranked: current.ranked,
            caps: limits,
            daysLeft: max(0, daysInMonth - today),
            moods: current.byMood,
            savingsCap: limits["savings"] ?? 0,
            savingsSpent: current.totals["savings"] ?? 0
        ))

        subscriptions = SubscriptionDetective.detect(
            entries: entries, recurring: recurring, today: Date()
        )
    }

    /// Streaks and badges always describe the live month, whichever month is
    /// being browsed — a win isn't something you scroll back to.
    private func buildWins(_ entries: [Entry], live current: MonthDigest,
                           capRows: [BudgetStore.CapRow]) -> Wins {
        let now = Date()
        let currentKey = Fmt.isoMonth(now)
        let today = Calendar.current.component(.day, from: now)

        // Every earlier month with entries in it, each judged against the
        // limits that were in force then. All of them, not the six the trend
        // chart shows: a badge is asked of the whole ledger, and one read from
        // a six-month window would be taken back in the seventh.
        let closed = ClosedMonth.all(
            from: entries, before: currentKey,
            planTotal: { Self.limits(in: $0, from: capRows).values.reduce(0, +) },
            isUnusual: isUnusual
        )

        // The streak doesn't reach back past the ledger's own first day. With
        // earlier months behind it, the whole of this one counts; in a first
        // month, only from the first entry; with nothing logged, nothing does.
        let firstLoggedDay = current.entries.compactMap { Int($0.date.suffix(2)) }.min()
        let startsOn = closed.isEmpty ? (firstLoggedDay ?? today + 1) : 1

        let loggers = Set(entries.map(\.memberID))
        let allowance = dailyAllowance
        return Wins.make(WinsInput(
            byDay: current.byDay,
            dailyAllowance: allowance,
            today: today,
            streakStartsOn: startsOn,
            entryCount: entries.count,
            taggedCount: entries.filter { $0.kind == .expense && $0.mood != nil }.count,
            loggingRun: Wins.longestLoggingRun(entries),
            closedMonths: closed,
            hasPlan: allowance > 0,
            recurringCount: recurring.count,
            goals: goals,
            challengesWon: challenges.filter(\.isWon).count,
            memberCount: members.count,
            membersLogged: members.filter { loggers.contains($0.id) }.count
        ))
    }

    /// The limits in force in `month`: each category's most recent one set on
    /// or before it. `rows` arrive oldest first, so a later row simply
    /// replaces an earlier one.
    private static func limits(in month: String,
                               from rows: [BudgetStore.CapRow]) -> [String: Double] {
        var limits: [String: Double] = [:]
        for row in rows where row.month <= month { limits[row.bucket] = row.amount }
        return limits
    }

    /// Works out which earned badges this device hasn't shown anyone yet.
    ///
    /// The first time a budget is seen, whatever is already earned is taken as
    /// read rather than announced: someone who has used the app for a year
    /// shouldn't open an update to six "new" badges they earned months ago.
    private func refreshNewBadges() {
        guard let household = store.currentHouseholdID else {
            newBadgeIDs = []
            return
        }
        let earned = wins.earned.map(\.id)
        guard let seen = store.seenBadges(household: household) else {
            store.setSeenBadges(earned, household: household)
            newBadgeIDs = []
            return
        }
        newBadgeIDs = Set(earned).subtracting(seen)
    }

    /// Called when the wins sheet opens: everything earned has now been shown.
    func markBadgesSeen() {
        guard let household = store.currentHouseholdID else { return }
        let seen = Set(store.seenBadges(household: household) ?? [])
            .union(wins.earned.map(\.id))
        store.setSeenBadges(seen.sorted(), household: household)
        newBadgeIDs = []
    }

    // MARK: - Challenges

    var activeChallenges: [ChallengeProgress] { challenges.filter(\.isActive) }
    var finishedChallenges: [ChallengeProgress] { challenges.filter(\.hasEnded) }

    /// The one worth a line on the home screen: whatever's running now.
    var featuredChallenge: ChallengeProgress? { activeChallenges.first }

    func startChallenge(_ challenge: Challenge) {
        store.saveChallenge(challenge)
        reload()
    }

    func abandonChallenge(_ id: String) {
        store.deleteChallenge(id: id)
        reload()
    }

    // MARK: - Questions

    /// Answers against the live month's caps and the whole ledger. `nil` means
    /// the question wasn't understood — the caller shows what it can handle.
    func ask(_ question: String) -> QueryAnswer? {
        queryEngine.answer(question, context: QueryContext(
            entries: allEntries,
            caps: store.caps(for: Fmt.isoMonth(Date())),
            members: members,
            today: Date()
        ))
    }

    // MARK: - Loans

    var totalOwed: Double { loans.reduce(0) { $0 + $1.balance } }
    var monthlyLoanPayments: Double { loans.reduce(0) { $0 + $1.monthlyPayment } }

    func saveLoan(_ loan: Loan) {
        store.saveLoan(loan)
        reload()
    }

    func deleteLoan(_ id: String) {
        if let loan = loans.first(where: { $0.id == id }) {
            offerUndo(.deletedLoan(loan), message: "Removed \(loan.name).")
        }
        store.deleteLoan(id: id)
        reload()
    }

    // MARK: - Searching the log
    //
    // Text search over the ledger, kept here rather than in the view because
    // the full history is here — `allEntries` is deliberately not published,
    // and the Log screen only ever holds the selected month.

    /// Entries matching what was typed, newest first. An empty query returns
    /// the whole pool, so the caller can run everything through one path.
    func search(_ query: String, monthOnly: Bool) -> [Entry] {
        let pool = monthOnly ? month.entries : allEntries
        let needle = Self.needle(query)
        guard !needle.isEmpty else { return pool }
        return pool.filter { matches($0, needle) }
    }

    /// How many matches sit outside the selected month.
    ///
    /// This is what lets the empty state say "12 elsewhere" and offer to widen,
    /// rather than reporting "nothing found" while the thing being looked for
    /// sits one month over. Searching for a restaurant you went to in March is
    /// the normal case, not the exotic one.
    func matchesOutsideMonth(_ query: String) -> Int {
        let needle = Self.needle(query)
        guard !needle.isEmpty else { return 0 }
        let key = monthKey
        return allEntries.filter { !$0.date.hasPrefix(key) && matches($0, needle) }.count
    }

    private static func needle(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// What counts as a hit. Everything the row itself shows is searchable —
    /// including the parts that aren't in the entry's own text, because "who"
    /// and "which category" are exactly how people describe a purchase they're
    /// trying to find again.
    private func matches(_ entry: Entry, _ needle: String) -> Bool {
        if entry.place.lowercased().contains(needle) { return true }
        if entry.note.lowercased().contains(needle) { return true }
        if Bucket.named(entry.bucket).label.lowercased().contains(needle) { return true }
        if member(entry.memberID).name.lowercased().contains(needle) { return true }
        if entry.mood?.label.lowercased().contains(needle) == true { return true }
        // The amount as it would be typed — "26" finds a $26.00 lunch. Bare
        // digits, since nobody searching types the currency symbol or the
        // grouping separators the formatted string carries.
        return Fmt.plain(entry.amount).contains(needle)
    }

    // MARK: - Goals

    var totalSaved: Double { goals.reduce(0) { $0 + $1.saved } }
    var totalGoalTarget: Double { goals.reduce(0) { $0 + $1.target } }
    var monthlyGoalContributions: Double { goals.reduce(0) { $0 + $1.monthlyContribution } }

    /// Goals still being worked toward, which is what the Budget card counts.
    /// A reached goal stays in the list — deleting it is the user's call, and
    /// crossing the line is the part worth keeping — but it shouldn't go on
    /// reading as outstanding work.
    var openGoals: [Goal] { goals.filter { !$0.isComplete } }

    /// Put aside each month across the goals still being worked toward — what
    /// this month is actually promised.
    ///
    /// Open goals only, which is the difference between this and
    /// `monthlyGoalContributions`. A goal that has reached its target has
    /// stopped asking for money, and letting its old contribution go on
    /// claiming a share would overstate the promise every month thereafter.
    /// The Goals sheet keeps using the unfiltered sum, because there it is
    /// reporting what was set up rather than what this month owes.
    var promisedToGoals: Double { openGoals.reduce(0) { $0 + $1.monthlyContribution } }

    /// Whether the promise is worth mentioning beside a spending figure. Zero
    /// is the ordinary case — a monthly contribution is optional and most goals
    /// never get one typed in — and a line reading "$0 promised" is noise.
    var hasGoalPromise: Bool { promisedToGoals > 0 }

    func saveGoal(_ goal: Goal) {
        store.saveGoal(goal)
        reload()
    }

    /// Adds to what's been put by. Kept apart from `saveGoal` so the common
    /// action — another transfer went in — is one tap that can't accidentally
    /// rewrite the target or the deadline along the way.
    func addToGoal(_ id: String, amount: Double) {
        guard amount > 0, var goal = goals.first(where: { $0.id == id }) else { return }
        let wasComplete = goal.isComplete
        goal.saved = min(Fmt.maxAmount, goal.saved + amount)
        store.saveGoal(goal)
        reload()
        if goal.isComplete, !wasComplete { Haptics.celebrated() } else { Haptics.saved() }
    }

    func deleteGoal(_ id: String) {
        if let goal = goals.first(where: { $0.id == id }) {
            offerUndo(.deletedGoal(goal), message: "Removed \(goal.name).")
        }
        store.deleteGoal(id: id)
        reload()
    }

    // MARK: - iCloud

    /// Works out what to tell the user about syncing.
    ///
    /// The store's own view comes first: if mirroring never started, the reason
    /// it didn't is more specific and more useful than anything an account
    /// check could add — and asking iCloud about an account would only invite a
    /// confident "you're signed in" next to a budget going nowhere.
    func refreshCloudStatus() async {
        guard BudgetStore.cloudSyncEnabled else {
            cloudStatus = .off
            return
        }
        if let failure = store.cloudLoadFailure {
            cloudStatus = .failed(failure)
            return
        }
        guard store.isCloudSyncActive else {
            cloudStatus = .off
            return
        }
        cloudStatus = await CloudStatus.account(in: BudgetStore.containerIdentifier)
    }

    // MARK: - Recurring

    // Neither of these schedules the reminders itself: `reload` does that
    // whenever the list comes back different, which also covers the ways it
    // changes that don't pass through here — an undo, a partner's edit.

    func saveRecurring(_ item: Recurring) {
        store.saveRecurring(item)
        reload()
    }

    func deleteRecurring(_ id: String) {
        if let item = recurring.first(where: { $0.id == id }) {
            offerUndo(.deletedRecurring(item), message: "Removed \(item.place).")
        }
        store.deleteRecurring(id: id)
        reload()
    }

    /// Posts an entry for every active item whose day has arrived this month and
    /// that hasn't posted yet. Idempotent on this device: `lastPostedMonth` is
    /// the guard, so relaunching mid-month doesn't duplicate rent. Across
    /// devices it's the entry's id that does the job — see
    /// `BudgetStore.postingID`.
    private func postDueRecurring() {
        let currentKey = Fmt.isoMonth(Date())
        let dayToday = Calendar.current.component(.day, from: Date())

        for var item in store.loadRecurringForCurrentHousehold() {
            guard item.isActive,
                  item.lastPostedMonth != currentKey,
                  item.dayOfMonth <= dayToday else { continue }

            store.addEntry(id: BudgetStore.postingID(recurring: item.id, month: currentKey),
                           date: "\(currentKey)-\(String(format: "%02d", item.dayOfMonth))",
                           place: item.place, amount: item.amount, bucket: item.bucket,
                           memberID: item.memberID, kind: item.kind)
            item.lastPostedMonth = currentKey
            store.saveRecurring(item)
        }
    }

    /// Totals per month for the trend chart, oldest first. Months with nothing
    /// in them still get a point, so the gaps in a household's habits show.
    private static func history(_ entries: [Entry], endingAt end: Date,
                                length: Int) -> [MonthPoint] {
        var spent: [String: Double] = [:]
        var earned: [String: Double] = [:]
        for entry in entries {
            let key = String(entry.date.prefix(7))
            if entry.kind == .income { earned[key, default: 0] += entry.amount }
            // One-offs are set aside from every spending figure Home shows, so
            // the chart beside them leaves them out too — and so do the closed
            // months the badges judge, which read from here. Otherwise the
            // month with the laptop in it lost "Under budget" after the fact.
            else if !entry.belowTheLine { spent[key, default: 0] += entry.amount }
        }

        let calendar = Calendar.current
        return (0..<length).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: end)
            else { return nil }
            let key = Fmt.isoMonth(date)
            return MonthPoint(key: key, label: Fmt.shortMonth(date),
                              spent: spent[key] ?? 0, earned: earned[key] ?? 0)
        }
    }

    /// Splits the store's (already sorted) entries into this month and last, and
    /// accumulates every total in a single pass. Income is tallied separately at
    /// every step — it belongs in neither the spending totals nor the charts.
    ///
    /// `previous` is the month to total for the comparison, or `nil` when
    /// nobody is going to ask. `previousThroughDay` cuts `previousSpentToDate`
    /// off at that day of it, for comparing a month that's still in progress.
    private static func digest(_ entries: [Entry], month: String, previous: String? = nil,
                               previousThroughDay: Int? = nil) -> MonthDigest {
        var digest = MonthDigest()
        var incomeTotals: [String: Double] = [:]
        var moodTotals: [Mood: (amount: Double, count: Int)] = [:]

        for entry in entries {
            if entry.date.hasPrefix(month) {
                digest.entries.append(entry)
                guard entry.kind == .expense else {
                    digest.earned += entry.amount
                    incomeTotals[entry.bucket, default: 0] += entry.amount
                    continue
                }
                // Below-the-line spending is held apart from everything the
                // plan is measured with: the month's total, the category
                // breakdown, the fun-money figure and the per-day numbers the
                // streak is built from. A laptop bought once shouldn't read as
                // a blown budget, and it definitely shouldn't end a streak.
                guard !entry.belowTheLine else {
                    digest.belowTheLine += entry.amount
                    digest.belowTheLineCount += 1
                    continue
                }
                digest.spent += entry.amount
                digest.totals[entry.bucket, default: 0] += entry.amount
                digest.byMember[entry.memberID, default: 0] += entry.amount
                if Bucket.named(entry.bucket).cadence == .variable {
                    digest.discretionarySpent += entry.amount
                }
                if let day = Int(entry.date.suffix(2)) {
                    digest.byDay[day, default: 0] += entry.amount
                }
                if let mood = entry.mood {
                    digest.moodTagged += entry.amount
                    let current = moodTotals[mood] ?? (0, 0)
                    moodTotals[mood] = (current.amount + entry.amount, current.count + 1)
                }
            } else if let previous, entry.date.hasPrefix(previous), entry.kind == .expense,
                      !entry.belowTheLine {
                // Same exclusion as the current month, or the comparison would
                // be measuring two different things against each other.
                digest.previousSpent += entry.amount
                if let cutoff = previousThroughDay,
                   let day = Int(entry.date.suffix(2)), day > cutoff { continue }
                digest.previousSpentToDate += entry.amount
            }
        }

        // Ranked from *every* category, hidden included. A hidden category's
        // past spending still counts toward `spent`, so leaving it out of the
        // breakdown would show a total that its own parts don't add up to.
        let everything = CategoryRegistry.allIncludingHidden
        digest.ranked = rank(everything.filter { $0.kind == .expense }, by: digest.totals)
        digest.incomeRanked = rank(everything.filter { $0.kind == .income }, by: incomeTotals)
        digest.byMood = moodTotals
            .map { MoodTotal(mood: $0.key, total: $0.value.amount, count: $0.value.count) }
            .sorted { $0.total > $1.total }
        return digest
    }

    private static func rank(_ buckets: [Bucket], by totals: [String: Double]) -> [BucketTotal] {
        buckets
            .compactMap { bucket in
                guard let total = totals[bucket.id], total > 0 else { return nil }
                return BucketTotal(bucket: bucket, total: total)
            }
            .sorted { $0.total > $1.total }
    }
}

// MARK: - Demo data (previews / design work)

extension AppModel {
    /// An in-memory model seeded with sample data, for SwiftUI previews and
    /// design work. Never touches disk or CloudKit.
    static var preview: AppModel {
        let store = BudgetStore(inMemory: true)
        store.createHousehold(name: String(localized: "Together", comment: "Default budget name"), ownerName: "You", defaultCaps: defaultCaps)
        // The creator is member 0; the rest of the sample household follows.
        var ids = store.loadSnapshot().members.map(\.id)
        for (index, name) in ["Sam", "Alex"].enumerated() {
            if let member = store.addMember(name: name, colorIndex: index + 1) {
                ids.append(member.id)
            }
        }
        for entry in demoEntries {
            // `memberID` holds the seat index until there are real ids to use.
            let seat = Int(entry.memberID) ?? 0
            store.addEntry(id: entry.id, date: entry.date, place: entry.place,
                           amount: entry.amount, bucket: entry.bucket,
                           memberID: ids[seat % max(ids.count, 1)], kind: entry.kind,
                           mood: entry.mood)
        }
        // Already marked as posted this month, so the demo entries above aren't
        // duplicated the moment the model loads.
        let thisMonth = Fmt.isoMonth(Date())
        let bills: [(String, Double, String, EntryKind, Int, Int)] = [
            (String(localized: "Rent", comment: "Sample data"),    1200,  "housing", .expense, 1, 1),
            ("Netflix", 15.99, "subs",    .expense, 2, 1),
            (String(localized: "Payroll", comment: "Sample data"), 2400,  "salary",  .income,  1, 0),
        ]
        for (place, amount, bucket, kind, day, seat) in bills {
            store.saveRecurring(Recurring(
                id: "demo-rec-\(bucket)", place: place, amount: amount, bucket: bucket,
                memberID: ids[seat % max(ids.count, 1)], kind: kind,
                dayOfMonth: day, isActive: true, lastPostedMonth: thisMonth
            ))
        }
        // One running, one already finished, so both states are visible.
        let calendar = Calendar.current
        let from = { (offset: Int) in
            Fmt.isoDay(calendar.date(byAdding: .day, value: offset, to: Date()) ?? Date())
        }
        store.saveChallenge(Challenge(id: "demo-ch-1", title: "Quiet Week Out",
                                      kind: .categoryCap, bucket: "fun", target: 250,
                                      startDate: from(-3), endDate: from(3), createdAt: Date()))
        store.saveChallenge(Challenge(id: "demo-ch-2", title: "No Spend Weekend",
                                      kind: .noSpend, bucket: nil, target: 0,
                                      startDate: from(-9), endDate: from(-8), createdAt: Date()))

        store.saveLoan(Loan(id: "demo-loan-1", name: String(localized: "Student loan", comment: "Sample data"), balance: 18400,
                            rate: 6.5, monthlyPayment: 260, createdAt: Date()))
        store.saveLoan(Loan(id: "demo-loan-2", name: String(localized: "Credit card", comment: "Sample data"), balance: 1250,
                            rate: 21.9, monthlyPayment: 90, createdAt: Date()))

        // One open-ended, one on a deadline it isn't quite keeping up with, so
        // the pace line has something to say in both of its shapes.
        store.saveGoal(Goal(id: "demo-goal-1", name: String(localized: "Emergency fund", comment: "Sample data"), target: 6000,
                            saved: 2350, monthlyContribution: 300, deadline: "",
                            createdAt: Date()))
        store.saveGoal(Goal(id: "demo-goal-2", name: String(localized: "Japan trip", comment: "Sample data"), target: 4000,
                            saved: 900, monthlyContribution: 250,
                            deadline: Fmt.isoDay(calendar.date(byAdding: .month,
                                                               value: 9, to: Date()) ?? Date()),
                            createdAt: Date()))
        return AppModel(store: store)
    }

    /// Sample spending, dated relative to *this* month so previews keep working
    /// as time passes. `memberID` carries a seat index (0 = you) that `preview`
    /// swaps for the real member ids. A few last-month rows give the header
    /// comparison something to render.
    static let demoEntries: [Entry] = {
        let sample: [(day: Int, place: String, bucket: String, amount: Double, seat: Int)] = [
            (1,  String(localized: "Rent", comment: "Sample data"),            "housing",   1200,  1),
            (2,  "Netflix",         "subs",      15.99, 1),
            (2,  "Spotify",         "subs",      11.99, 0),
            (3,  "Trader Joe's",    "food",      92.4,  0),
            (4,  "Shell",           "transport", 48.2,  2),
            (5,  "Chipotle",        "food",      26,    1),
            (6,  "Target",          "shopping",  82.15, 0),
            (8,  String(localized: "Concert tickets", comment: "Sample data"), "fun",       140,   2),
            (9,  String(localized: "Pharmacy", comment: "Sample data"),        "personal",  34.5,  0),
            (11, String(localized: "Gym", comment: "Sample data"),             "personal",  45,    2),
            (12, String(localized: "Groceries", comment: "Sample data"),       "food",      76.3,  0),
            (13, "Blue Bottle",     "food",      19,    0),
            (14, String(localized: "Dinner out", comment: "Sample data"),      "fun",       68,    1),
            (15, "Amazon",          "shopping",  54.2,  1),
            (16, String(localized: "Parking", comment: "Sample data"),         "transport", 18,    2),
        ]

        let now = Date()
        let calendar = Calendar.current
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: now) ?? now

        // Most entries untagged, which is the honest case — tagging is optional
        // and people do it when something felt worth noting.
        //
        // Both dictionaries below are keyed by *position in `sample`*, which is
        // brittle in exactly one way: inserting a row silently re-points every
        // note and tag after it at the wrong purchase. That is how "Prescription
        // refill" ended up on the gym membership.
        let tags: [Int: Mood] = [
            3: .routine, 5: .stress, 6: .boredom, 7: .joy,
            10: .routine, 12: .social, 13: .boredom, 14: .stress,
        ]
        // A few notes, because the feature is invisible until someone has seen
        // one — and the "why" is the whole reason the field exists.
        let notes: [Int: String] = [
            7:  String(localized: "Birthday present for Alex, don't look 🙈", comment: "Sample data"),
            8:  String(localized: "Prescription refill", comment: "Sample data"),
            12: String(localized: "Anniversary. Worth every penny.", comment: "Sample data"),
        ]
        var entries = sample.enumerated().map { index, row in
            Entry(id: "demo-\(index)", date: day(row.day, of: now), place: row.place,
                  bucket: row.bucket, amount: row.amount, memberID: "\(row.seat)",
                  mood: tags[index], note: notes[index] ?? "",
                  createdAt: Date(timeIntervalSince1970: Double(index)))
        }
        // Money in, so the income and net figures have something to show.
        let paydays: [(day: Int, place: String, bucket: String, amount: Double, seat: Int)] = [
            (1,  String(localized: "Payroll", comment: "Sample data"),       "salary",    2400, 0),
            (1,  String(localized: "Payroll", comment: "Sample data"),       "salary",    1950, 1),
            (7,  String(localized: "Index fund", comment: "Sample data"),    "dividends", 128,  0),
            (12, String(localized: "Birthday card", comment: "Sample data"), "gifts",     100,  2),
        ]
        entries += paydays.enumerated().map { index, row in
            Entry(id: "demo-in-\(index)", date: day(row.day, of: now), place: row.place,
                  bucket: row.bucket, amount: row.amount, memberID: "\(row.seat)",
                  kind: .income, createdAt: Date(timeIntervalSince1970: Double(100 + index)))
        }
        // Last month, slightly higher, so the home header shows a decrease.
        entries += [
            Entry(id: "demo-prev-0", date: day(3, of: lastMonth), place: String(localized: "Rent", comment: "Sample data"),
                  bucket: "housing", amount: 1200, memberID: "1",
                  createdAt: .distantPast),
            Entry(id: "demo-prev-1", date: day(12, of: lastMonth), place: String(localized: "Groceries", comment: "Sample data"),
                  bucket: "food", amount: 480, memberID: "0",
                  createdAt: .distantPast),
        ]

        // Coarse earlier months, so the trend chart and month stepping have
        // history to show. One rent-sized expense and one payday each.
        let earlier: [(back: Int, spent: Double, earned: Double)] = [
            (2, 2380, 4100), (3, 1870, 4100), (4, 2540, 4350), (5, 2020, 4100),
        ]
        for row in earlier {
            guard let date = calendar.date(byAdding: .month, value: -row.back, to: now)
            else { continue }
            entries += [
                Entry(id: "demo-hist-\(row.back)-out", date: day(6, of: date),
                      place: String(localized: "Monthly costs", comment: "Sample data"), bucket: "housing", amount: row.spent,
                      memberID: "0", createdAt: .distantPast),
                Entry(id: "demo-hist-\(row.back)-in", date: day(1, of: date),
                      place: String(localized: "Payroll", comment: "Sample data"), bucket: "salary", amount: row.earned,
                      memberID: "0", kind: .income, createdAt: .distantPast),
                // Same charge, same amount, month after month — what the
                // subscription detective is looking for.
                Entry(id: "demo-hist-\(row.back)-sub", date: day(2, of: date),
                      place: "Netflix", bucket: "subs", amount: 15.99,
                      memberID: "1", createdAt: .distantPast),
                // And one that quietly stopped being used.
                Entry(id: "demo-hist-\(row.back)-gym", date: day(4, of: date),
                      place: String(localized: "Gym membership", comment: "Sample data"), bucket: "personal", amount: 29,
                      memberID: "2", createdAt: .distantPast),
            ]
        }
        return entries
    }()

    /// The widest day-of-month the current-month sample above reaches. Every
    /// nominal day is laid out against this span before being fitted to the
    /// real month.
    private static let sampleSpan = 16

    /// Clamps `day` into the month containing `reference` and renders a storage
    /// date key for it.
    private static func day(_ day: Int, of reference: Date) -> String {
        let cal = Calendar.current
        let span = cal.range(of: .day, in: .month, for: reference)?.count ?? 28
        var parts = cal.dateComponents([.year, .month], from: reference)
        parts.day = min(fitted(day, into: reference, cal), span)
        return Fmt.isoDay(cal.date(from: parts) ?? reference)
    }

    /// Squeezes a nominal sample day into the part of the month that has
    /// actually happened.
    ///
    /// The sample is written against a fixed 1st-to-16th shape, which reads
    /// correctly in the back half of a month and is nonsense in the front half:
    /// on the 3rd it dates two weeks of spending into the future, and none of
    /// the screens treat that as impossible — the month's total counts it, the
    /// pace maths measures against it, and "look around first" opens on a
    /// household that has apparently already bought next Sunday's groceries.
    ///
    /// Proportional rather than clamped, so the spread survives instead of
    /// every entry piling onto today. Months that have already elapsed are
    /// returned untouched: there is no future in them to land in.
    private static func fitted(_ day: Int, into reference: Date, _ cal: Calendar) -> Int {
        let now = Date()
        guard cal.isDate(reference, equalTo: now, toGranularity: .month) else { return day }
        let today = cal.component(.day, from: now)
        guard today < sampleSpan else { return day }
        let scaled = Double(day - 1) / Double(sampleSpan - 1) * Double(today - 1)
        return 1 + Int(scaled.rounded())
    }
}
