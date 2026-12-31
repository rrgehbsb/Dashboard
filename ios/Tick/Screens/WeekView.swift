import SwiftUI

/// Seven days, each drawn as its own skyline. Tap one to walk through it.
struct WeekView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var open: Day? = nil
    struct Day: Identifiable { let id: String }

    var body: some View {
        let today = IL.today
        let days = (0..<7).map { IL.add(today, $0) }
        let later = app.schoolItems(from: IL.add(today, 7), days: 120).filter { !$0.done }
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(days, id: \.self) { dk in
                        Button { open = Day(id: dk) } label: { DayLine(dk: dk) }.buttonStyle(PressRow())
                    }
                    if !later.isEmpty {
                        Text("Later").face(.title).padding(.top, 30).padding(.bottom, 8)
                        ForEach(later) { t in
                            HStack(alignment: .firstTextBaseline, spacing: 14) {
                                Text(t.title).face(.body).foregroundStyle(t.kind == "test" ? pal.ink : pal.dim).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                                Text(IL.shortDate(t.dk)).face(.body).monospacedDigit().foregroundStyle(pal.faint)
                            }
                            .frame(minHeight: 44)
                            .contextMenu { Button(t.fromCalendar ? "Hide" : "Delete", systemImage: t.fromCalendar ? "eye.slash" : "trash", role: t.fromCalendar ? nil : .destructive) { app.removeSchoolItem(t) } }
                        }
                    }
                }
                .padding(.horizontal, Look.side).padding(.top, 14).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .refreshable { await app.wake() }
        }
        .sheet(item: $open) { DaySheet(dk: $0.id).sheetLook(pal, app) }
        .onAppear { if let d = app.weekFocus { app.weekFocus = nil; if d <= IL.add(IL.today, 6) { open = Day(id: d) } } }
    }
}

/// One day of the week: name, leaving and finishing time, its skyline, what's on.
struct DayLine: View {
    let dk: String
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let plan = app.plan(dk)
        let leave = plan.morning?.pick.leave ?? plan.times?.start
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(IL.when(dk)).face(.lead, .semibold)
                Spacer()
                Text(leave.map { "\(IL.hhmm($0)) to \(IL.hhmm(plan.times?.end ?? 0))" } ?? (plan.holiday.map(Moments.holiday) ?? "Free"))
                    .face(.body).monospacedDigit().foregroundStyle(pal.faint)
            }
            Skyline(shape: app.cached("shape" + dk) { DayShape(app, plan) }, now: dk == IL.today ? IL.nowMin : nil).frame(height: 14).padding(.top, 10)
            let t = things(plan)
            if !t.isEmpty { Text(t).face(.small).foregroundStyle(pal.dim).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(.top, 8) }
        }
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }

    /// "English test. Volleyball practice 20:00. 2 to do."
    private func things(_ plan: DayPlan) -> String {
        let items = app.schoolItems(from: dk, days: 0).filter { !$0.done } + (dk == IL.today ? app.lateHomework() : [])
        var out = items.filter { $0.kind == "test" }.map(\.title)
        out += plan.blocks.filter { $0.kind == .study || $0.kind == .routine }.map { "\($0.name) \(IL.hhmm($0.start))" }
        let hw = items.filter { $0.kind == "hw" }.count
        if hw > 0 { out.append(hw == 1 ? items.first { $0.kind == "hw" }!.title : "\(hw) homework") }
        let todo = app.todos(dk).filter { !$0.done }.count
        if todo > 0 { out.append("\(todo) to do") }
        return out.isEmpty ? "" : out.joined(separator: ". ") + "."
    }
}

