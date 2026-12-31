import Foundation

/// Sample lessons for the demo (-demo YES). Everything here is made up.
@MainActor
enum Sample {
    static let physics = "פיזיקה", math = "מתמטיקה", history = "היסטוריה", cyber = "סייבר", hebrew = "לשון"

    static let slots: [Int: [Slot]] = {
        func d(_ l: [(Int, Int, String)]) -> [Slot] { l.map { Slot(start: $0.0, end: $0.1, subject: $0.2, teacher: "") } }
        return [
            0: d([(510, 555, math), (560, 605, cyber), (625, 670, hebrew), (675, 720, history)]),
            1: d([(510, 555, physics), (560, 605, math), (625, 670, history), (675, 720, cyber)]),
            2: d([(465, 510, math), (510, 555, physics), (560, 605, hebrew), (625, 670, cyber)]),
            3: d([(510, 555, cyber), (560, 605, cyber), (625, 670, math), (675, 720, hebrew)]),
            4: d([(465, 510, physics), (510, 555, physics), (560, 605, history), (625, 670, math)])
        ]
    }()

    /// `+` lines stay in the short version, `-` lines don't.
    private struct Talk { let subject: String, title: String, minutes: Double, text: String; var points: [(String, Int)] = []; var hw: [(String, Int)] = []; var test: [(String, Int, Int)] = []; var marks: [Int] = [] }

    private static let circle = Talk(subject: physics, title: "תנועה מעגלית", minutes: 44.6, text: """
    - בוקר טוב, תשבו בבקשה. מי חסר היום?
    - אפשר לסגור את הדלת? תודה.
    + אז היום מתחילים נושא חדש, תנועה מעגלית.
    + גוף נע במעגל, והמהירות שלו קבועה בגודל. נגיד עשרה מטר לשנייה, כל הזמן.
    + השאלה שלי אליכם פשוטה: יש לו תאוצה, או אין לו תאוצה?
    + רוב האנשים אומרים שאין, כי המהירות לא משתנה.
    + אבל מהירות היא וקטור. יש לה גודל ויש לה כיוון.
    + הכיוון משתנה בכל רגע, ולכן יש תאוצה. זה הדבר הכי חשוב בשיעור הזה.
    - רגע, אני מחפש את הטוש.
    - שקט בבקשה, עוד לא סיימתי.
    - כן, אפשר לצאת לשתות. מהר.
    + לאן התאוצה מצביעה? תמיד למרכז המעגל. תמיד.
    + לכן קוראים לה תאוצה צנטריפטלית, מחפשת מרכז.
    + הנוסחה היא וי בריבוע חלקי אר.
    + שימו לב: אם המהירות גדלה פי שניים, התאוצה גדלה פי ארבע.
    + ואם הרדיוס גדל פי שניים, התאוצה קטנה פי שניים.
    - מי רוצה לעלות ללוח? יופי, בוא.
    - לא, לא הצבע הזה. חכה שנייה.
    - טוב, מי שהעתיק יכול להרים את הראש.
    + עכשיו הטעות שכולם עושים במבחן.
    + אין דבר כזה כוח צנטריפטלי שמוסיפים לתרשים הכוחות.
    + זה שם של תפקיד. מישהו צריך למלא את התפקיד הזה.
    + במכונית שמסתובבת זה החיכוך. בירח זה כוח הכבידה. באבן על חוט זו המתיחות.
    + מי שמצייר לי חץ נוסף עם המילה צנטריפטלי, יורדות לו נקודות.
    - שאלה טובה, נחזור אליה אחר כך.
    - תפתחו מחברת בבקשה, כולם.
    + נעשה דוגמה. מכונית נכנסת לעיקול ברדיוס חמישים מטר, ומקדם החיכוך הוא חצי.
    + מה המהירות הכי גדולה שהיא יכולה לנסוע בלי להחליק?
    + שלב ראשון, תרשים כוחות: כובד למטה, נורמל למעלה, חיכוך לכיוון המרכז.
    + שלב שני, למעלה ולמטה אין תאוצה, אז הנורמל שווה לאם ג׳י.
    + שלב שלישי, מיו אם ג׳י שווה לאם וי בריבוע חלקי אר. והאם מצטמצם!
    + יוצא שורש של מאתיים וחמישים, בערך שש עשרה מטר לשנייה.
    + כלומר, משאית ומכונית קטנה מחליקות באותה מהירות.
    - טוב, יש לנו עוד כמה דקות.
    - תעתיקו את זה, אני עובר ביניכם.
    + לבית: עמוד מאה ארבעים ושתיים, תרגילים שלוש עד שבע.
    + ותזכרו, המבחן ביום חמישי הבא, והוא כולל את כל התנועה המעגלית.
    + מי שלא בטוח בתרשימי כוחות, שיחזור על זה קודם. בלי זה אין מה להתחיל.
    """, points: [("הכיוון משתנה בכל רגע, ולכן יש תאוצה.", 7), ("התאוצה תמיד למרכז המעגל: v²/r", 11), ("אין כוח צנטריפטלי בתרשים הכוחות. זה שם של תפקיד.", 20), ("משאית ומכונית קטנה מחליקות באותה מהירות.", 32)],
        hw: [("עמוד 142, תרגילים 3 עד 7", 35)], test: [("תנועה מעגלית", 36, 10)], marks: [20, 23])

