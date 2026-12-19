import SwiftUI

/// "Change bus": each way to get there, with when you'd arrive and how late that is
/// against what you're allowed.
struct BusSheet: View {
    let plan: TripPlan
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let fresh = (plan.dir == "to" ? app.morning(plan.dk) : app.afternoon(plan.dk)) ?? plan
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(plan.dir == "to" ? "Change bus" : "Change train").font(.syne(32)).foregroundStyle(pal.ink).padding(.top, 26)
                Text(intro(fresh)).font(.geist(15)).foregroundStyle(pal.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6).padding(.bottom, 10)
                ForEach(Array(fresh.ways.enumerated()), id: \.element.id) { i, w in
                    row(fresh, w, chosen: i == fresh.chosen, suggested: i == fresh.suggested)
                }
                Text("Times are from the timetable. Your bus usually runs a little late at this hour, so the app leaves you room on the platform.")
                    .font(.geist(13)).foregroundStyle(pal.faint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .presentationDetents([.medium, .large])
    }

    private func intro(_ p: TripPlan) -> String {
        if p.dir == "to" {
            let first = "First lesson \(IL.hhmm(p.times.start))."
            return p.times.lateOK > 0 ? "\(first) You can be up to \(p.times.lateOK) min late." : first
        }
        return "School ends \(IL.hhmm(p.times.end)). Pick the train you’ll take."
    }

    private func row(_ p: TripPlan, _ w: Way, chosen: Bool, suggested: Bool) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            app.choose(w, in: p)
            dismiss()
        } label: {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    Circle().strokeBorder(chosen ? Palette.accent : pal.faint, lineWidth: 2)
                    if chosen { Circle().fill(Palette.accent).frame(width: 10, height: 10) }
                }
                .frame(width: 22, height: 22).padding(.top, 2)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(p, w)).font(.geist(18, .semibold)).foregroundStyle(pal.ink)
                    note(p, w)
                    if suggested { Text("Suggested").font(.geist(13)).foregroundStyle(pal.faint) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) { Hairline() }
    }

    private func title(_ p: TripPlan, _ w: Way) -> String {
        if p.dir == "to" { return w.bus.map { "Bus \($0.line) at \(IL.hhmm($0.at))" } ?? "Train \(IL.hhmm(w.train.dep))" }
        return "Train \(IL.hhmm(w.train.dep))" + (w.bus.map { " · bus \($0.line) \(IL.hhmm($0.at))" } ?? "")
    }

    @ViewBuilder
    private func note(_ p: TripPlan, _ w: Way) -> some View {
        if p.dir == "to" {
            let diff = w.arrive - p.times.start
            let n = diff < 0 ? "\(-diff) min early" : diff == 0 ? "right on time" : diff <= p.times.lateOK ? "\(diff) min late, that’s ok" : "\(diff) min late, too late"
            (Text("At school \(IL.hhmm(w.arrive)) ").foregroundStyle(pal.ink) + Text("· \(n)").foregroundStyle(diff > p.times.lateOK ? Palette.accent : pal.sub))
                .font(.geist(15))
            Text("Train \(IL.hhmm(w.train.dep))" + (w.busSafe.map { $0 < 0 ? " · tight if the bus is late" : " · \($0) min to spare at the station" } ?? ""))
                .font(.geist(14)).foregroundStyle(pal.faint)
        } else {
            Text("Leave school \(IL.hhmm(w.leave)) · home \(IL.hhmm(w.arrive))").font(.geist(15)).foregroundStyle(pal.sub)
        }
    }
}

/// The whole day, start to end.
struct DaySheet: View {
    var dk: String = IL.today
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let plan = app.plan(dk)
        let now = IL.nowMin
        let cur = dk == IL.today ? plan.current(now: now, done: app.doneBlocks) : nil
        let curIdx = cur.flatMap { c in plan.blocks.firstIndex { $0.id == c.id } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(dk == IL.today ? "Today" : IL.longDate(dk)).font(.syne(32)).foregroundStyle(pal.ink).padding(.top, 26).padding(.bottom, 10)
                if plan.blocks.count <= 1 && plan.times == nil {
                    Text(plan.holiday.map { "No school: \($0)" } ?? "No school.").font(.geist(17)).foregroundStyle(pal.sub).padding(.vertical, 10)
                }
                ForEach(Array(plan.blocks.enumerated()), id: \.element.id) { i, b in
                    let past = (curIdx != nil && i < curIdx!) || app.doneBlocks.contains(dk + "|" + b.id)
                    let isNow = cur?.id == b.id
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(IL.hhmm(b.start)).font(.mono(15)).foregroundStyle(isNow ? Palette.accent : past ? pal.faint : pal.sub)
                            .frame(width: 50, alignment: .leading)
                        (Text(b.name).font(.geist(17, isNow ? .semibold : .medium)).foregroundStyle(past ? pal.faint : pal.ink)
                         + Text(b.note.isEmpty ? "" : "  " + b.note).font(.geist(15)).foregroundStyle(pal.faint))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Hairline() }
                }
                LessonsList(dk: dk).padding(.top, 26)
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .presentationDetents([.medium, .large])
    }
}

/// The day's lessons, with changes marked (when the school has posted the day).
struct LessonsList: View {
    let dk: String
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        let s = app.schoolSettings
        let v = app.school.lessons(dk, s)
        if !v.periods.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHead(title: "Lessons", trailing: v.published ? "posted by the school" : "usual week, not posted yet")
                ForEach(v.periods) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(p.start ?? "").font(.mono(14)).foregroundStyle(pal.faint).frame(width: 50, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            if p.status == "cancelled" {
                                Text((p.was.first.map { Subjects.name($0) } ?? "Lesson") + " is off").font(.geist(16, .medium)).foregroundStyle(Palette.accent)
                            } else {
                                Text(p.items.map { Subjects.name($0.subject) }.joined(separator: " / "))
                                    .font(.geist(16, .medium)).foregroundStyle(pal.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                if p.status == "changed" || p.status == "added" {
                                    Text(p.status == "added" ? "Added" : "Changed" + (p.was.isEmpty ? "" : " from " + p.was.map { Subjects.name($0) }.joined(separator: " / ")))
                                        .font(.geist(14)).foregroundStyle(Palette.accent)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 9)
                    .overlay(alignment: .bottom) { Hairline() }
                }
                ForEach(v.notes, id: \.self) { n in
                    Text(n).font(.geist(14)).foregroundStyle(pal.sub).padding(.top, 8)
                }
            }
        }
    }
}
