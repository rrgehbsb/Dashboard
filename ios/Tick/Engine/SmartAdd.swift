import Foundation

/// The one add box: "math test thu", "bio hw tomorrow", "coding 20:30", "call grandma
/// 19 oct 2027", "renew passport in a year". Works out what it is and when, and shows
/// it before saving.
struct Parsed: Equatable {
    enum Kind: Equatable { case todo, test, homework, food }
    var kind: Kind
    var title: String
    var dk: String
    var at: Int?          // a time of day, for to-dos
    var dateGiven: Bool   // the text named a day
    var subject: String?  // for tests / homework

    /// "Math test · Thursday 24 Dec"
    var preview: String {
        let what: String
        switch kind {
        case .todo: what = "To-do"
        case .test: what = "Test"
        case .homework: what = "Homework"
        case .food: what = "Food"
        }
        let t = at.map { " at " + IL.hhmm($0) } ?? ""
        return "\(what) · \(IL.when(dk))\(IL.daysFrom(dk) >= 2 && IL.daysFrom(dk) < 7 ? " " + String(IL.dayNum(dk)) + " " + IL.monthShort[IL.month(dk) - 1] : "")\(t)"
    }
}

enum SmartAdd {
    static let days: [String: Int] = ["sun": 0, "sunday": 0, "mon": 1, "monday": 1, "tue": 2, "tues": 2, "tuesday": 2, "wed": 3, "weds": 3, "wednesday": 3,
                                      "thu": 4, "thur": 4, "thurs": 4, "thursday": 4, "fri": 5, "friday": 5, "sat": 6, "saturday": 6,
                                      "ראשון": 0, "שני": 1, "שלישי": 2, "רביעי": 3, "חמישי": 4, "שישי": 5, "שבת": 6]
    static let months: [String: Int] = ["jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3, "apr": 4, "april": 4, "may": 5,
                                        "jun": 6, "june": 6, "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
                                        "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12]
    static let testWords: Set<String> = ["test", "exam", "quiz", "מבחן", "בוחן", "מבדק"]
    static let hwWords: Set<String> = ["hw", "homework", "ש\"ב", "שיעורי", "worksheet"]

    /// "1.5 l milk", "3.5 km", "ex 2.4": a number, not a date or a time.
    static let units: Set<String> = ["l", "liter", "liters", "litre", "litres", "ml", "kg", "kilo", "kilos", "g", "gr", "gram", "grams", "km", "m", "cm", "h", "hr", "hrs", "hour", "hours", "min", "mins", "minutes", "cup", "cups", "%", "ליטר", "קילו", "ק\"ג", "ק\"מ", "שעות", "שעה"]
    static let numberWords: Set<String> = ["ch", "chapter", "ex", "exercise", "exercises", "page", "pages", "p", "section", "unit", "question", "questions", "q", "תרגיל", "תרגילים", "פרק", "עמוד", "שאלה", "סעיף"]

    static func parse(_ raw: String, defaultDk: String, today: String = IL.today) -> Parsed? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var words = text.split(separator: " ").map(String.init)
        var used = Set<Int>()
        var dk: String? = nil
        var at: Int? = nil
        let low = words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ",.!?")) }

        func mark(_ r: ClosedRange<Int>) { r.forEach { used.insert($0) } }
        func dateOf(day: Int, month: Int, year: Int?) -> String? {
            var y = year ?? IL.year(today)
            if let yy = year, yy < 100 { y = 2000 + yy }
            var c = DateComponents(); c.year = y; c.month = month; c.day = day; c.hour = 12
            guard let d = IL.cal.date(from: c), IL.cal.component(.month, from: d) == month else { return nil }
            var k = IL.dk(d)
            if year == nil && k < today { // "19 oct" when that's passed means next year
                c.year = y + 1
                if let d2 = IL.cal.date(from: c) { k = IL.dk(d2) }
            }
            return k
        }
        func addMonths(_ n: Int) -> String {
            IL.dk(IL.cal.date(byAdding: .month, value: n, to: IL.start(today).addingTimeInterval(12 * 3600)) ?? IL.now)
        }

        var i = 0
        while i < low.count {
            let w = low[i]
            let next = i + 1 < low.count ? low[i + 1] : ""
            let next2 = i + 2 < low.count ? low[i + 2] : ""
            if w.wholeMatch(of: /\d{1,2}\.\d{1,2}/) != nil, units.contains(next) || (i > 0 && numberWords.contains(low[i - 1])) { i += 1; continue }
            if dk == nil {
                if ["today", "tonight", "היום", "הערב"].contains(w) { dk = today; mark(i...i) }
                else if ["tomorrow", "tmrw", "tmr", "מחר"].contains(w) { dk = IL.add(today, 1); mark(i...i) }
                else if w == "next", next == "week" { dk = IL.add(today, 7); mark(i...(i + 1)) }
                else if w == "next", let d = days[next] {
                    var off = (d - IL.weekday(today) + 7) % 7; if off == 0 { off = 7 }
                    if IL.weekday(today) + off <= 6 { off += 7 } // still this week: the one after
                    dk = IL.add(today, off); mark(i...(i + 1))
                }
                else if let d = days[w] {
                    var off = (d - IL.weekday(today) + 7) % 7; if off == 0 { off = 7 }
                    dk = IL.add(today, off); mark(i...i)
                    if ["on", "this", "ב", "יום", "ביום"].contains(i > 0 ? low[i - 1] : "") { mark((i - 1)...(i - 1)) }
                }
                else if w == "in", let n = Int(next) ?? (["a", "an", "one"].contains(next) ? 1 : nil) {
                    let unit = next2
                    if unit.hasPrefix("day") { dk = IL.add(today, n); mark(i...(i + 2)) }
                    else if unit.hasPrefix("week") { dk = IL.add(today, 7 * n); mark(i...(i + 2)) }
                    else if unit.hasPrefix("month") { dk = addMonths(n); mark(i...(i + 2)) }
                    else if unit.hasPrefix("year") { dk = addMonths(12 * n); mark(i...(i + 2)) }
                }
                else if let m = w.firstMatch(of: /^(\d{1,2})[\/.](\d{1,2})(?:[\/.](\d{2,4}))?$/) {
                    if let k = dateOf(day: Int(m.1)!, month: Int(m.2)!, year: m.3.flatMap { Int($0) }) { dk = k; mark(i...i) }
                }
                else if let d = Int(w.replacingOccurrences(of: "th", with: "").replacingOccurrences(of: "st", with: "").replacingOccurrences(of: "nd", with: "").replacingOccurrences(of: "rd", with: "")),
                        d >= 1, d <= 31, let mo = months[next] {
                    let y = Int(next2).flatMap { $0 >= 2000 || ($0 >= 24 && $0 < 100) ? $0 : nil }
                    if let k = dateOf(day: d, month: mo, year: y) { dk = k; mark(i...(i + (y != nil ? 2 : 1))) }
                }
                else if let mo = months[w], let d = Int(next), d >= 1, d <= 31 {
                    let y = Int(next2).flatMap { $0 >= 2000 || ($0 >= 24 && $0 < 100) ? $0 : nil }
                    if let k = dateOf(day: d, month: mo, year: y) { dk = k; mark(i...(i + (y != nil ? 2 : 1))) }
                }
            }
            if at == nil, !used.contains(i) {
                if let m = w.firstMatch(of: /^(\d{1,2})[:.](\d{2})(am|pm)?$/) {
                    var h = Int(m.1)!; let mi = Int(m.2)!
                    if m.3 == "pm" && h < 12 { h += 12 }; if m.3 == "am" && h == 12 { h = 0 }
                    if h < 24 && mi < 60 { at = h * 60 + mi; mark(i...i); if i > 0 && low[i - 1] == "at" { mark((i - 1)...(i - 1)) } }
                } else if let m = w.firstMatch(of: /^(\d{1,2})(am|pm)$/) {
                    var h = Int(m.1)!; if m.2 == "pm" && h < 12 { h += 12 }; if m.2 == "am" && h == 12 { h = 0 }
                    if h < 24 { at = h * 60; mark(i...i); if i > 0 && low[i - 1] == "at" { mark((i - 1)...(i - 1)) } }
                }
            }
            i += 1
        }
        let isTest = low.enumerated().contains { testWords.contains($0.element) }
        let isHw = !isTest && low.enumerated().contains { hwWords.contains($0.element) }
        // "ate chicken and rice", "had 2 eggs for breakfast"
        let foodStart = ["ate", "eaten", "had", "אכלתי"].contains(low.first ?? "") || (low.count > 1 && low[0] == "i" && ["ate", "had"].contains(low[1]))
        let foodMeal = low.indices.contains { i in i > 0 && low[i - 1] == "for" && ["breakfast", "lunch", "dinner", "snack"].contains(low[i]) }
        let isFood = !isTest && !isHw && (foodStart || foodMeal)
        // the title is what's left, tidied
        words = words.enumerated().filter { !used.contains($0.offset) }.map(\.element)
        while let l = words.last?.lowercased(), ["on", "by", "at", "for", "due", "ב", "ל"].contains(l) { words.removeLast() }
        var title = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if title.isEmpty { title = text }
        if let first = title.first, first.isLowercase { title = String(first).uppercased() + title.dropFirst() }
        var subject: String? = nil
        if isTest || isHw {
            let s = words.filter { !testWords.contains($0.lowercased()) && !hwWords.contains($0.lowercased()) && !["in", "on", "for", "a"].contains($0.lowercased()) }
            subject = s.first.map { $0.prefix(1).uppercased() + $0.dropFirst() }
            if let first = title.first { title = String(first).uppercased() + title.dropFirst() }
        }
        if isFood {
            var w = title.split(separator: " ").map(String.init)
            while let f = w.first?.lowercased(), ["i", "ate", "eaten", "had", "אכלתי"].contains(f) { w.removeFirst() }
            title = w.joined(separator: " ")
            if title.isEmpty { title = text }
        }
        let day = dk ?? defaultDk
        return Parsed(kind: isTest ? .test : isHw ? .homework : isFood ? .food : .todo, title: title, dk: isFood ? today : day, at: at, dateGiven: dk != nil, subject: subject)
    }
}