    private static let chain = Talk(subject: math, title: "נגזרת של פונקציה מורכבת", minutes: 43.9, text: """
    - טוב, מי זוכר איפה עצרנו?
    - שבו בבקשה, אנחנו מתחילים.
    + היום לומדים לגזור פונקציה שיש לה פונקציה בתוך הבטן.
    + לזה קוראים פונקציה מורכבת. יש חיצונית ויש פנימית.
    + למשל, שתי איקס ועוד אחת, כל זה בחזקת חמש.
    + החיצונית היא משהו בחזקת חמש. הפנימית היא שתי איקס ועוד אחת.
    - רגע, תן לה לסיים את השאלה.
    - כן, את זה למדנו בשבוע שעבר.
    + הכלל: גוזרים את החיצונית, משאירים את הפנימית כמו שהיא, וכופלים בנגזרת הפנימית.
    + אז יוצא חמש כפול שתי איקס ועוד אחת בחזקת ארבע, כפול שתיים.
    + כלומר עשר כפול שתי איקס ועוד אחת בחזקת ארבע.
    + הטעות הכי נפוצה היא לשכוח לכפול בנגזרת הפנימית.
    + בכל תרגיל, לפני שמתחילים, תסמנו לי בעיגול את הפנימית.
    - מי מוכן לעלות? לא, משהו אחר הפעם.
    - שלוש דקות לבד, ואז נבדוק.
    + עכשיו עם שורש. שורש של איקס בריבוע ועוד תשע.
    + נגזרת של שורש היא אחד חלקי פעמיים השורש, כפול הנגזרת הפנימית, שתי איקס.
    + השתיים מצטמצמת, ונשאר איקס חלקי השורש.
    - יפה מאוד, זה בדיוק זה.
    + לבית: דף העבודה, כל הסעיפים האי־זוגיים.
    """, points: [("גוזרים את החיצונית, משאירים את הפנימית, וכופלים בנגזרת הפנימית.", 8), ("הטעות הכי נפוצה: לשכוח את הנגזרת הפנימית.", 11), ("לפני שמתחילים, סמנו בעיגול את הפנימית.", 12)],
        hw: [("דף העבודה, כל הסעיפים האי־זוגיים", 19)])

    private static let steam = Talk(subject: history, title: "המהפכה התעשייתית", minutes: 44.1, text: """
    - בואו נתחיל, מי מקריא?
    + המהפכה התעשייתית מתחילה באנגליה, באמצע המאה השמונה עשרה.
    + השאלה הראשונה היא למה דווקא שם.
    + היה פחם, היו נהרות ונמלים, והיה כסף להשקיע.
    + ובאותו זמן אנשים עוזבים את הכפרים ומחפשים עבודה בעיר.
    - תודה, אפשר לשבת.
    - עוד מישהו רוצה להוסיף?
    + הדבר ששינה הכול הוא מנוע הקיטור.
    + עד אז מפעל היה חייב לשבת ליד נהר. עכשיו הוא יכול לשבת בכל מקום.
    + תזכרו את הרעיון הזה: מקור האנרגיה קובע איפה אנשים גרים.
    - יש לנו סרטון קצר, אם המקרן יעבוד.
    - טוב, הוא לא עובד. נמשיך בלי.
    + מה המחיר? ימי עבודה של שתים עשרה שעות, ילדים במפעלים, צפיפות בערים.
    + בשאלה במבחן אני מבקש תמיד גם השפעה חיובית וגם שלילית.
    + מי שכותב רק צד אחד, מקבל חצי מהנקודות.
    """, points: [("פחם, נהרות ונמלים, וכסף להשקיע: לכן דווקא באנגליה.", 3), ("מקור האנרגיה קובע איפה אנשים גרים.", 9), ("במבחן: תמיד השפעה חיובית וגם שלילית.", 13)], marks: [13])

