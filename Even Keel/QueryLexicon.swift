import Foundation

// MARK: - The words a question is read by
//
// `RuleQueryEngine` understands a question by the words in it: who, what's
// left, how much, and when. Those words are different in every language the app
// speaks, so each one has its own short list here. English is always checked
// as well, so a question typed in English still works on a phone set to German.
//
// A word is matched anywhere in the question ("spend" finds "spending"), unless
// it starts with "=", in which case it has to be a whole word ("=wie" in Dutch
// finds "wie", but not "wiel"). Chinese, Japanese and Korean don't put spaces
// between words, so theirs are always matched anywhere.
//
// The example questions on the Ask screen are translated to use these exact
// words, and to name a category by the first word of its translated name. If a
// translation of an example changes, check it is still understood here.

struct QueryLexicon {
    /// "Who spent the most?"
    var who: [String]
    /// "How much can I spend", "what's left".
    var remaining: [String]
    /// "How much did I spend", "total".
    var spent: [String]
    var today: [String]
    var week: [String]
    var lastMonth: [String]
    /// What comes before a place: "spent on *coffee*".
    var markers: [String] = []
    /// Words skipped around a place name: "on *the* coffee *this* week".
    var stopWords: Set<String> = [""]

    /// Whether any of the words at `list` appear, in this language or in English.
    func matches(_ text: String, _ list: KeyPath<QueryLexicon, [String]>) -> Bool {
        let tokens = Set(text.components(separatedBy: CharacterSet.letters.inverted))
        return (self[keyPath: list] + Self.english[keyPath: list]).contains { word in
            word.hasPrefix("=") ? tokens.contains(String(word.dropFirst())) : text.contains(word)
        }
    }

    /// The reader's language, merged with English for the place markers.
    static var current: QueryLexicon {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let code = language.hasPrefix("zh") ? "zh" : String(language.prefix(2))
        guard var own = byLanguage[code] else { return english }
        own.markers += english.markers
        own.stopWords.formUnion(english.stopWords)
        return own
    }

    static let english = QueryLexicon(
        who: ["who"],
        remaining: ["can i", "left", "remaining"],
        spent: ["spend", "spent", "how much", "total"],
        today: ["today"],
        week: ["week"],
        lastMonth: ["last month"],
        markers: [" on ", " for "],
        stopWords: ["this", "last", "today", "week", "month", "year", "so", "far", "in", "the", ""]
    )

