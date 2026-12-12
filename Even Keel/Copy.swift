import Foundation

// MARK: - Copy
//
// One place for the sentences the app says about someone's money, so tone is a
// single decision rather than fifty scattered ones.
//
// Two rules hold everything here together:
//
// 1. **Lead with a sentence, not a scoreboard.** A large number and a red
//    percentage badge is a verdict delivered before any context. "You're doing
//    fine — $840 left, 12 days to go" is the same information arranged so the
//    reassurance arrives first and the arithmetic second.
//
// 2. **Never imply a moral failing.** The app is allowed to say a number is
//    higher than a plan. It is not allowed to suggest that means the person is
//    bad at this. "Over budget" became "past the plan"; alerts describe a
//    position, not a transgression.
//
// The vocabulary swap that fell out of it: "cap" → "limit" or "plan",
// "household" → "budget" / "everyone", "obligations"/"committed" → "the fixed
// stuff", "discretionary" → "yours to spend".

enum Copy {

    // MARK: The line at the top of Home

    /// How the month is going, in one sentence. Deliberately vague where the
    /// data is vague: early in a month, with a handful of entries, no honest
    /// verdict exists and pretending otherwise is how these apps lose trust.
    struct Summary {
        let headline: String
        let detail: String
        /// Whether this is a "look at this" line rather than a calm one. Only
        /// ever true when something genuinely needs a decision.
        let needsAttention: Bool
    }

    /// - Parameters:
    ///   - hasPlan: whether any limits are set at all.
    ///   - left: what remains of the plan.
    ///   - daysLeft: days remaining in the month.
    ///   - spent: spent so far this month.
    ///   - projected: where the month lands at the current rate.
    ///   - plan: the plan total.
    ///   - entryCount: entries logged this month, for the "too early to say" case.
    ///   - isCurrentMonth: past months get a retrospective line instead.
    ///   - name: what to call the reader, when we know.
    static func summary(hasPlan: Bool, left: Double, daysLeft: Int, spent: Double,
                        projected: Double, plan: Double, entryCount: Int,
                        isCurrentMonth: Bool, isUnusualMonth: Bool,
                        name: String?) -> Summary {
        // "You" is the default name for whoever set the budget up, and
        // addressing someone by it produces "You, you're doing fine." Anything
        // that isn't a real name is dropped rather than pasted in.
        let greeting: String? = name.flatMap {
            let trimmed = $0.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty,
                  trimmed.caseInsensitiveCompare(Member.placeholderName) != .orderedSame,
                  trimmed.caseInsensitiveCompare(Member.localPlaceholderName) != .orderedSame else { return nil }
            return trimmed
        }

        guard isCurrentMonth else {
            return Summary(
                headline: String(localized: "That month is done."),
                detail: spent > 0 ? String(localized: "\(Fmt.money(spent)) went out in total.")
                    : entryCount > 0 ? String(localized: "No spending was logged in it.")
                    : String(localized: "Nothing was logged."),
                needsAttention: false
            )
        }

        if isUnusualMonth {
            return Summary(
                headline: String(localized: "You've marked this month as unusual."),
                detail: String(localized: "It still shows up here, but it won't count against your streak or your averages."),
                needsAttention: false
            )
        }

        guard entryCount > 0 else {
            return Summary(
                headline: String(localized: "Nothing logged yet this month."),
                detail: String(localized: "Add whatever you spent today and this fills itself in."),
                needsAttention: false
            )
        }

        // Without limits there's nothing to be over or under, so the app
        // reports rather than judges. This is the normal state for a new
        // household now, not an error to nag about.
        //
        // It doesn't restate the total, though: the month's total is the very
        // next thing on the screen, in type twice this size, and a sentence
        // that repeats it reads as a template showing through.
        guard hasPlan else {
            return Summary(
                headline: String(localized: "Just keeping track for now."),
                detail: String(localized: "\(entryCount) entries this month, and no limits set, so nothing to be over or under."),
                needsAttention: false
            )
        }

        // Too little of the month gone, or too little logged, for a projection
        // to mean anything. Saying "on track" here would be a guess wearing a
        // confident voice. (`daysLeft` counts today, so 25 is the first five
        // days of a thirty-day month.)
        let elapsed = plan > 0 ? spent / plan : 0
        if daysLeft > 25 || elapsed < 0.05 {
            return Summary(
                headline: greeting.map { String(localized: "\($0), off to a quiet start.") }
                    ?? String(localized: "Off to a quiet start."),
                detail: String(localized: "\(Fmt.money(spent)) so far. Too early to call it either way."),
                needsAttention: false
            )
        }

        if left <= 0 {
            return Summary(
                headline: String(localized: "You're past the plan for this month."),
                detail: String(localized: "\(Fmt.money(spent - plan)) over, with \(daysLeft) days to go. Moving money between categories might be all it takes."),
                needsAttention: true
            )
        }

        if projected > plan * 1.1 {
            return Summary(
                headline: String(localized: "This one's running a bit warm."),
                detail: String(localized: "At this rate you'd finish around \(Fmt.money(projected)), against a plan of \(Fmt.money(plan))."),
                needsAttention: true
            )
        }

        return Summary(
            headline: greeting.map { String(localized: "\($0), you're doing fine.") }
                ?? String(localized: "You're doing fine."),
            detail: String(localized: "\(Fmt.money(left)) left, \(daysLeft) days to go."),
            needsAttention: false
        )
    }

