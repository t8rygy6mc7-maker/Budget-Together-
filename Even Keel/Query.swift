import Foundation

// MARK: - Asking questions of the ledger
//
// A rule parser over a defined set of question shapes, not a language model. It
// handles what it recognises and *says so* when it doesn't, rather than
// guessing — a budgeting answer that's confidently wrong is worse than no
// answer.
//
// `QueryEngine` is the same shape as `SuggestionEngine`: swapping in a
// model-backed parser later means conforming a new type. The answer is still
// computed from the ledger either way; only the understanding would move.

struct QueryAnswer {
    let headline: String
    let detail: String?
    /// Entries behind the number, so the answer can be checked.
    let entries: [Entry]
}

struct QueryContext {
    var entries: [Entry]          // all of them, all months
    var caps: [String: Double]
    var members: [Member]
    var today: Date
}

protocol QueryEngine {
    /// `nil` when the question isn't understood — the caller shows examples.
    func answer(_ question: String, context: QueryContext) -> QueryAnswer?
}

struct RuleQueryEngine: QueryEngine {

    /// The windows a question can ask about.
    private enum Timeframe {
        case today, thisWeek, thisMonth, lastMonth

        var label: String {
            switch self {
            case .today:     String(localized: "today", comment: "In an answer: spent on coffee today")
            case .thisWeek:  String(localized: "this week", comment: "In an answer: spent on coffee this week")
            case .thisMonth: String(localized: "this month", comment: "In an answer: spent on coffee this month")
            case .lastMonth: String(localized: "last month", comment: "In an answer: spent on coffee last month")
            }
        }
    }

    func answer(_ question: String, context: QueryContext) -> QueryAnswer? {
        let text = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let words = QueryLexicon.current

        let timeframe = parseTimeframe(text, words)
        let scoped = entries(in: timeframe, from: context)

        // "who spent the most"
        if words.matches(text, \.who) {
            return whoAnswer(scoped, context: context, timeframe: timeframe)
        }

        let subject = parseSubject(text, context: context, words)

        // "how much can I spend" / "what's left" — forward-looking, so it needs
        // a cap to answer against.
        if words.matches(text, \.remaining) {
            return remainingAnswer(subject, scoped: scoped, context: context, timeframe: timeframe)
        }

        // "how much did I spend on X" and everything else that reads as a total.
        if words.matches(text, \.spent) || subject != nil {
            return spentAnswer(subject, scoped: scoped, timeframe: timeframe)
        }
        return nil
    }

    // MARK: Answers

    /// One-offs are counted apart, the way Home counts them: left in, a total
    /// here disagreed with "Spent this month" on the screen underneath it.
    /// They're still named, because leaving money out without saying so is
    /// how an answer starts disagreeing with somebody's bank balance instead.
    private func spentAnswer(_ subject: Subject?, scoped: [Entry],
                             timeframe: Timeframe) -> QueryAnswer {
        let expenses = filter(scoped, by: subject).filter { $0.kind == .expense }
        let matched = expenses.filter { !$0.belowTheLine }
        let total = matched.reduce(0) { $0 + $1.amount }
        let oneOffs = expenses.filter(\.belowTheLine).reduce(0) { $0 + $1.amount }
        let what = subject?.label ?? String(localized: "everything", comment: "In an answer: spent on everything this month")
        let when = timeframe.label
        return QueryAnswer(
            headline: Fmt.money2(total),
            detail: oneOffs > 0
                ? String(localized: "on \(what) \(when), across \(matched.count) entries, plus \(Fmt.money2(oneOffs)) set aside.")
                : String(localized: "on \(what) \(when), across \(matched.count) entries."),
            entries: matched
        )
    }

    private func remainingAnswer(_ subject: Subject?, scoped: [Entry],
                                 context: QueryContext, timeframe: Timeframe) -> QueryAnswer {
        // Caps are monthly, so a weekly question gets a weekly slice of one.
        // One-offs never count against a limit anywhere else in the app, so
        // they don't here either.
        let monthEntries = entries(in: .thisMonth, from: context).filter { !$0.belowTheLine }

        guard case let .bucket(bucket)? = subject else {
            if case let .keyword(word)? = subject {
                // Spending only, one-offs apart — or "you've spent" would be
                // counting a refund from the same place as money gone.
                let matched = filter(scoped, by: subject)
                    .filter { $0.kind == .expense && !$0.belowTheLine }
                let spent = matched.reduce(0) { $0 + $1.amount }
                return QueryAnswer(
                    headline: String(localized: "No limit on “\(word)”"),
                    detail: String(localized: "Caps are set per category, not per place. You've spent \(Fmt.money2(spent)) on it \(timeframe.label). Try asking about a category like \(Bucket.named("food").label)."),
                    entries: matched
                )
            }
            let cap = context.caps.values.reduce(0, +)
            let spent = monthEntries.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amount }
            return QueryAnswer(
                headline: Fmt.money2(max(0, cap - spent)),
                detail: String(localized: "left of a \(Fmt.money(cap)) plan this month."),
                entries: []
            )
        }