    private static let keys = Talk(subject: cyber, title: "הצפנה סימטרית וא־סימטרית", minutes: 44.4, text: """
    - להדליק מחשבים, ומסכים אליי בבקשה.
    + הצפנה סימטרית: אותו מפתח נועל, ואותו מפתח פותח.
    + היא מהירה מאוד, אבל יש לה בעיה אחת. איך מעבירים את המפתח?
    + אם שלחתם את המפתח באותו ערוץ, כל מי שמקשיב קיבל גם אותו.
    - לא, זה תרגיל של שבוע שעבר.
    - תשמרו את הקובץ לפני שאתם סוגרים.
    + פה נכנסת הצפנה א־סימטרית. לכל אחד יש שני מפתחות, ציבורי ופרטי.
    + מה שננעל בציבורי נפתח רק בפרטי.
    + את הציבורי אפשר לפרסם בעיתון. את הפרטי לא נותנים לאף אחד.
    - מי סיים? תעזור למי שלידך.
    + היא איטית, ולכן בפועל משלבים: א־סימטרית כדי להעביר מפתח, ואז סימטרית לכל השאר.
    + זה בדיוק מה שקורה כשאתם נכנסים לאתר עם מנעול.
    + לשיעור הבא תביאו דוגמה לאתר, ואיזה אלגוריתם הוא משתמש בו.
    """, points: [("בסימטרית הבעיה היא איך מעבירים את המפתח.", 2), ("מה שננעל בציבורי נפתח רק בפרטי.", 7), ("בפועל משלבים את שתיהן.", 10)],
        hw: [("להביא דוגמה לאתר, ואיזה אלגוריתם הוא משתמש בו", 12)])

    private static func short(_ s: String, _ t: String, _ m: Double, _ lines: [String]) -> Talk {
        Talk(subject: s, title: t, minutes: m, text: "- טוב, בואו נתחיל.\n" + lines.map { "+ " + $0 }.joined(separator: "\n") + "\n- יפה, נמשיך בשיעור הבא.", points: lines.prefix(2).enumerated().map { ($0.element, $0.offset + 1) })
    }

    /// Fills the model with a school day and the week before it.
    static func fill(_ m: TapeModel) {
        let new = UserDefaults.standard.bool(forKey: "demoNew")
        m.sample("settings", new ? ["name": "Sam"] : ["name": "Sam", "tapeSetup": 1])
        m.sample("school", new ? [:] : [School.Settings.key: .obj(["cls": "11-3", "trip": true, "mine": .arr(["מתמטיקה", "מדעי המחשב"])])])
        m.sample("tape-exams", new ? [:] : [exam.id: (try? JSONEncoder().encode(exam)).flatMap(JSON.parse) ?? .null])
        guard !new else { return }
        let t = IL.today, now = IL.nowMin
        var past = 0
        var day = t
        let today = [circle, chain, steam, keys]
        for (i, s) in (slots[IL.weekday(t)] ?? []).enumerated() where s.end <= now {
            let talk = today.first { $0.subject == s.subject } ?? today[i % 4]
            put(m, talk, t, s, heard: false)
        }
        let old = [
            short(cyber, "לחיצת יד משולשת", 42, ["לפני ששולחים מידע, שני הצדדים מסכימים שהם מדברים.", "שלוש הודעות: אני רוצה, גם אני רוצה, מתחילים.", "אם אחת מהן הולכת לאיבוד, שולחים אותה שוב.", "ככה פועל טי סי פי, ולכן הוא אמין אבל איטי יותר."]),
            short(math, "נגזרת של מכפלה ומנה", 44, ["נגזרת של מכפלה היא לא מכפלה של נגזרות.", "גוזרים את הראשונה כפול השנייה, ועוד הראשונה כפול נגזרת השנייה.", "במנה הסדר חשוב, כי יש שם מינוס."]),
            short(hebrew, "משפט מורכב ומשפט מחובר", 41, ["במשפט מחובר שני חלקים שיכולים לעמוד לבד.", "במשפט מורכב אחד החלקים תלוי בשני.", "בדיקה קלה: תנסו לשים נקודה באמצע."]),
            short(history, "עידן הנאורות", 43, ["הרעיון המרכזי הוא שהשכל עומד מעל המסורת.", "מכאן מגיעות הזכויות הטבעיות של האדם.", "שימו לב מי לא נכלל אז במילה אדם."]),
            short(physics, "החוק השני של ניוטון", 45, ["סכום הכוחות שווה למסה כפול תאוצה.", "קודם תרשים כוחות, ורק אחר כך משוואה.", "הכיוון של התאוצה הוא הכיוון של שקול הכוחות."]),
            short(physics, "חיכוך סטטי וקינטי", 44, ["חיכוך סטטי הוא לא מספר קבוע, הוא גדל עד המקסימום.", "ברגע שהגוף זז, עוברים לחיכוך קינטי, והוא קטן יותר."])
        ]
        while past < 10 {
            day = IL.add(day, -1)
            for s in slots[IL.weekday(day)] ?? [] {
                guard let talk = old.filter({ $0.subject == s.subject })[safe: past % 2] ?? old.first(where: { $0.subject == s.subject }) else { continue }
                put(m, talk, day, s, heard: past > 3)
                past += 1
            }
            if IL.daysFrom(day) < -9 { break }
        }
        if UserDefaults.standard.bool(forKey: "recording"), let s = slots[IL.weekday(t)]?.first(where: { now >= $0.start && now < $0.end }) { live(m, s, today.first { $0.subject == s.subject } ?? steam) }
    }

