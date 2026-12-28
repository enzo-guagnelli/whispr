import Foundation

/// Totaux par jour, gardés même quand l'historique est effacé.
@MainActor
final class Stats: ObservableObject {
    static let shared = Stats()
    /// Vitesse moyenne au clavier, en mots par minute, pour estimer le temps gagné.
    static let typingSpeed = 40.0
    private static let speakingSpeed = 150.0

    struct Day: Codable, Equatable {
        var words = 0
        var seconds = 0.0
    }

    @Published private(set) var days: [String: Day]

    private static let format: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private init() {
        if let data = try? Data(contentsOf: AppFolder.stats), let saved = try? JSONDecoder().decode([String: Day].self, from: data) {
            days = saved
            return
        }
        // Premier lancement : on part des dictées déjà dans l'historique, dont la durée n'était pas notée.
        let history = (try? Data(contentsOf: AppFolder.history)).flatMap { try? JSONDecoder().decode([Transcript].self, from: $0) } ?? []
        days = [:]
        for item in history {
            let words = Self.count(item.text)
            record(words, Double(words) / Self.speakingSpeed * 60, item.date)
        }
        save()
    }

    func add(_ text: String, seconds: TimeInterval, date: Date = Date()) {
        record(Self.count(text), seconds, date)
        save()
    }

    private func record(_ words: Int, _ seconds: Double, _ date: Date) {
        days[Self.format.string(from: date), default: Day()].words += words
        days[Self.format.string(from: date), default: Day()].seconds += seconds
    }

    private func save() {
        try? JSONEncoder().encode(days).write(to: AppFolder.stats, options: .atomic)
    }

    static func count(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).filter { $0.contains(where: \.isLetter) || $0.contains(where: \.isNumber) }.count
    }

    var words: Int { days.values.reduce(0) { $0 + $1.words } }

    var secondsSaved: Double {
        max(0, days.values.reduce(0) { $0 + Double($1.words) / Self.typingSpeed * 60 - $1.seconds })
    }

    /// Jours d'affilée avec au moins une dictée. La série tient encore si on n'a pas dicté aujourd'hui.
    func streak(until today: Date = Date()) -> Int {
        var day = today
        var count = 0
        if words(on: day) == 0 { day = Self.previous(day) }
        while words(on: day) > 0 {
            count += 1
            day = Self.previous(day)
        }
        return count
    }

    func words(on date: Date) -> Int { days[Self.format.string(from: date)]?.words ?? 0 }

    /// Les derniers jours, du plus ancien à aujourd'hui.
    func last(_ count: Int) -> [(date: Date, words: Int)] {
        (0..<count).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }
            .map { ($0, words(on: $0)) }
    }

    private static func previous(_ date: Date) -> Date { Calendar.current.date(byAdding: .day, value: -1, to: date)! }
}
