import Foundation

// MARK: - Zero-click categorization
//
// There's no bank feed, so nothing arrives needing to be sorted — the user
// types a place name. The work this saves is the tap that follows: guess the
// category from the name and have it already selected.
//
// The guess comes from the household's own history first, because "Joe's" means
// whatever it meant last time in *this* ledger, and that beats any general
// model. A small keyword table covers the cold start before there's history.

struct CategoryGuess {
    let bucket: String
    /// Roughly, how much to trust it. Drives whether the UI says anything.
    let confidence: Double
    /// Why we think so, so the UI can explain itself.
    let reason: String

    /// Below this, say nothing and leave the default selected.
    static let threshold = 0.5
}

protocol CategorySuggesting {
    func suggest(place: String, kind: EntryKind) -> CategoryGuess?
}

/// Learned from past entries, with a keyword fallback. Deterministic, instant,
/// and never leaves the device.
struct HistoryCategorizer: CategorySuggesting {
    /// normalised place → bucket id → how often, most recent first on ties.
    private let index: [String: [String: Int]]

    init(entries: [Entry]) {
        var index: [String: [String: Int]] = [:]
        for entry in entries where entry.kind == .expense {
            let key = Self.normalise(entry.place)
            guard !key.isEmpty else { continue }
            index[key, default: [:]][entry.bucket, default: 0] += 1
        }
        self.index = index
    }

    func suggest(place: String, kind: EntryKind) -> CategoryGuess? {
        // Income sources are a short, closed list — guessing adds nothing.
        guard kind == .expense else { return nil }
        let key = Self.normalise(place)
        guard key.count >= 3 else { return nil }

        if let exact = best(for: key) {
            // Seen this exact place before: as certain as this gets.
            return CategoryGuess(bucket: exact.bucket,
                                 confidence: exact.count >= 2 ? 0.95 : 0.8,
                                 reason: exact.count >= 2
                                    ? String(localized: "You've filed \(place) here \(exact.count) times")
                                    : String(localized: "Last time you filed \(place) here"))
        }

        // Then a place that starts the same way — "trader joe" as they type.
        if let partial = index.keys
            .filter({ $0.hasPrefix(key) || key.hasPrefix($0) })
            .compactMap({ best(for: $0) })
            .max(by: { $0.count < $1.count }) {
            return CategoryGuess(bucket: partial.bucket, confidence: 0.7,
                                 reason: String(localized: "Matches somewhere you've logged before"))
        }

        // Finally the built-in table, for a household with no history yet. The
        // longest keyword that fits wins, then the alphabetically first: a
        // dictionary has no order of its own, so taking the first match let
        // "coffee store" be Food on one launch and Shopping on the next.
        if let keyword = Self.keywords
            .filter({ key.contains($0.key) })
            .max(by: { ($0.key.count, $1.key) < ($1.key.count, $0.key) }) {
            return CategoryGuess(bucket: keyword.value, confidence: 0.6,
                                 reason: String(localized: "Usually a \(Bucket.named(keyword.value).short) sort of place"))
        }
        return nil
    }

    private func best(for key: String) -> (bucket: String, count: Int)? {
        guard let counts = index[key],
              let top = counts.max(by: { $0.value < $1.value }) else { return nil }
        return (top.key, top.value)
    }

    static func normalise(_ place: String) -> String {
        place.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Deliberately small. It exists to cover the first few entries, not to be a
    /// merchant database the app pretends to maintain.
    private static let keywords: [String: String] = [
        "coffee": "food", "cafe": "food", "starbucks": "food", "grocer": "food",
        "market": "food", "restaurant": "food", "pizza": "food", "bar": "food",
        "uber": "transport", "lyft": "transport", "gas": "transport",
        "shell": "transport", "parking": "transport", "train": "transport",
        "netflix": "subs", "spotify": "subs", "subscription": "subs",
        "rent": "housing", "mortgage": "housing", "electric": "housing",
        "pharmacy": "personal", "gym": "personal", "doctor": "personal",
        "amazon": "shopping", "target": "shopping", "store": "shopping",

        // The same everyday words in the other languages the app speaks, so a
        // first "Bäckerei" or "farmacia" lands somewhere sensible too.
        "kaffee": "food", "bäcker": "food", "supermarkt": "food", "lebensmittel": "food",
        "café": "food", "boulangerie": "food", "supermarché": "food", "épicerie": "food",
        "supermercado": "food", "panadería": "food", "padaria": "food",
        "supermercato": "food", "caffè": "food", "panificio": "food",
        "boodschappen": "food", "bakker": "food", "kawa": "food", "piekarnia": "food",
        "mataffär": "food", "kafé": "food",
        "カフェ": "food", "スーパー": "food", "コンビニ": "food",
        "咖啡": "food", "超市": "food", "카페": "food", "마트": "food", "편의점": "food",
        "tankstelle": "transport", "essence": "transport", "gasolina": "transport",
        "benzina": "transport", "tankstation": "transport", "bensin": "transport",
        "taxi": "transport", "ガソリン": "transport", "電車": "transport",
        "加油": "transport", "地铁": "transport", "주유": "transport", "지하철": "transport",
        "miete": "housing", "loyer": "housing", "alquiler": "housing", "affitto": "housing",
        "huur": "housing", "aluguel": "housing", "czynsz": "housing", "hyra": "housing",
        "家賃": "housing", "房租": "housing", "월세": "housing",
        "apotheke": "personal", "pharmacie": "personal", "farmacia": "personal",
        "farmácia": "personal", "apotheek": "personal", "apteka": "personal",
        "apotek": "personal", "薬局": "personal", "药店": "personal", "약국": "personal",
    ]
}