    private static func put(_ m: TapeModel, _ k: Talk, _ dk: String, _ s: Slot, heard: Bool) {
        let (l, lines) = make(k, dk, s.start, heard: heard, id: "\(dk)-\(IL.hhmm(s.start).replacingOccurrences(of: ":", with: ""))-demo")
        m.tapes.sample(l, lines)
    }

    private static func make(_ k: Talk, _ dk: String, _ start: Int, heard: Bool, id: String) -> (Lesson, [Line]) {
        let all = k.text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let secs = k.minutes * 60, words = all.map { Double($0.split(separator: " ").count) }
        let keep = all.map { $0.hasPrefix("+") }
        let kept = zip(words, keep).filter(\.1).reduce(0) { $0 + $1.0 }, cutOut = zip(words, keep).filter { !$0.1 }.reduce(0) { $0 + $1.0 }
        let inside = secs * 0.215, outside = secs - inside
        var t = 0.0, lines: [Line] = []
        for i in all.indices {
            let d = keep[i] ? words[i] / kept * inside : words[i] / cutOut * outside
            lines.append(Line(t: t, e: t + d - (keep[i] ? 0.4 : d * 0.5), s: String(all[i].dropFirst(2))))
            t += d
        }
        var cut: [[Int]] = [], i = 0
        while i < all.count { if keep[i] { var j = i; while j + 1 < all.count, keep[j + 1] { j += 1 }; cut.append([i, j]); i = j + 1 } else { i += 1 } }
        var l = Lesson(id: id, dk: dk, start: start)
        l.seconds = secs; l.subject = k.subject; l.state = .written; l.cut = cut; l.heard = heard
        l.marks = k.marks.map { lines[$0].e }
        l.levels = noise(Int(secs), seed: UInt64(abs(id.hashValue % 9999) + 7), lines, keep)
        l.notes = Notes(title: k.title, points: k.points.map { .init(text: $0.0, t: lines[$0.1].t) }, homework: k.hw.map { .init(text: $0.0, dk: nil, t: lines[$0.1].t) },
                        tests: k.test.map { .init(text: $0.0, dk: IL.add(dk, $0.2), t: lines[$0.1].t) }, by: "claude", at: 1)
        return (l, lines)
    }

    /// Loudness that looks like someone talking: phrases, breaths, a quieter room in between.
    private static func noise(_ n: Int, seed: UInt64, _ lines: [Line], _ keep: [Bool]) -> Data {
        var x = seed &* 6364136223846793005 &+ 1442695040888963407
        func r() -> Double { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return Double(x % 10000) / 10000 }
        var out = Data(), swell = 0.5, li = 0
        for s in 0..<n {
            while li + 1 < lines.count, lines[li + 1].t <= Double(s) { li += 1 }
            swell += (r() - 0.5) * 0.3; swell = min(1, max(0.25, swell))
            let talk = keep[li] ? 1.0 : (r() < 0.55 ? 0.75 : 0.35), breath = r() < 0.16 ? 0.25 : 1
            out.append(UInt8(min(255, 60 + 150 * swell * talk * breath + 25 * r())))
        }
        return out
    }

