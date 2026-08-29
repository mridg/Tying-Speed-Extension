import Foundation

/// Classification of a single key press. We only ever store the *bucket*,
/// never the key itself or the character it produced.
enum KeyKind: String, Codable {
    case character   // a key that contributes to "characters typed"
    case wordBreak   // space / return / tab — used to count words
    case delete      // delete / forward-delete
}

/// Aggregated typing activity for one wall-clock minute.
struct MinuteSample: Codable, Identifiable, Equatable {
    /// Epoch seconds truncated to the start of the minute. Also the id.
    let minute: Int
    var characters: Int = 0
    var wordBreaks: Int = 0
    var deletes: Int = 0
    /// Number of distinct seconds within the minute that had >= 1 keystroke.
    var activeSeconds: Int = 0

    var id: Int { minute }
    var date: Date { Date(timeIntervalSince1970: TimeInterval(minute)) }

    /// Standard WPM: (characters / 5) per minute. This sample spans one minute,
    /// so the words-per-minute value is simply characters / 5.
    var wpm: Double { Double(characters) / 5.0 }
}

/// All activity for one calendar day (local time). Kept forever.
struct DailyStat: Codable, Identifiable, Equatable {
    let day: String            // "yyyy-MM-dd" in the local calendar
    var characters: Int = 0
    var wordBreaks: Int = 0
    var deletes: Int = 0
    var activeSeconds: Int = 0
    var peakWPM: Double = 0     // best single qualifying minute that day

    var id: String { day }
    var words: Int { characters / 5 }
    var activeMinutes: Double { Double(activeSeconds) / 60.0 }
    var averageWPM: Double {
        activeSeconds > 0 ? (Double(characters) / 5.0) / (Double(activeSeconds) / 60.0) : 0
    }
    /// Rough "cleanliness": share of keystrokes that were not corrections.
    var accuracy: Double {
        let total = characters + deletes
        return total > 0 ? Double(characters) / Double(total) : 1
    }
}

/// Lifetime records and totals. Kept forever.
struct AllTimeRecord: Codable, Equatable {
    var bestMinuteWPM: Double = 0
    var bestMinuteDate: Date? = nil
    var bestDayAverageWPM: Double = 0
    var bestDayAverageDay: String? = nil
    var lifetimeCharacters: Int = 0
    var lifetimeWordBreaks: Int = 0
    var lifetimeDeletes: Int = 0
    var lifetimeActiveSeconds: Int = 0
    var firstSeen: Date? = nil
    /// Start-of-minute epoch of the most recent minute already folded into the
    /// aggregates above. Guards against double-counting across restarts.
    var lastFoldedMinute: Int = 0

    var lifetimeWords: Int { lifetimeCharacters / 5 }
    var lifetimeActiveHours: Double { Double(lifetimeActiveSeconds) / 3600.0 }
}

/// Everything persisted to disk, in one file.
struct PersistedData: Codable {
    var samples: [MinuteSample] = []
    var days: [DailyStat] = []
    var record: AllTimeRecord = AllTimeRecord()
}

enum DayKey {
    static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func string(for date: Date) -> String { formatter.string(from: date) }
}
