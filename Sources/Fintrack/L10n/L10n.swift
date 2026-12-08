import Foundation
import Observation

/// Interface languages — the same three as the web app, with the same keys.
///
/// English text is the key: `L("Add transaction")`. Russian and Uzbek map that English text to a translation;
/// anything missing falls back to English, so a gap never shows a raw key.
/// - Placeholders: `L("{amount} left", ["amount": text])`.
/// - Plurals: the key lists English forms joined by "|" and is called with `n`:
///   `L("{n} transaction|{n} transactions", ["n": count])`. Russian gives [one, few, many], Uzbek one form.
///
/// Translations shared with the web app are generated into `Strings.generated.swift`
/// (scripts/gen-mac-strings.py). Mac-only strings live in `Extra*.swift`, one file per area of the app.
enum Lang: String, CaseIterable, Identifiable {
    case en, ru, uz
    var id: String { rawValue }
    /// Each language written in itself, so it can be found whatever is showing now.
    var nativeName: String {
        switch self {
        case .en: "English"
        case .ru: "Русский"
        case .uz: "Oʻzbekcha"
        }
    }
}

enum L10nEntry {
    case text(String)
    case forms([String])
}

/// The chosen language, kept per Mac like the web app keeps it per device. Views read `lang`, so changing it
/// re-renders them; RootView also keys the window content on it so every `L()` call runs again.
@Observable
final class LanguageSettings {
    static let shared = LanguageSettings()
    private static let key = "fintrack.language"

    var lang: Lang {
        didSet {
            L10n.current = lang
            UserDefaults.standard.set(lang.rawValue, forKey: Self.key)
        }
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.key).flatMap(Lang.init(rawValue:))
        let lang = saved ?? L10n.guess()
        self.lang = lang
        L10n.current = lang
    }
}

enum L10n {
    /// Read by `L()`. Set through `LanguageSettings.shared.lang`.
    static var current: Lang = .en

    /// First launch: the Mac's preferred language if it is Russian or Uzbek, else English.
    static func guess(_ preferred: [String] = Locale.preferredLanguages) -> Lang {
        for id in preferred {
            if id.hasPrefix("ru") { return .ru }
            if id.hasPrefix("uz") { return .uz }
            if id.hasPrefix("en") { return .en }
        }
        return .en
    }

    private static let ru: [String: L10nEntry] = merged(webRU, extras(.ru))
    private static let uz: [String: L10nEntry] = merged(webUZ, extras(.uz))

    /// Mac-only strings, one dictionary per area so separate edits never collide.
    private static func extras(_ lang: Lang) -> [[String: L10nEntry]] {
        switch lang {
        case .en: []
        case .ru: [extraTransactionsRU, extraAccountsRU, extraScreensRU, extraThemeRU]
        case .uz: [extraTransactionsUZ, extraAccountsUZ, extraScreensUZ, extraThemeUZ]
        }
    }

    private static func merged(_ base: [String: L10nEntry], _ more: [[String: L10nEntry]]) -> [String: L10nEntry] {
        more.reduce(base) { $0.merging($1) { _, new in new } }
    }

    static func entry(_ key: String, in lang: Lang) -> L10nEntry? {
        switch lang {
        case .en: nil
        case .ru: ru[key]
        case .uz: uz[key]
        }
    }

    /// Which plural form to use: English and Uzbek forms are [one, other]; Russian [one, few, many].
    static func pluralIndex(_ lang: Lang, _ n: Double) -> Int {
        let a = abs(n)
        if lang == .ru {
            guard a == a.rounded() else { return 1 }
            let i = Int(a), m10 = i % 10, m100 = i % 100
            if m10 == 1 && m100 != 11 { return 0 }
            if (2...4).contains(m10) && !(12...14).contains(m100) { return 1 }
            return 2
        }
        return a == 1 ? 0 : 1
    }

    // MARK: Dates

    private static let months: [Lang: (standalone: [String], inDate: [String], short: [String])] = [
        .en: (
            ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
            ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
            ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        ),
        .ru: (
            ["Январь", "Февраль", "Март", "Апрель", "Май", "Июнь", "Июль", "Август", "Сентябрь", "Октябрь", "Ноябрь", "Декабрь"],
            ["января", "февраля", "марта", "апреля", "мая", "июня", "июля", "августа", "сентября", "октября", "ноября", "декабря"],
            ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
        ),
        .uz: (
            ["Yanvar", "Fevral", "Mart", "Aprel", "May", "Iyun", "Iyul", "Avgust", "Sentabr", "Oktabr", "Noyabr", "Dekabr"],
            ["yanvar", "fevral", "mart", "aprel", "may", "iyun", "iyul", "avgust", "sentabr", "oktabr", "noyabr", "dekabr"],
            ["yan", "fev", "mar", "apr", "may", "iyn", "iyl", "avg", "sen", "okt", "noy", "dek"]
        ),
    ]

    /// "November" on its own (a heading, "Income · November"). `month` is 0-based.
    static func monthTitle(_ month: Int) -> String { months[current]!.standalone[month] }

    /// "12 November" / "12 ноября" / "12-noyabr", with the year when given. `month` is 0-based.
    static func dayMonth(_ day: Int, _ month: Int, year: Int? = nil) -> String {
        let m = months[current]!.inDate[month]
        let base = current == .uz ? "\(day)-\(m)" : "\(day) \(m)"
        guard let year else { return base }
        return current == .uz ? "\(year)-yil \(base)" : "\(base) \(year)"
    }

    /// "12 Nov" / "12 ноя" / "12-noy" for chart axes. `month` is 0-based.
    static func dayMonthShort(_ day: Int, _ month: Int) -> String {
        let m = months[current]!.short[month]
        return current == .uz ? "\(day)-\(m)" : "\(day) \(m)"
    }

    /// Month of a date, standalone ("November").
    static func monthTitle(of date: Date) -> String { monthTitle(Calendar.current.component(.month, from: date) - 1) }

    /// "12 Nov" for a date.
    static func shortDay(_ date: Date) -> String {
        let c = Calendar.current
        return dayMonthShort(c.component(.day, from: date), c.component(.month, from: date) - 1)
    }
}

/// Translate interface text. See `L10n` for keys, placeholders and plurals.
func L(_ key: String, _ params: [String: Any] = [:]) -> String {
    let lang = L10n.current
    let forms: [String]
    switch L10n.entry(key, in: lang) {
    case .text(let s)?: forms = s.contains("|") ? s.components(separatedBy: "|") : [s]
    case .forms(let f)?: forms = f
    case nil: forms = key.contains("|") ? key.components(separatedBy: "|") : [key]
    }
    var text = forms[0]
    if forms.count > 1 {
        let n: Double = (params["n"] as? Int).map(Double.init) ?? (params["n"] as? Double) ?? 0
        text = forms[min(L10n.pluralIndex(lang, n), forms.count - 1)]
    }
    for (name, value) in params {
        text = text.replacingOccurrences(of: "{\(name)}", with: "\(value)")
    }
    return text
}

// MARK: - Localized names for core data

extension Category {
    /// The category name in the interface language ("Groceries" / "Продукты" / "Oziq-ovqat").
    var label: String { L(title) }
}

extension CurrencyCode {
    /// The currency's full name in the interface language.
    var localizedName: String { L(displayName) }
}

extension Transaction {
    /// What to call a transaction in lists. Entries saved without a note carry their category's English name as the
    /// title (stored data never depends on the language); those show the category in the current language.
    var displayTitle: String { title == category.title ? category.label : title }
}