    /// A lesson being taped right now (words appear, the marks move).
    private static func live(_ m: TapeModel, _ s: Slot, _ k: Talk) {
        let (l0, lines) = make(k, IL.today, s.start, heard: false, id: "\(IL.today)-live-demo")
        var l = Lesson(id: l0.id, dk: l0.dk, start: s.start); l.subject = s.subject
        let at = Double(IL.nowMin - s.start) * 60
        let lv = Array(l0.levels)
        m.rec.pretend(l, s, lines.filter { $0.e < at }, at, (0..<90).map { lv[(Int(at) + $0 * 7) % lv.count] })
        let next = lines.first { $0.e >= at }?.s.split(separator: " ").map(String.init) ?? []
        Task { @MainActor in
            var t = at, w = 0, i = 0
            while !Task.isCancelled, m.rec.running {
                m.rec.pretendWave(lv[(Int(at) + (90 + i) * 7) % lv.count], t, lines.filter { $0.e < at }, w > 0 ? [Line(t: at, e: t, s: next.prefix(w).joined(separator: " "))] : [])
                try? await Task.sleep(nanoseconds: 250_000_000)
                t += 0.25; i += 1
                if i % 2 == 0, w < next.count { w += 1 }
            }
        }
    }

    static let exam = Exam(id: "ex-demo", subject: physics, title: "תנועה מעגלית", minutes: 45, questions: [
        .init(points: 20, text: "גוף נע במעגל במהירות שגודלה קבוע. תלמיד טוען: ״המהירות קבועה, ולכן אין תאוצה״. הסבירו מדוע הטענה שגויה, וציינו את הכיוון של התאוצה.",
              solution: "מהירות היא וקטור. הגודל קבוע, אבל הכיוון משתנה בכל רגע, ולכן יש תאוצה. היא מצביעה תמיד למרכז המעגל, וגודלה $a = \\frac{v^2}{r}$."),
        .init(points: 25, text: "מכונית שמסתה $1200\\,\\text{kg}$ נוסעת בעיקול אופקי שרדיוסו $45\\,\\text{m}$. מקדם החיכוך הסטטי הוא $0.5$. ($g = 10\\,\\tfrac{\\text{m}}{\\text{s}^2}$)\nא. שרטטו את תרשים הכוחות הפועלים על המכונית.\nב. מהי המהירות המרבית שבה המכונית לא תחליק?\nג. כיצד תשתנה התשובה אם מסת המכונית תהיה כפולה?",
              solution: "א. כובד למטה, נורמל למעלה, חיכוך סטטי לכיוון מרכז המעגל. לא מוסיפים ״כוח צנטריפטלי״.\nב. $\\mu m g = \\frac{m v^2}{r}$, ולכן $v = \\sqrt{\\mu g r} = \\sqrt{0.5 \\cdot 10 \\cdot 45} = 15\\,\\tfrac{\\text{m}}{\\text{s}}$.\nג. לא תשתנה. המסה מצטמצמת."),
        .init(points: 25, text: "אבן שמסתה $0.2\\,\\text{kg}$ קשורה לחוט שאורכו $0.8\\,\\text{m}$ ומסתובבת במעגל אופקי על שולחן חסר חיכוך, במהירות $4\\,\\tfrac{\\text{m}}{\\text{s}}$.\nא. איזה כוח ממלא כאן את התפקיד הצנטריפטלי?\nב. חשבו את המתיחות בחוט.\nג. פי כמה תגדל המתיחות אם המהירות תגדל פי שניים?",
              solution: "א. המתיחות בחוט.\nב. $T = \\frac{m v^2}{r} = \\frac{0.2 \\cdot 4^2}{0.8} = 4\\,\\text{N}$.\nג. פי ארבעה, כי המהירות בריבוע."),
        .init(points: 30, text: "כדור שמסתו $0.5\\,\\text{kg}$ קשור לחוט שאורכו $1\\,\\text{m}$ ומסתובב במעגל אנכי. ($g = 10\\,\\tfrac{\\text{m}}{\\text{s}^2}$)\nא. סמנו את הכוחות הפועלים על הכדור בנקודה הגבוהה ביותר.\nב. מהי המהירות המזערית בנקודה הגבוהה, שבה החוט עדיין מתוח?\nג. בנקודה הנמוכה ביותר המהירות היא $7\\,\\tfrac{\\text{m}}{\\text{s}}$. מהי המתיחות שם?",
              solution: "א. כובד ומתיחות, שניהם כלפי מטה (לכיוון המרכז).\nב. במצב הגבולי $T = 0$, ולכן $m g = \\frac{m v^2}{r}$ ומתקבל $v = \\sqrt{g r} = \\sqrt{10} \\approx 3.2\\,\\tfrac{\\text{m}}{\\text{s}}$.\nג. $T - m g = \\frac{m v^2}{r}$, ולכן $T = 0.5 \\cdot 10 + \\frac{0.5 \\cdot 7^2}{1} = 29.5\\,\\text{N}$.")
    ], made: 1, lessons: [])
}
