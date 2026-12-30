import Foundation
import ToiletKit

/// A text in the language of the phone, from Languages/<language>.lproj/Localizable.strings.
/// `{0}` and `{1}` stand for the values, so that a language can put them where it needs them.
func tr(_ key: String, _ values: String...) -> String {
    var text = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    for (index, value) in values.enumerated() { text = text.replacingOccurrences(of: "{\(index)}", with: value) }
    return text
}

/// One reason for a fault, and what to do about it.
struct Reason: Decodable, Hashable {
    let cause: String
    let action: String

    init(from decoder: Decoder) throws {
        var keys = try decoder.unkeyedContainer()
        cause = tr(try keys.decode(String.self))
        action = tr(try keys.decode(String.self))
    }
}

struct SymptomGroup: Decodable, Identifiable {
    struct Item: Decodable, Identifiable {
        let symptom: String
        let reasons: [Reason]
        var id: String { symptom }
    }

    /// The key of the text, like `Item.symptom`: `tr` gives the text itself.
    let title: String
    /// Shown only on a toilet that has this.
    let feature: String?
    let items: [Item]
    var id: String { title }

    func belongs(to features: Set<Feature>) -> Bool {
        guard let feature else { return true }
        return features.contains { "\($0)" == feature }
    }
}

/// Geberit's own manuals, by language.
struct Manuals: Decodable {
    let use: [String: String]
    var maintenance: [String: String]?

    static func address(_ editions: [String: String]?) -> URL? {
        let language = String(tr("language").prefix { $0 != "-" })
        return (editions?[language] ?? editions?["en"])
            .flatMap { URL(string: "https://cdn.data.geberit.com/documents/\($0).pdf") }
    }
}

enum Texts {
    private struct Help: Decodable {
        let codes: [String: [Reason]]
        let symptoms: [SymptomGroup]
    }

    private static func load<T: Decodable>(_ name: String) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static let help: Help? = load("faults")
    private static let allManuals: [String: Manuals]? = load("manuals")

    static var symptoms: [SymptomGroup] { help?.symptoms ?? [] }
    static func reasons(_ code: Int) -> [Reason] { help?.codes[errorCode(code)] ?? [] }
    static func manuals(_ model: ToiletModel) -> Manuals? { allManuals?[model.rawValue] }

    /// As on the remote control's display: 040B.
    static func errorCode(_ code: Int) -> String { String(format: "%04X", code) }

    static func error(_ code: Int) -> String {
        guard code != 0 else { return tr("code.none") }
        let key = "code.\(errorCode(code))"
        let text = tr(key)
        return text == key ? tr("code.unknown") : text
    }

    /// Without the name of the module in front, for a list that is sorted by module.
    static func errorWithoutModule(_ code: Int) -> String {
        let text = error(code)
        guard let colon = text.range(of: ": ") else { return text }
        let rest = text[colon.upperBound...]
        return rest.prefix(1).uppercased() + rest.dropFirst()
    }

    static func module(_ id: Int) -> String {
        switch id {
        case 1: return tr("part.mainControl")
        case 3: return tr("part.odour")
        case 4: return tr("part.showerUnit")
        case 5: return tr("part.lidLifter")
        case 6: return tr("part.dryerModule")
        case 7: return tr("part.waterHeating")
        case 8: return tr("part.seatHeating")
        case 9: return tr("part.panel")
        case 10: return tr("part.userDetection")
        case 11: return tr("part.proximity")
        case 12: return tr("part.light")
        case 13: return tr("part.flushModule")
        case 14: return tr("part.dryerUnit")
        case 15: return tr("part.flowHeater")
        default: return tr("part.module", "\(id)")
        }
    }

    static func model(_ model: ToiletModel) -> String {
        switch model {
        case .meraComfort: return "Mera Comfort"
        case .meraClassic: return "Mera Classic"
        case .meraFloorStanding: return tr("model.floorStanding")
        case .sela: return "Sela"
        case .tumaComfort: return "Tuma Comfort"
        case .tumaClassic: return "Tuma Classic"
        case .cama: return "Cama"
        case .alba: return "Alba"
        case .unknown: return tr("model.unknown")
        }
    }

