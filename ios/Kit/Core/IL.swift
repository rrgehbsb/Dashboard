import Foundation

/// Israel time, always (the phone might be set to another zone; Israel switches
/// summer/winter time on its own dates). Day keys are "YYYY-MM-DD", times are minutes
/// after midnight (they can go past 1440 for after-midnight trains).
enum IL {
    static let tz = TimeZone(identifier: "Asia/Jerusalem")!
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        c.locale = Locale(identifier: "en_GB")
        c.firstWeekday = 1
        return c
    }()

    /// For testing: launch with `-fakeNow 2026-12-21T06:40` to pretend it's that time
    /// (`-fakeSpeed 15` lets a pretend morning pass 15 times faster).
    static let fakeStart: (Date, Date)? = {
        guard let s = UserDefaults.standard.string(forKey: "fakeNow"), !s.isEmpty else { return nil }
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        guard let d = f.date(from: s) else { return nil }
        return (d, Date())
    }()
    static var now: Date {
        if let (fake, real) = fakeStart { return fake.addingTimeInterval(Date().timeIntervalSince(real) * fakeSpeed) }
        return Date()
    }
    private static let fakeSpeed: Double = { let v = UserDefaults.standard.double(forKey: "fakeSpeed"); return v > 0 ? v : 1 }()

    /// With a pretend time: how far it is ahead of the real clock (widgets and the lock screen
    /// always count on the real one).
    static var shift: Double { fakeStart == nil ? 0 : now.timeIntervalSinceNow }
    static func real(_ d: Date) -> Date { d.addingTimeInterval(-shift) }

    private static let dkFmt: DateFormatter = {
        let f = DateFormatter()
        f.timeZone = tz
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dk(_ d: Date) -> String { dkFmt.string(from: d) }
    static var today: String { dk(now) }

    /// Start of an Israel day.
    static func start(_ dk: String) -> Date {
        guard let d = dkFmt.date(from: dk) else { return now }
        return cal.startOfDay(for: d.addingTimeInterval(12 * 3600))
    }
    static func date(_ dk: String, _ min: Int) -> Date {
        // add hours/minutes through the calendar so summer/winter change days stay right
        let s = start(dk)
        return cal.date(byAdding: .minute, value: min, to: s) ?? s.addingTimeInterval(Double(min) * 60)
    }
    static func minutes(_ d: Date) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    static func seconds(_ d: Date) -> Double { d.timeIntervalSince(cal.startOfDay(for: d)) }
    static var nowMin: Int { minutes(now) }
    /// Seconds since midnight (for mm:ss countdowns)
    static var nowSec: Double {
        let n = now
        return n.timeIntervalSince(cal.startOfDay(for: n))
    }
    /// 0 = Sunday … 6 = Saturday (as in the timetables)
    static func weekday(_ dk: String) -> Int { cal.component(.weekday, from: start(dk).addingTimeInterval(3600)) - 1 }
    static func add(_ dk: String, _ n: Int) -> String {
        dkFmt.string(from: cal.date(byAdding: .day, value: n, to: start(dk).addingTimeInterval(12 * 3600)) ?? now)
    }
    static func daysFrom(_ dk: String, to other: String? = nil) -> Int {
        let a = start(other ?? today), b = start(dk)
        return cal.dateComponents([.day], from: a, to: b).day ?? 0
    }
    static func hhmm(_ m: Int) -> String {
        let mm = ((m % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", mm / 60, mm % 60)
    }
    static func tm(_ s: String?) -> Int? {
        guard let s, !s.isEmpty else { return nil }
        let p = s.split(separator: ":")
        guard let h = Int(p[0]) else { return nil }
        return h * 60 + (p.count > 1 ? Int(p[1]) ?? 0 : 0)
    }

    static let dayShort = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    static let dayLong = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    static let monthShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    static func dayNum(_ dk: String) -> Int { Int(dk.suffix(2)) ?? 1 }
    static func month(_ dk: String) -> Int { Int(dk.dropFirst(5).prefix(2)) ?? 1 }
    static func year(_ dk: String) -> Int { Int(dk.prefix(4)) ?? 2026 }

    /// "Monday 21 Dec"
    static func longDate(_ dk: String) -> String { "\(dayLong[weekday(dk)]) \(dayNum(dk)) \(monthShort[month(dk) - 1])" }
    /// "Mon 21 Dec"
    static func shortDate(_ dk: String) -> String { "\(dayShort[weekday(dk)]) \(dayNum(dk)) \(monthShort[month(dk) - 1])" }
    /// "Today", "Tomorrow", "Thursday" (within a week), else "Thu 7 Jan"
    static func when(_ dk: String) -> String {
        let d = daysFrom(dk)
        if d == 0 { return "Today" }
        if d == 1 { return "Tomorrow" }
        if d == -1 { return "Yesterday" }
        if d > 1 && d < 7 { return dayLong[weekday(dk)] }
        let y = year(dk) != year(today) ? " \(year(dk))" : ""
        return shortDate(dk) + y
    }
    /// like when(), but "today"/"tomorrow" in lower case for the middle of a sentence
    static func whenMid(_ dk: String) -> String {
        let w = when(dk)
        return ["Today", "Tomorrow", "Yesterday"].contains(w) ? w.lowercased() : w
    }
    /// mm:ss or h:mm:ss
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%d:%02d", s / 60, s % 60)
    }
    /// "1 h 20 min", "45 min"
    static func span(_ mins: Int) -> String {
        if mins < 60 { return "\(mins) min" }
        let h = mins / 60, m = mins % 60
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }
}
