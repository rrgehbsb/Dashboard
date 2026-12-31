import Foundation

/// The 10-minute version of a lesson, worked out on the phone: which of the teacher's own
/// sentences stay. (When Claude has read the lesson, its choice replaces this one.)
enum Cut {
    /// About 10 minutes for a 45-minute lesson.
    static func target(_ seconds: Double) -> Double { min(max(seconds * 0.22, min(seconds, 120)), 1500) }

    static let test = ["מבחן", "במבחן", "המבחן", "למבחן", "בוחן", "בבוחן", "בגרות", "בבגרות", "מתכונת"]
    static let homework = ["שיעורי", "להגיש", "הגשה", "להגשה", "לבית", "בבית", "עמוד", "תרגיל", "תרגילים", "לשיעור"]
    static let weight = ["חשוב", "חשובה", "לב", "תזכרו", "לזכור", "זוכרים", "הגדרה", "נגדיר", "כלומר", "לכן", "נוסחה", "הנוסחה", "משפט", "המשפט", "חוק", "החוק", "מסקנה",
                         "לסיכום", "נסכם", "לסכם", "דוגמה", "לדוגמה", "נניח", "שלב", "הפתרון", "פתרון", "התשובה", "תשובה", "סיבה", "הסיבה", "ההבדל", "נקרא", "אומר"]
    static let talk = ["שקט", "תשבו", "לשבת", "טלפון", "טלפונים", "חסר", "נוכחות", "תצא", "צא", "תפסיקו", "הפסקה", "מזגן", "החלון", "הדלת", "שירותים", "תירגעו"]
    /// Words everyone says all the time: they say nothing about the lesson.
    static let common: Set<String> = Set("""
    אני אתה את אתם אתן הוא היא הם הן אנחנו אנו זה זאת זו אלה אלו כזה כזאת כאלה של שלי שלך שלו שלה שלנו שלכם שלהם לי לך לו לה לנו לכם להם אותי אותך אותו אותה אותנו אתכם אותם \
    על אל עם בלי כל כן לא אין יש היה הייתה היו יהיה תהיה יהיו להיות אם או אז גם רק עוד כבר עכשיו פה שם כאן מה מי למה איך איפה מתי כמה איזה איזו האם כי אבל אלא כמו בין לפני אחרי \
    ב ל מ ו ה ש כש שזה שאני שהוא שהיא שאתה שאתם שיש שלא וזה ואז וגם ולא הזה הזאת האלה בסדר טוב אוקיי אוקי נכון יופי רגע שנייה בואו בוא תראו תראה תגיד תגידו אומר אומרת אומרים אמר אמרתי \
    רוצה רוצים צריך צריכה צריכים יכול יכולה יכולים עושה עושים לעשות עשה עשינו הולך הולכים ללכת בא באים דבר דברים משהו מישהו כלום הכל הכול מאוד יותר פחות הרבה קצת ממש פשוט בעצם כאילו סתם אולי \
    אחד אחת שני שתי שניים שתיים שלוש שלושה ארבע ארבעה חמש חמישה פעם פעמים היום אתמול מחר יום שעה דקה דקות אנשים ילדים חברים מורה שיעור כיתה נו אה אהה המ הנה עד מן אחר אחרת אחרים לפי ככה כך \
    שאלה שאלות נראה נראה לראות ראיתם ראית תודה בבקשה סליחה לגבי בגלל עדיין תמיד אף פעם בכלל דווקא למשל נגיד
    """.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\\" }).map(String.init))

    static func words(_ s: String) -> [String] {
        s.components(separatedBy: CharacterSet(charactersIn: " .,?!:;\"'׳״()-–—…\n\t")).filter { !$0.isEmpty }
    }
    /// "והכוח" and "בכוח" are the same word as "כוח".
    static func stem(_ w: String) -> String {
        var x = w
        for _ in 0..<2 { if x.count > 3, let f = x.first, "והבלשמכ".contains(f) { x.removeFirst() } }
        return x
    }

    /// Which lines stay: pairs of first and last line.
    static func pick(_ lines: [Line], marks: [Double], seconds: Double) -> [[Int]] {
        guard lines.count > 6, seconds > 0 else { return lines.isEmpty ? [] : [[0, lines.count - 1]] }
        let W = lines.map { Self.words($0.s) }, stems = W.map { $0.filter { $0.count > 1 && !common.contains($0) }.map(stem).filter { !common.contains($0) && $0.count > 1 } }
        // what this lesson is about: the unusual words that keep coming back, all over it
        var count: [String: Int] = [:], parts: [String: Set<Int>] = [:]
        for (i, s) in stems.enumerated() { for w in s { count[w, default: 0] += 1; parts[w, default: []].insert(Int(lines[i].t / max(60, seconds / 12))) } }
        var worth: [String: Double] = [:]
        for (w, c) in count where c >= 2 { worth[w] = log2(Double(c) + 1) * (0.6 + 0.4 * min(3, Double(parts[w]?.count ?? 1)) / 3) }

        var score = [Double](repeating: 0, count: lines.count)
        for i in lines.indices {
            let n = Double(W[i].count)
            var v = Set(stems[i]).reduce(0) { $0 + (worth[$1] ?? 0.15) } / (4 + n).squareRoot()
            let has = { (l: [String]) in W[i].contains { l.contains($0) } }
            if has(weight) { v += 1.1 }
            if has(test) { v += 1.8 }
            if has(homework) { v += lines[i].t > seconds - 420 ? 2.6 : 0.9 }
            if has(talk) { v -= 1.8 }
            if n <= 3 { v -= 0.9 }                                     // "yes", "right", "ok"
            if lines[i].s.hasSuffix("?") { v -= 0.25 }
            if marks.contains(where: { lines[i].t > $0 - 40 && lines[i].t < $0 + 8 }) { v += 5 } // you pressed "On the test"
            score[i] = v
        }
        // an explanation is a passage, not one sentence: neighbours lift each other
        let k: [Double] = [0.35, 0.7, 1, 0.7, 0.35]
        var smooth = score
        for i in lines.indices {
            var a = 0.0, b = 0.0
            for (j, w) in k.enumerated() { let x = i + j - 2; if x >= 0, x < lines.count { a += score[x] * w; b += w } }
            smooth[i] = a / b
        }
        let long = lines.map { max(0.4, $0.e - $0.t) }
        func build(_ limit: Double) -> (parts: [[Int]], time: Double) {
            var keep = smooth.map { $0 >= limit }
            // close small holes, drop crumbs
            var i = 0
            while i < keep.count {
                guard !keep[i] else { i += 1; continue }
                var j = i; while j < keep.count, !keep[j] { j += 1 }
                if i > 0, j < keep.count, j - i <= 2, lines[j].t - lines[i - 1].e < 9 { for x in i..<j { keep[x] = true } }
                i = j
            }
            var out: [[Int]] = [], time = 0.0
            i = 0
            while i < keep.count {
                guard keep[i] else { i += 1; continue }
                var j = i; while j + 1 < keep.count, keep[j + 1], lines[j + 1].t - lines[j].e < 6 { j += 1 }
                let t = (i...j).reduce(0) { $0 + long[$1] }
                if t >= 7 || (i...j).contains(where: { score[$0] >= 3.5 }) { out.append([i, j]); time += lines[j].e - lines[i].t + 0.6 }
                i = j + 1
            }
            return (out, time)
        }
        let want = target(seconds)
        var lo = smooth.min() ?? 0, hi = smooth.max() ?? 1, best = build(lo)
        for _ in 0..<18 {
            let mid = (lo + hi) / 2, b = build(mid)
            if b.time > want { lo = mid } else { hi = mid }
            if abs(b.time - want) < abs(best.time - want), !b.parts.isEmpty { best = b }
        }
        return best.parts
    }

    /// Where the teacher may have talked about homework or a test (until Claude has read it).
    static func hints(_ lines: [Line], seconds: Double) -> (homework: [Line], tests: [Line]) {
        func hit(_ l: Line, _ list: [String]) -> Bool { let w = words(l.s); return w.contains { list.contains($0) } }
        let hw = lines.filter { l in l.s.contains("שיעורי בית") || l.s.contains("שיעורי הבית") || (l.t > seconds * 0.8 && hit(l, ["להגיש", "הגשה", "להגשה"])) }
        return (Array(hw.prefix(3)), Array(lines.filter { hit($0, ["מבחן", "במבחן", "המבחן", "למבחן", "בוחן"]) }.prefix(3)))
    }
}
