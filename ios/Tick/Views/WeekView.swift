import SwiftUI

/// This week: the next test and its study plan, one short line per day (tap to open it),
/// then what's coming, a few at a time.
struct WeekView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var open: String? = IL.today
    @State private var more: Set<String> = []
    @State private var filter = 0   // 0 everything, 1 tests only

    var body: some View {
        let today = IL.today
        let sunday = IL.add(today, -IL.weekday(today))
        let days = (0..<7).map { IL.add(sunday, $0) }
        let saturday = days[6]
        let items = app.schoolItems(from: sunday, days: 220).filter { !$0.done }
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PageHeader(title: "This week", sub: range(sunday, saturday))
                        .padding(.top, 8)
                    focus(items.filter { $0.dk >= today })
                        .padding(.top, 20)
                    ForEach(days, id: \.self) { dk in
                        // unfinished homework from past days waits on today
                        dayRow(dk, items: items.filter { $0.dk == dk && !(dk < today && $0.kind == "hw") }, late: dk == today ? app.lateHomework() : [])
                    }
                    comingUp(items.filter { $0.dk > saturday })
                        .padding(.top, 28)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .refreshable { await app.wake() }
        }
        .onAppear {
            // from the tests line on Today: open the day it's due
            if let d = app.weekFocus { open = d > today && d <= saturday ? d : today; app.weekFocus = nil }
        }
    }

    private func range(_ a: String, _ b: String) -> String {
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        let ma = months[IL.month(a) - 1], mb = months[IL.month(b) - 1]
        return ma == mb ? "\(IL.dayNum(a))–\(IL.dayNum(b)) \(ma)" : "\(IL.dayNum(a)) \(ma) – \(IL.dayNum(b)) \(mb)"
    }

    // MARK: the next test and its study plan

    @ViewBuilder
    private func focus(_ items: [AppModel.SchoolItem]) -> some View {
        let test = items.first { $0.kind == "test" && IL.daysFrom($0.dk) <= 7 }
        if let test {
            let sessions = studySessions(for: test)
            let total = sessions.reduce(0) { $0 + $1.mins }
            let also = items.first { $0.id != test.id && IL.daysFrom($0.dk) <= 7 }
            let nextIdx = sessions.firstIndex { !$0.done }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(Palette.accent).frame(width: 8, height: 8)
                    Text("\(test.title), \(IL.whenMid(test.dk))").font(.geist(16, .semibold)).foregroundStyle(pal.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if sessions.isEmpty {
                    Text(IL.daysFrom(test.dk) <= 0 ? "Good luck." : "No study time fits before it. Change your study hours on the You page.")
                        .font(.geist(14)).foregroundStyle(pal.sub).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("\(hours(total)) of study planned\(app.studyFirst ? ", before your hobbies" : ""): " + sessions.map { "\(IL.dayShort[IL.weekday($0.dk)]) \(hours($0.mins))" }.joined(separator: " · "))
                        .font(.geist(14)).foregroundStyle(pal.sub).lineSpacing(2).padding(.top, 4)
                        .fixedSize(horizontal: false, vertical: true)
                    GeometryReader { g in
                        HStack(spacing: 6) {
                            ForEach(Array(sessions.enumerated()), id: \.offset) { i, s in
                                Capsule().fill(s.done ? pal.ink : i == nextIdx ? Palette.accent : pal.future)
                                    .frame(width: max(8, (g.size.width - CGFloat(sessions.count - 1) * 6) * CGFloat(s.mins) / CGFloat(max(1, total))), height: 6)
                            }
                        }
                    }
                    .frame(height: 6)
                    .padding(.top, 10)
                    .accessibilityLabel("Study progress: \(sessions.filter(\.done).count) of \(sessions.count) sessions done")
                }
                if let also {
                    Text("Also: \(also.title) \(also.kind == "hw" ? "due " : "")\(IL.whenMid(also.dk))").font(.geist(14)).foregroundStyle(pal.faint)
                        .padding(.top, 10).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Hairline() }
            .overlay(alignment: .bottom) { Hairline() }
        } else {
            Hairline()
        }
    }

    private struct Session { let dk: String; let mins: Int; let done: Bool }

    private func studySessions(for test: AppModel.SchoolItem) -> [Session] {
        (1...3).reversed().compactMap { d in
            let dk = IL.add(test.dk, -d)
            let p = app.plan(dk)
            guard let b = p.blocks.first(where: { $0.id == "study-\(test.id)" }) else { return nil }
            let done = app.doneBlocks.contains(dk + "|" + b.id) || dk < IL.today || (dk == IL.today && IL.nowMin >= b.end)
            return Session(dk: dk, mins: b.end - b.start, done: done)
        }
    }

    private func hours(_ m: Int) -> String {
        m % 60 == 0 ? "\(m / 60) h" : m < 60 ? "\(m) min" : String(format: "%g h", Double(m) / 60)
    }

    // MARK: days

    private struct Item: Hashable { let t: Int; let name: String; let due: Bool; var school: AppModel.SchoolItem? = nil }

    private func dayItems(_ dk: String, _ school: [AppModel.SchoolItem], late: [AppModel.SchoolItem]) -> (blocks: [DayPlan.Block], items: [Item], dues: [Int]) {
        let p = app.plan(dk)
        let blocks = p.blocks.filter { $0.kind != .wake && $0.kind != .sleep }
        let first = p.times?.start ?? 8 * 60
        var items = blocks.map { b -> Item in
            switch b.kind {
            case .tripTo: return Item(t: b.start, name: "Leave · \(b.name)", due: false)
            case .tripHome: return Item(t: b.start, name: "Ride home · home \(IL.hhmm(b.end))", due: false)
            case .task: return Item(t: b.start, name: b.name, due: false)
            default: return Item(t: b.start, name: "\(b.name) until \(IL.hhmm(b.end))", due: false)
            }
        }
        let dues = school.map { $0.kind == "test" ? first + 45 : first }
        items += school.map { Item(t: $0.kind == "test" ? first + 45 : first, name: $0.kind == "test" ? $0.title : "\($0.title) due", due: true, school: $0) }
        items += late.map { Item(t: -1, name: "\($0.title) was due \(IL.whenMid($0.dk))", due: true, school: $0) }
        for t in app.todos(dk) where !t.done && t.at == nil { items.append(Item(t: 24 * 60, name: t.text, due: false)) }
        return (blocks, items.sorted { $0.t < $1.t }, dues)
    }

    private func dayRow(_ dk: String, items school: [AppModel.SchoolItem], late: [AppModel.SchoolItem]) -> some View {
        let isToday = dk == IL.today, past = dk < IL.today, isOpen = open == dk
        let d = dayItems(dk, school, late: late)
        let holiday = app.school.holiday(dk)?.title
        let now = IL.nowMin
        var parts = school.map { $0.kind == "test" ? $0.title : "\($0.title) due" }
        parts += late.map { "\($0.title) was due \(IL.whenMid($0.dk))" }
        parts += d.blocks.filter { [.school, .study, .routine, .task].contains($0.kind) }.map { "\($0.name) \(IL.hhmm($0.start))" }
        // each part kept in its own direction, so Hebrew names don't jumble the line
        let summary = parts.isEmpty ? (holiday.map { "No school · \u{2068}\($0)\u{2069}" } ?? "Free day") : parts.map { "\u{2068}\($0)\u{2069}" }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.easeOut(duration: 0.22)) { open = isOpen ? nil : dk }
            } label: {
                HStack(alignment: .center, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(isToday ? "Today" : IL.dayShort[IL.weekday(dk)]).font(.geist(14, .semibold)).foregroundStyle(isToday ? Palette.accent : pal.ink)
                            .fixedSize()
                        Text("\(IL.dayNum(dk))").font(.mono(14)).foregroundStyle(pal.faint)
                    }
                    .frame(width: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 9) {
                        GeometryReader { g in
                            let W = g.size.width
                            let x = { (m: Int) in CGFloat(max(0, min(1020, m - 360))) / 1020 * W }
                            ZStack(alignment: .topLeading) {
                                Capsule().fill(pal.track).frame(height: 6)
                                ForEach(d.blocks) { b in
                                    let c: Color = past ? pal.ink : isToday ? (b.end <= now ? pal.ink : b.start <= now + 90 ? Palette.accent : pal.future) : pal.future
                                    Capsule().fill(c).frame(width: max(4, x(b.end) - x(b.start)), height: 6).offset(x: x(b.start))
                                }
                                ForEach(Array(d.dues.enumerated()), id: \.offset) { _, m in
                                    Circle().fill(Palette.accent).frame(width: 8, height: 8)
                                        .overlay(Circle().stroke(pal.bg, lineWidth: 2))
                                        .offset(x: x(m) - 4, y: -9)
                                }
                            }
                        }
                        .frame(height: 6)
                        Text(summary).font(.geist(14)).foregroundStyle(past ? pal.faint : pal.sub)
                            .multilineTextAlignment(.leading).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold)).foregroundStyle(pal.ink)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .frame(width: 32, height: 32)
                        .overlay(Circle().strokeBorder(isOpen ? Palette.accent : pal.line, lineWidth: 1.5))
                }
                .padding(.vertical, 10)
                .frame(minHeight: 64)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(IL.dayLong[IL.weekday(dk)]) \(IL.dayNum(dk)): \(summary)")
            .accessibilityHint(isOpen ? "Close the day" : "Open the day")
            if isOpen {
                VStack(alignment: .leading, spacing: 0) {
                    if d.items.isEmpty {
                        Text("Nothing planned").font(.geist(15)).foregroundStyle(pal.faint).frame(minHeight: 30)
                    }
                    ForEach(d.items, id: \.self) { it in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Text(it.t >= 24 * 60 || it.t < 0 ? "" : IL.hhmm(it.t)).font(.mono(13)).foregroundStyle(pal.faint).frame(width: 44, alignment: .leading)
                            if let s = it.school {
                                Menu { itemActions(s) } label: {
                                    Text(it.name).font(.geist(15, .semibold)).foregroundStyle(Palette.accent)
                                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if s.kind == "hw" {
                                    Button { app.setHomework(s.id, done: true) } label: {
                                        Text("Done").font(.geist(15, .semibold)).foregroundStyle(pal.ink)
                                            .underline(true, color: Palette.accent)
                                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(s.title): done")
                                }
                            } else {
                                Text(it.name).font(.geist(15, .medium)).foregroundStyle(pal.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(minHeight: 30, alignment: .leading)
                    }
                }
                .padding(.leading, 58).padding(.bottom, 12)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: coming up

    @ViewBuilder
    private func comingUp(_ items: [AppModel.SchoolItem]) -> some View {
        let list = filter == 1 ? items.filter { $0.kind == "test" } : items
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Coming up").font(.geist(17, .semibold)).foregroundStyle(pal.ink)
                Spacer()
                UnderlineChoice(options: ["Everything", "Tests only"], picked: $filter)
            }
            .padding(.bottom, 2)
            .overlay(alignment: .bottom) { Hairline() }
            if list.isEmpty {
                Text(app.schoolSettings.cls != nil ? "Nothing yet. Tests from your class calendar show up here by themselves." : "Nothing yet. Add tests and homework with the round +.")
                    .font(.geist(15)).foregroundStyle(pal.faint).padding(.top, 12)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(groups(list), id: \.0) { g in
                let isOpen = more.contains(g.0)
                VStack(alignment: .leading, spacing: 0) {
                    Text(g.0).font(.geist(13)).foregroundStyle(pal.faint)
                    ForEach(isOpen ? g.1 : Array(g.1.prefix(3))) { it in itemRow(it) }
                    if g.1.count > 3 {
                        Button { withAnimation(.easeOut(duration: 0.2)) { if isOpen { more.remove(g.0) } else { more.insert(g.0) } } } label: {
                            Text(isOpen ? "Show fewer" : "\(g.1.count - 3) more in \(g.0.components(separatedBy: " · ")[0].replacingOccurrences(of: "Later in ", with: ""))")
                                .font(.geist(14, .semibold)).foregroundStyle(pal.sub)
                                .frame(minHeight: 40).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 16)
            }
        }
    }

    private func groups(_ items: [AppModel.SchoolItem]) -> [(String, [AppModel.SchoolItem])] {
        let today = IL.today
        let nextSun = IL.add(today, 7 - IL.weekday(today))
        let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        func span(_ a: String, _ b: String) -> String {
            IL.month(a) == IL.month(b) ? "\(IL.dayNum(a))–\(IL.dayNum(b)) \(IL.monthShort[IL.month(a) - 1])"
                : "\(IL.dayNum(a)) \(IL.monthShort[IL.month(a) - 1]) – \(IL.dayNum(b)) \(IL.monthShort[IL.month(b) - 1])"
        }
        let later = IL.add(nextSun, 14)
        var out: [(String, [AppModel.SchoolItem])] = []
        func put(_ k: String, _ it: AppModel.SchoolItem) {
            if let i = out.firstIndex(where: { $0.0 == k }) { out[i].1.append(it) } else { out.append((k, [it])) }
        }
        for it in items {
            let label: String
            if it.dk < IL.add(nextSun, 7) { label = "Next week · " + span(nextSun, IL.add(nextSun, 6)) }
            else if it.dk < later { label = span(IL.add(nextSun, 7), IL.add(nextSun, 13)) }
            else {
                let mo = IL.month(it.dk), y = IL.year(it.dk)
                let same = mo == IL.month(later) && y == IL.year(later)
                label = (same ? "Later in \(months[mo - 1])" : months[mo - 1]) + (y != IL.year(today) ? " \(y)" : "")
            }
            put(label, it)
        }
        return out
    }

    @ViewBuilder
    private func itemActions(_ it: AppModel.SchoolItem) -> some View {
        if it.kind == "hw" { Button("Done", systemImage: "checkmark") { app.setHomework(it.id, done: true) } }
        Button(it.fromCalendar ? "Hide" : "Delete", systemImage: "trash", role: .destructive) { app.removeSchoolItem(it) }
    }

    private func itemRow(_ it: AppModel.SchoolItem) -> some View {
        let src = it.fromCalendar ? "school calendar" : "you added it"
        let ready = it.kind == "test" && IL.daysFrom(it.dk) <= 3 ? " · study plan ready" : ""
        return Menu { itemActions(it) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(IL.shortDate(it.dk)).font(.mono(13)).foregroundStyle(pal.faint).frame(width: 74, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle().fill(it.kind == "test" ? Palette.accent : pal.sub).frame(width: 7, height: 7)
                        Text(it.title).font(.geist(16, .medium)).foregroundStyle(pal.ink).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(src + ready).font(.geist(13)).foregroundStyle(pal.faint)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Hairline() }
    }
}