    static func day(_ date: Date?) -> String {
        date?.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()) ?? tr("common.unknown")
    }

    /// The heading of a day in the log: "Today", "Yesterday" or the date, with the year when it is another.
    static func heading(_ day: Date?) -> String {
        guard let day else { return tr("common.unknownTime") }
        let calendar = Calendar.current
        if calendar.isDateInToday(day) || calendar.isDateInYesterday(day) {
            let formatter = DateFormatter()
            formatter.dateStyle = .long
            formatter.timeStyle = .none
            formatter.doesRelativeDateFormatting = true
            formatter.formattingContext = .beginningOfSentence
            return formatter.string(from: day)
        }
        let date = Date.FormatStyle.dateTime.day().month(.wide)
        return day.formatted(calendar.isDate(day, equalTo: Date(), toGranularity: .year) ? date : date.year())
    }

    static func moment(_ date: Date?) -> String {
        date?.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()) ?? tr("common.unknownTime")
    }

    /// iOS knows how every language counts days.
    static func days(_ count: Int) -> String {
        let text = length(DateComponents(day: count), .day, .full)
        // Norwegian and Swedish get the word for a day and a night, which nobody uses about this.
        switch tr("language") {
        case "nb": return text.replacingOccurrences(of: "døgn", with: count == 1 ? "dag" : "dager")
        case "sv": return text.replacingOccurrences(of: "dygn", with: count == 1 ? "dag" : "dagar")
        default: return text
        }
    }
    static func filterDays(_ filter: FilterFigures) -> String {
        filter.daysUntilChange.map(days) ?? tr("common.unknown")
    }
    /// How long a visit or a shower lasted: minutes and seconds.
    static func duration(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated))
    }

    static func minutes(_ count: Int) -> String { length(DateComponents(minute: count), .minute, .short) }

    private static func length(
        _ time: DateComponents, _ unit: NSCalendar.Unit, _ style: DateComponentsFormatter.UnitsStyle
    ) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        let formatter = DateComponentsFormatter()
        formatter.calendar = calendar
        formatter.allowedUnits = unit
        formatter.unitsStyle = style
        return formatter.string(from: time) ?? "\(time.day ?? time.minute ?? 0)"
    }

    /// Kept in one piece and in this order also where the text runs from right to left.
    static func signal(_ strength: Double) -> String { "\u{2066}\(Int(strength.rounded())) dBm\u{2069}" }

    static func occurrences(_ summary: ErrorSummary) -> String {
        guard let last = summary.last else { return tr("faults.count", "\(summary.count)") }
        return tr("faults.countLast", "\(summary.count)", moment(last))
    }

    static func share(_ summary: ErrorSummary, model: ToiletModel) -> String {
        let lines = [
            "Geberit AquaClean \(Texts.model(model))",
            tr("faults.shareCode", errorCode(summary.code), error(summary.code)),
            occurrences(summary)
        ]
        return (lines + reasons(summary.code).map { tr("faults.shareCause", $0.cause, $0.action) })
            .joined(separator: "\n")
    }

    static func logText(_ entry: LogEntry) -> String {
        entry.code.map { "\(errorCode($0)) \(error($0))" } ?? tr("descaling.descaled")
    }

    static func share(_ entries: [LogEntry], model: ToiletModel) -> String {
        let lines = entries.map { entry in (entry.date.map { "\(moment($0)) " } ?? "") + logText(entry) }
        return (["Geberit AquaClean \(Texts.model(model)): \(tr("faults.log"))"] + lines).joined(separator: "\n")
    }

    static func share(_ events: [ErrorEvent], model: ToiletModel) -> String {
        let lines = events.map { event in
            (event.date.map { "\(moment($0)) " } ?? "") + "\(errorCode(event.code)): \(error(event.code))"
        }
        return ([tr("faults.shareTitle", "Geberit AquaClean \(Texts.model(model))")] + lines).joined(separator: "\n")
    }

    static var unsure: String { tr("error.unsure") }
}

struct CounterLine: Identifiable {
    let id: Int
    let title: String
    var isSeconds = false
    var feature: Feature?

    func text(_ value: Int) -> String {
        guard isSeconds else { return value.formatted() }
        return Measurement(value: Double(value / 3600), unit: UnitDuration.hours)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided))
    }

    /// Those the toilet has told, and has.
    static func shown(_ all: [CounterLine], _ values: [Int: Int], has: (Feature) -> Bool) -> [CounterLine] {
        all.filter { values[$0.id] != nil && ($0.feature.map(has) ?? true) }
    }

    static let use = [
        CounterLine(id: 18, title: tr("statistics.visits")),
        CounterLine(id: 3, title: tr("part.analShower")),
        CounterLine(id: 10, title: tr("setting.oscillation")),
        CounterLine(id: 6, title: tr("part.ladyShower"), feature: .ladyShower),
        CounterLine(id: 11, title: tr("setting.ladyOscillation"), feature: .ladyShower),
        CounterLine(id: 12, title: tr("part.dryer"), feature: .dryer),
        CounterLine(id: 13, title: tr("part.odour"), feature: .odourExtraction),
        CounterLine(id: 14, title: tr("part.seatHeating"), feature: .seatTemperature),
        CounterLine(id: 15, title: tr("part.lidLifter"), feature: .lid),
        CounterLine(id: 19, title: tr("setting.systemFlush"), feature: .systemFlush)
    ]

    static let analStarts = [
        CounterLine(id: 4, title: tr("part.panel")),
        CounterLine(id: 5, title: tr("statistics.remote")),
        CounterLine(id: 24, title: tr("statistics.app"))
    ]

    static let ladyStarts = [
        CounterLine(id: 7, title: tr("part.panel"), feature: .ladyShower),
        CounterLine(id: 8, title: tr("statistics.remote"), feature: .ladyShower),
        CounterLine(id: 25, title: tr("statistics.app"), feature: .ladyShower)
    ]

    static let profiles = (1...4).map { CounterLine(id: 19 + $0, title: tr("statistics.profile", "\($0)")) }

    static let armCleanings = CounterLine(id: 17, title: tr("statistics.armCleanings"), feature: .armCleaning)

    static let time = [
        CounterLine(id: 0, title: tr("statistics.running"), isSeconds: true),
        CounterLine(id: 1, title: tr("statistics.active"), isSeconds: true)
    ]
}