    static let byLanguage: [String: QueryLexicon] = [
        "de": QueryLexicon(
            who: ["=wer"],
            remaining: ["kann ich", "können wir", "übrig", "verbleib", "=noch"],
            spent: ["ausgegeben", "ausgeben", "wie viel", "wieviel", "gesamt"],
            today: ["heute"],
            week: ["woche"],
            lastMonth: ["letzten monat", "letzter monat", "vormonat", "vorigen monat"],
            markers: [" für ", " bei "],
            stopWords: ["diese", "diesen", "dieser", "dieses", "letzten", "heute", "woche", "monat",
                        "jahr", "bisher", "ausgeben", "ausgegeben", "im", "in", "den", "die", "das",
                        "der", "dem", "übrig", ""]
        ),
        "fr": QueryLexicon(
            who: ["qui a ", "qui est "],
            remaining: ["puis-je", "je peux", "peut-on", "on peut", "reste", "restant"],
            spent: ["dépens", "combien", "total"],
            today: ["aujourd"],
            week: ["semaine"],
            lastMonth: ["mois dernier", "mois passé", "mois précédent"],
            markers: [" pour ", " en "],
            stopWords: ["cette", "ce", "mois", "mois-ci", "semaine", "dernier", "aujourd'hui",
                        "le", "la", "les", "l'", "du", "de", "des", "un", "une", ""]
        ),
        "es": QueryLexicon(
            who: ["quién", "=quien"],
            remaining: ["puedo", "podemos", "queda", "restante"],
            spent: ["gast", "cuánto", "cuanto", "total"],
            today: ["=hoy"],
            week: ["semana"],
            lastMonth: ["mes pasado", "último mes"],
            markers: [" en ", " para "],
            stopWords: ["esta", "este", "mes", "semana", "pasado", "hoy", "el", "la", "los", "las",
                        "del", "de", "un", "una", ""]
        ),
        "it": QueryLexicon(
            who: ["=chi"],
            remaining: ["posso", "possiamo", "rimane", "rimast", "resta"],
            spent: ["spes", "spend", "quanto", "totale"],
            today: ["oggi"],
            week: ["settimana"],
            lastMonth: ["mese scorso", "scorso mese"],
            markers: [" in ", " per "],
            stopWords: ["questa", "questo", "mese", "settimana", "scorso", "oggi", "il", "lo", "la",
                        "i", "gli", "le", "un", "una", ""]
        ),
        "nl": QueryLexicon(
            who: ["=wie"],
            remaining: ["kan ik", "kunnen we", "=over", "resteert", "=nog"],
            spent: ["uitgegeven", "uitgeven", "hoeveel", "totaal"],
            today: ["vandaag"],
            week: ["week"],
            lastMonth: ["vorige maand", "afgelopen maand"],
            markers: [" aan ", " voor "],
            stopWords: ["deze", "dit", "maand", "week", "vorige", "vandaag", "de", "het", "een",
                        "uitgeven", "uitgegeven", "over", ""]
        ),
        "pt": QueryLexicon(
            who: ["=quem"],
            remaining: ["posso", "podemos", "sobra", "resta", "restante"],
            spent: ["gast", "quanto", "total"],
            today: ["hoje"],
            week: ["semana"],
            lastMonth: ["mês passado", "último mês"],
            markers: [" com ", " em ", " para "],
            stopWords: ["esta", "este", "nesta", "neste", "mês", "semana", "passado", "hoje", "o",
                        "a", "os", "as", "de", "do", "da", "um", "uma", ""]
        ),
        "pl": QueryLexicon(
            who: ["=kto"],
            remaining: ["mogę", "możemy", "zostało", "zostaje", "pozostało"],
            spent: ["wyda", "=ile", "łącznie", "razem"],
            today: ["dziś", "dzisiaj"],
            week: ["tydzień", "tygodni"],
            lastMonth: ["zeszłym miesiącu", "poprzednim miesiącu", "ostatnim miesiącu",
                        "zeszły miesiąc"],
            markers: [" na "],
            stopWords: ["w", "tym", "ten", "tydzień", "tygodniu", "miesiącu", "miesiąc", "zeszłym",
                        "dziś", "dzisiaj", ""]
        ),
        "sv": QueryLexicon(
            who: ["=vem"],
            remaining: ["kan jag", "kan vi", "=kvar", "återstår"],
            spent: ["spender", "lagt", "hur mycket", "totalt"],
            today: ["idag", "i dag"],
            week: ["veck"],
            lastMonth: ["förra månaden", "föregående månad"],
            markers: [" på ", " för "],
            stopWords: ["den", "här", "denna", "veckan", "vecka", "månaden", "månad", "förra",
                        "idag", ""]
        ),
        "ja": QueryLexicon(
            who: ["誰", "だれ"],
            remaining: ["使える", "残り", "残って", "あといくら"],
            spent: ["使った", "いくら", "合計", "支出"],
            today: ["今日", "きょう"],
            week: ["今週", "週"],
            lastMonth: ["先月"]
        ),
        "zh": QueryLexicon(
            who: ["谁"],
            remaining: ["还能", "还剩", "剩下", "剩余", "可以花"],
            spent: ["花了", "多少", "总共", "支出"],
            today: ["今天"],
            week: ["本周", "这周", "这个星期"],
            lastMonth: ["上个月", "上月"]
        ),
        "ko": QueryLexicon(
            who: ["누가", "누구"],
            remaining: ["쓸 수", "남은", "남았"],
            spent: ["썼", "얼마", "합계", "지출"],
            today: ["오늘"],
            week: ["이번 주", "이번주"],
            lastMonth: ["지난달", "지난 달"]
        ),
    ]
}