/// A day squeezed into one bar, 06:00 to midnight: school is white, your own things grey, trips darker. What's over is dim.
struct Skyline: View {
    let shape: DayShape
    var now: Int? = nil
    @Environment(\.pal) private var pal
    var body: some View {
        Canvas { ctx, size in
            let x = { (m: Int) -> CGFloat in CGFloat(min(1440, max(360, m)) - 360) / 1080 * size.width }
            let r = min(5, size.height / 2)
            ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: r), with: .color(pal.ink.opacity(0.1)))
            for b in shape.blocks where b.kind != .wake && b.kind != .sleep {
                let o: Double = switch b.kind { case .school: 1; case .tripTo, .tripHome: 0.3; default: 0.58 }
                let cut = min(b.end, max(b.start, now ?? 0))
                for (from, to, k) in [(b.start, cut, 0.4), (cut, b.end, 1.0)] where x(to) - x(from) > 0.5 {
                    let p = Path(roundedRect: CGRect(x: x(from), y: 0, width: max(3, x(to) - x(from) - 2), height: size.height), cornerRadius: r)
                    // two things at once: the later one covers the other
                    ctx.blendMode = .clear; ctx.fill(p, with: .color(.black))
                    ctx.blendMode = .normal; ctx.fill(p, with: .color(pal.ink.opacity(o * k)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One day up close, top to bottom.
struct DaySheet: View {
    let dk: String
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @State private var trip: TripPlan? = nil

    var body: some View {
        let plan = app.plan(dk)
        let on = plan.blocks.filter { $0.kind != .wake && $0.kind != .sleep }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(IL.when(dk)).face(.title)
                    if IL.daysFrom(dk) < 7 { Text(IL.longDate(dk)).face(.body).foregroundStyle(pal.dim) }
                    Skyline(shape: DayShape(app, plan), now: dk == IL.today ? IL.nowMin : nil).frame(height: 14).padding(.top, 18).padding(.bottom, 12)
                    if on.isEmpty { Text(plan.holiday.map(Moments.holiday) ?? "Nothing planned.").face(.body).foregroundStyle(pal.dim).frame(minHeight: 44) }
                    ForEach(on) { b in
                        Button { trip = b.trip } label: { PlanRow(icon: PlanRow.icon(b.kind), name: b.name, note: b.trip.map(way) ?? IL.span(b.end - b.start), at: b.start) }
                            .buttonStyle(PressRow()).allowsHitTesting(b.trip != nil)
                    }
                }
                .foregroundStyle(pal.ink).padding(.horizontal, Look.side).padding(.top, 34)
                VStack(alignment: .leading, spacing: 34) {
                    school(plan)
                    let todo = app.todos(dk)
                    if !todo.isEmpty { Part(title: "To do") { ForEach(todo) { TodoRow(t: $0) } } }
                }
                .padding(.horizontal, Look.side).padding(.top, 26).padding(.bottom, 40)
            }
        }
        .sheet(item: $trip) { TripSheet(plan: $0).sheetLook(pal, app) }
    }

    /// "Train 07:19, there 07:53"
    private func way(_ t: TripPlan) -> String {
        "Train \(IL.hhmm(t.pick.train.dep)), \(t.dir == "to" ? "there" : "home") \(IL.hhmm(t.pick.arrive))"
    }

    @ViewBuilder private func school(_ plan: DayPlan) -> some View {
        let items = app.schoolItems(from: dk, days: 0)
        if !items.isEmpty {
            Part(title: "For this day") {
                ForEach(items) { i in
                    if i.kind == "hw" { HomeworkRow(item: i, day: false) }
                    else {
                        Text(i.title).face(.lead, .regular).padding(.vertical, 11).padding(.leading, 40).frame(minHeight: 52)
                            .contextMenu { Button(i.fromCalendar ? "Hide" : "Delete", systemImage: i.fromCalendar ? "eye.slash" : "trash", role: i.fromCalendar ? nil : .destructive) { app.removeSchoolItem(i) } }
                    }
                }
            }
        }
        let v = app.school.lessons(dk, app.schoolSettings)
        let real = v.periods.filter { !$0.items.isEmpty || $0.status == "cancelled" }
        if plan.times != nil, !real.isEmpty {
            Part(title: "Lessons") {
                ForEach(real) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 18) {
                        Text(p.start ?? "").face(.body).monospacedDigit().foregroundStyle(pal.faint).frame(width: 50, alignment: .leading)
                        if p.status == "cancelled" {
                            Text((p.was.first.map { Subjects.name($0) } ?? "Lesson")).strikethrough().face(.body).foregroundStyle(pal.faint)
                            Spacer(minLength: 0)
                            Text("off").face(.body).foregroundStyle(pal.ink)
                        } else {
                            Text(Array(Set(p.items.map { Subjects.name($0.subject) })).sorted().enumerated().map { $0 == 0 ? $1 : lowFirst($1) }.joined(separator: " or ")).face(.body).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if p.status == "changed" || p.status == "added" { Text(p.status == "added" ? "added" : "changed").face(.body).foregroundStyle(pal.dim) }
                        }
                    }
                    .padding(.vertical, 8)
                }
                Text(v.published ? "Posted by the school." : "The usual week. The school hasn’t posted this day yet.").face(.small).foregroundStyle(pal.faint).padding(.top, 8)
                ForEach(v.notes, id: \.self) { Text($0).face(.small).foregroundStyle(pal.dim).padding(.top, 6) }
            }
        }
    }
}

extension TripPlan: Identifiable { var id: String { dk + dir } }