        let cap = context.caps[bucket.id] ?? 0
        let spentThisMonth = monthEntries
            .filter { $0.kind == .expense && $0.bucket == bucket.id }
            .reduce(0) { $0 + $1.amount }
        let remaining = max(0, cap - spentThisMonth)

        guard cap > 0 else {
            return QueryAnswer(headline: String(localized: "No limit set for \(bucket.label)"),
                               detail: String(localized: "Set one on the Budget tab and I can answer this."),
                               entries: [])
        }

        // A weekly question against a monthly cap: spread what's left over the
        // days that remain, then give a week of it.
        if timeframe == .thisWeek {
            let calendar = Calendar.current
            let days = calendar.range(of: .day, in: .month, for: context.today)?.count ?? 30
            let daysLeft = max(1, days - calendar.component(.day, from: context.today) + 1)
            let week = remaining / Double(daysLeft) * min(7, Double(daysLeft))
            return QueryAnswer(
                headline: Fmt.money2(week),
                detail: String(localized: "on \(bucket.label) this week. That's \(Fmt.money2(remaining)) left for the month spread over the \(daysLeft) days that remain."),
                entries: []
            )
        }

        return QueryAnswer(
            headline: Fmt.money2(remaining),
            detail: String(localized: "left on \(bucket.label) this month, from a \(Fmt.money(cap)) limit with \(Fmt.money2(spentThisMonth)) spent."),
            entries: []
        )
    }

    private func whoAnswer(_ scoped: [Entry], context: QueryContext,
                           timeframe: Timeframe) -> QueryAnswer? {
        var totals: [String: Double] = [:]
        for entry in scoped where entry.kind == .expense {
            totals[entry.memberID, default: 0] += entry.amount
        }
        guard let top = totals.max(by: { $0.value < $1.value }),
              let member = context.members.first(where: { $0.id == top.key }) else { return nil }
        let rest = totals.values.reduce(0, +) - top.value
        return QueryAnswer(
            headline: member.name,
            detail: rest > 0
                ? String(localized: "spent \(Fmt.money2(top.value)) \(timeframe.label), against \(Fmt.money2(rest)) from everyone else.")
                : String(localized: "spent \(Fmt.money2(top.value)) \(timeframe.label)."),
            entries: scoped.filter { $0.memberID == top.key && $0.kind == .expense }
        )
    }

    // MARK: Parsing

    private enum Subject {
        case bucket(Bucket)
        case keyword(String)

        var label: String {
            switch self {
            case .bucket(let bucket): bucket.label
            case .keyword(let word):  word
            }
        }
    }

    private func parseTimeframe(_ text: String, _ words: QueryLexicon) -> Timeframe {
        if words.matches(text, \.today) { return .today }
        if words.matches(text, \.week) { return .thisWeek }
        if words.matches(text, \.lastMonth) { return .lastMonth }
        return .thisMonth
    }

    /// A category name if one is mentioned, otherwise a place keyword — "coffee"
    /// isn't a category, but it is something the ledger can be searched for.
    private func parseSubject(_ text: String, context: QueryContext, _ words: QueryLexicon) -> Subject? {
        for bucket in CategoryRegistry.allIncludingHidden {
            if text.contains(bucket.label.lowercased()) || text.contains(bucket.short.lowercased()) {
                return .bucket(bucket)
            }
        }
        // Whatever follows "on"/"for" is the thing being asked about.
        for marker in words.markers {
            guard let range = text.range(of: marker) else { continue }
            let tail = String(text[range.upperBound...])
                .components(separatedBy: CharacterSet(charactersIn: "?？¿!"))
                .joined()
            let word = tail
                .components(separatedBy: " ")
                .drop(while: { words.stopWords.contains($0) })
                .prefix(while: { !words.stopWords.contains($0) })
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            if word.count >= 3 { return .keyword(word) }
        }
        return nil
    }



    // MARK: Filtering

    private func entries(in timeframe: Timeframe, from context: QueryContext) -> [Entry] {
        let calendar = Calendar.current
        switch timeframe {
        case .today:
            let key = Fmt.isoDay(context.today)
            return context.entries.filter { $0.date == key }
        case .thisWeek:
            guard let week = calendar.dateInterval(of: .weekOfYear, for: context.today) else {
                return context.entries
            }
            return context.entries.filter {
                guard let date = Fmt.day(from: $0.date) else { return false }
                return week.contains(date)
            }
        case .thisMonth:
            return context.entries.filter { $0.date.hasPrefix(Fmt.isoMonth(context.today)) }
        case .lastMonth:
            let previous = calendar.date(byAdding: .month, value: -1, to: context.today)
                ?? context.today
            return context.entries.filter { $0.date.hasPrefix(Fmt.isoMonth(previous)) }
        }
    }

    private func filter(_ entries: [Entry], by subject: Subject?) -> [Entry] {
        switch subject {
        case .none:
            return entries
        case .bucket(let bucket):
            return entries.filter { $0.bucket == bucket.id }
        case .keyword(let word):
            return entries.filter { $0.place.lowercased().contains(word) }
        }
    }
}
