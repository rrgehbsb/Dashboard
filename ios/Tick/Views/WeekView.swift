import SwiftUI

/// This week, one short line per day, then what's coming (a few at a time).
struct WeekView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var offset = 0
    @State private var openDay: String? = nil
    @State private var expanded: Set<String> = []
    @State private var testsOnly = false

    var body: some View {
        let today = IL.today
        let sunday = IL.add(today, -IL.weekday(today) + offset * 7)
        let days = (0..<7).map { IL.add(sunday, $0) }
        let saturday = days[6]
        let items = app.schoolItems(from: offset == 0 ? today : sunday, days: 200).filter { !$0.done }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(offset == 0 ? "This week" : offset == 1 ? "Next week" : "In \(offset) weeks").font(.syne(34)).foregroundStyle(pal.ink)
                    .padding(.top, 20)
                Text(range(sunday, saturday)).font(.geist(15)).foregroundStyle(pal.sub).padding(.top, 2)
                HStack(spacing: 18) {
                    if offset > 0 { SmallLink(title: "← Earlier") { withAnimation { offset -= 1 } } }
                    if offset < 8 { SmallLink(title: offset == 0 ? "Next week →" : "Later →") { withAnimation { offset += 1 } } }
                }
                .padding(.bottom, 6)
                Hairline()
                ForEach(days, id: \.self) { dk in dayRow(dk, items: items.filter { $0.dk == dk }) }

                comingUp(items.filter { $0.dk > saturday })
                    .padding(.top, 34)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await app.wake() }
        .sheet(item: Binding(get: { openDay.map { DayID(dk: $0) } }, set: { openDay = $0?.dk })) { d in
            DaySheet(dk: d.dk).environment(app).environment(\.pal, pal).tickSheet(pal)
        }
    }

    struct DayID: Identifiable { let dk: String; var id: String { dk } }

    private func range(_ a: String, _ b: String) -> String {
        let ma = IL.monthShort[IL.month(a) - 1], mb = IL.monthShort[IL.month(b) - 1]
        return ma == mb ? "\(IL.dayNum(a))–\(IL.dayNum(b)) \(ma)" : "\(IL.dayNum(a)) \(ma) – \(IL.dayNum(b)) \(mb)"
    }

    private func dayRow(_ dk: String, items: [AppModel.SchoolItem]) -> some View {
        let isToday = dk == IL.today
        let past = dk < IL.today
        let T = app.dayTimes(dk)
        let hol = app.school.holiday(dk)
        let m = T != nil ? app.morning(dk) : nil
        let a = T != nil ? app.afternoon(dk) : nil
        let todos = app.todos(dk).filter { !$0.done }.count
        return Button { openDay = dk } label: {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(IL.dayShort[IL.weekday(dk)]).font(.geist(14, .semibold)).foregroundStyle(isToday ? Palette.accent : past ? pal.faint : pal.sub)
                    Text("\(IL.dayNum(dk))").font(.syne(22)).foregroundStyle(past ? pal.faint : pal.ink)
                        .fixedSize()
                }
                .frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    if let T {
                        Text("School \(IL.hhmm(T.start))–\(IL.hhmm(T.end))").font(.geist(17, .medium)).foregroundStyle(past ? pal.faint : pal.ink)
                        let leave = m.map { "Leave \(IL.hhmm($0.pick.leave))" }
                        let home = a.map { "home \(IL.hhmm($0.pick.arrive))" }
                        let line = [leave, home].compactMap { $0 }.joined(separator: " · ")
                        if !line.isEmpty { Text(line).font(.geist(14)).foregroundStyle(pal.faint) }
                    } else if let hol {
                        Text("No school").font(.geist(17, .medium)).foregroundStyle(past ? pal.faint : pal.ink)
                        Text(hol.title).font(.geist(14)).foregroundStyle(pal.faint).lineLimit(2)
                    } else {
                        Text(IL.weekday(dk) >= 5 ? "Weekend" : "No school").font(.geist(17, .medium)).foregroundStyle(past ? pal.faint : pal.sub)
                    }
                    ForEach(items) { it in
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Circle().fill(it.kind == "test" ? Palette.accent : pal.sub).frame(width: 7, height: 7)
                            Text(it.title).font(.geist(15, .medium)).foregroundStyle(past ? pal.faint : pal.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if todos > 0 && !past {
                        Text("\(todos) to-do\(todos == 1 ? "" : "s")").font(.geist(14)).foregroundStyle(pal.faint)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .overlay(alignment: .leading) {
                if isToday { Rectangle().fill(Palette.accent).frame(width: 3).padding(.vertical, 10).offset(x: -12) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: coming up

    @ViewBuilder
    private func comingUp(_ items: [AppModel.SchoolItem]) -> some View {
        let list = testsOnly ? items.filter { $0.kind == "test" } : items
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Coming up").font(.syne(26)).foregroundStyle(pal.ink)
                Spacer()
                Button { withAnimation { testsOnly.toggle() } } label: {
                    Text(testsOnly ? "Show homework too" : "Tests only").font(.geist(14, .semibold)).foregroundStyle(pal.sub).underline()
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            if list.isEmpty {
                Text("Nothing yet. Tests from the school calendar show up here by themselves.")
                    .font(.geist(15)).foregroundStyle(pal.faint).padding(.top, 6)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(groups(list), id: \.0) { g in
                let open = expanded.contains(g.0)
                VStack(alignment: .leading, spacing: 0) {
                    SectionHead(title: g.0, trailing: "\(g.1.count)")
                    ForEach(open ? g.1 : Array(g.1.prefix(3))) { it in itemRow(it) }
                    if g.1.count > 3 {
                        Button { withAnimation(.easeOut(duration: 0.2)) { if open { expanded.remove(g.0) } else { expanded.insert(g.0) } } } label: {
                            Text(open ? "Show fewer" : "\(g.1.count - 3) more").font(.geist(15)).foregroundStyle(pal.sub)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 18)
            }
        }
    }

    private func groups(_ items: [AppModel.SchoolItem]) -> [(String, [AppModel.SchoolItem])] {
        let today = IL.today
        let nextSun = IL.add(today, 7 - IL.weekday(today))
        var out: [(String, [AppModel.SchoolItem])] = []
        func put(_ k: String, _ it: AppModel.SchoolItem) {
            if let i = out.firstIndex(where: { $0.0 == k }) { out[i].1.append(it) } else { out.append((k, [it])) }
        }
        for it in items {
            let label: String
            if it.dk < IL.add(nextSun, 7) { label = "Next week" }
            else if it.dk < IL.add(nextSun, 14) { label = "The week after" }
            else {
                let mo = IL.month(it.dk), y = IL.year(it.dk)
                let name = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][mo - 1]
                label = (mo == IL.month(today) && y == IL.year(today) ? "Later in \(name)" : name) + (y != IL.year(today) && mo != 1 ? " \(y)" : "")
            }
            put(label, it)
        }
        return out
    }

    private func itemRow(_ it: AppModel.SchoolItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(it.kind == "test" ? Palette.accent : pal.sub).frame(width: 7, height: 7)
            Text(it.title).font(.geist(16)).foregroundStyle(pal.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(IL.when(it.dk)).font(.geist(14)).foregroundStyle(pal.faint)
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) { Hairline() }
        .contentShape(Rectangle())
        .contextMenu {
            if it.kind == "hw" { Button("Done", systemImage: "checkmark") { app.setHomework(it.id, done: true) } }
            Button(it.fromCalendar ? "Hide" : "Delete", systemImage: "trash", role: .destructive) { app.removeSchoolItem(it) }
        }
    }
}