    // MARK: The line under the month's total

    /// What the total is made of, in one sentence.
    ///
    /// Deliberately an observation and never advice. "Food & Drink is 77% of
    /// the total" is a fact about a month; "you're spending too much on food"
    /// is a stranger with an opinion about somebody's dinner. Rule 2 above
    /// applies here more than anywhere else in this file, because this line
    /// sits directly under the biggest number on the screen.
    ///
    /// - Parameter shares: every category with spending this month, as a
    ///   percentage of the month's total, biggest first.
    static func takeaway(shares: [(label: String, share: Double)]) -> String? {
        guard let top = shares.first else { return nil }
        // With one category the sentence would restate the total in words.
        guard shares.count > 1 else { return nil }

        if top.share >= 40 {
            return String(localized: "\(top.label) is \(Fmt.whole(top.share))% of the total.")
        }
        let pair = top.share + shares[1].share
        if shares.count > 2, pair >= 55 {
            return String(localized: "\(top.label) and \(shares[1].label) are \(Fmt.whole(pair))% of the total between them.")
        }
        return String(localized: "Spread across \(shares.count) categories. \(top.label) leads at \(Fmt.whole(top.share))%.")
    }

    // MARK: Bills still to come

    /// Why the daily figure is smaller than what's left divided by the days.
    ///
    /// Said out loud because the alternative is a number that doesn't add up
    /// against the two beside it, with nothing on the screen to say why. One
    /// bill is named — "Rent on the 5th" is something a person recognises;
    /// "1 bill" is something they have to go and look up.
    static func billsLeftOut(reserved: Double, bills: [Recurring]) -> String {
        if bills.count == 1, let bill = bills.first {
            return String(localized: "A day from here leaves out \(Fmt.money(reserved)) for \(bill.place) on the \(Recurring.ordinal(bill.dayOfMonth)).")
        }
        return String(localized: "A day from here leaves out \(Fmt.money(reserved)) for \(bills.count) bills still to come.")
    }

    // MARK: Streaks

    /// A streak is days inside the daily allowance, and the allowance is the
    /// plan spread across the month — so with no plan there's no streak to
    /// start, and "Start a streak today" was an invitation the app couldn't
    /// honour.
    static func streakLine(days: Int, graceUsed: Bool, hasPlan: Bool) -> String {
        guard hasPlan else { return String(localized: "Streaks start once there's a plan") }
        switch days {
        case 0:  return String(localized: "Start a streak today")
        case 1:  return String(localized: "One day inside your daily allowance")
        default: return graceUsed
            ? String(localized: "\(days) days inside your daily allowance, one slip forgiven")
            : String(localized: "\(days) days inside your daily allowance")
        }
    }

    // MARK: Badges

    /// The line under the streak on Home. A badge nobody has seen yet is the
    /// news; otherwise it's the tally.
    ///
    /// This used to read "Latest badge: …", and named whichever earned badge
    /// came last in the list — which was the last one *listed*, not the last
    /// one earned. Nothing here knows when a badge was earned, so it no longer
    /// claims to.
    static func badgeLine(wins: Wins, new: Set<String>) -> String {
        let fresh = wins.earned.filter { new.contains($0.id) }
        if let first = fresh.first {
            return fresh.count == 1
                ? String(localized: "New badge: \(first.title)")
                : String(localized: "\(fresh.count) new badges, \(first.title) among them")
        }
        let earned = wins.earned.count
        return earned == 0
            ? String(localized: "\(wins.badges.count) badges to earn")
            : String(localized: "\(earned) of \(wins.badges.count) badges earned")
    }

    // MARK: Notifications

    /// Cap alerts, rewritten. The old copy ("Food is over budget") named a
    /// failure; these name a position and leave the judgement to the reader.
    static func limitAlert(bucket: String, spent: Double, limit: Double)
        -> (title: String, body: String) {
        if spent >= limit {
            return (String(localized: "\(bucket) has hit its limit"),
                    String(localized: "\(Fmt.money(spent)) of \(Fmt.money(limit)). You can move some room over from another category if you need it."))
        }
        let left = limit - spent
        return (String(localized: "\(bucket): \(Fmt.money(left)) left"),
                String(localized: "\(Fmt.money(spent)) of \(Fmt.money(limit)) used so far this month."))
    }
}
