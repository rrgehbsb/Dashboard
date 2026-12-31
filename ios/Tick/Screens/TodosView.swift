import SwiftUI

/// What's left today. Tap a line and its dash bends into a check.
struct TodayList: View {
    var openAll: () -> Void
    var openWeek: (String) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    static let shown = 5

    var body: some View {
        let today = IL.today
        let list = app.todos(today)
        let hw = app.lateHomework() + app.schoolItems(from: today, days: 1).filter { $0.kind == "hw" && !$0.done }
        // open ones, plus the one you just ticked (crossed out, so you can untick it)
        let open = list.filter { !$0.done || $0.id == app.lastDone }
        let room = max(2, Self.shown - min(hw.count, 2))
        let left = open.filter { !$0.done }.count - open.prefix(room).filter { !$0.done }.count + max(0, hw.count - 2)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(open.prefix(room)) { TodoRow(t: $0) }
            ForEach(hw.prefix(2)) { HomeworkRow(item: $0) }
            if let t = nextTest(today) { testRow(t) }
            if open.isEmpty && hw.isEmpty {
                Button { app.addOpen = true } label: {
                    Text(list.isEmpty ? "Nothing to do. Add something with the plus." : "All done.")
                        .face(.body).foregroundStyle(pal.faint).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                }.buttonStyle(PressRow())
            }
            if left > 0 || list.contains(where: \.done) || !app.todos(IL.add(today, 1)).isEmpty {
                Button(action: openAll) {
                    Text(left > 0 ? "\(left) more" : "See everything").face(.small, .medium).foregroundStyle(pal.faint)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(PressRow())
                .padding(.leading, 40)
            }
        }
        .padding(.horizontal, Look.side)
        .animation(Look.spring, value: open.map(\.id))
    }

    private func nextTest(_ today: String) -> AppModel.SchoolItem? { app.schoolItems(from: IL.add(today, 1), days: 7).first { $0.kind == "test" } }

    /// "Math test Thursday" (nothing to tick; it opens that day).
    private func testRow(_ t: AppModel.SchoolItem) -> some View {
        let plan = app.plan(IL.today).blocks.first { $0.kind == .study && $0.id == "study-" + t.id && $0.end > IL.nowMin }
        return Button { openWeek(t.dk) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(t.title) \(IL.whenMid(t.dk))").face(.lead, .regular).foregroundStyle(pal.dim).fixedSize(horizontal: false, vertical: true)
                if let p = plan { Text("Study \(IL.span(p.end - p.start)) today, at \(IL.hhmm(p.start))").face(.small).foregroundStyle(pal.faint) }
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, 40).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PressRow())
    }
}

/// One to-do. The whole line is the button; press and hold for more.
struct TodoRow: View {
    let t: AppModel.Todo
    @Environment(AppModel.self) private var app
    var body: some View {
        LineRow(text: t.text, side: note, done: t.done) { app.toggle(t) }
            .contextMenu {
                if t.dk == IL.today { Button("Tomorrow", systemImage: "arrow.right") { withAnimation(Look.spring) { app.move(t, to: IL.add(IL.today, 1)) } } }
                else { Button("Today", systemImage: "arrow.left") { withAnimation(Look.spring) { app.move(t, to: IL.today) } } }
                Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(Look.spring) { app.remove(t) } }
            }
    }
    private var note: String? {
        if let at = t.at { return IL.hhmm(at) }
        guard let c = t.carried else { return nil }
        let d = -IL.daysFrom(c)
        return d == 1 ? "since yesterday" : d < 7 ? "since \(IL.dayLong[IL.weekday(c)])" : "since \(IL.dayNum(c)) \(IL.monthShort[IL.month(c) - 1])"
    }
}

struct HomeworkRow: View {
    let item: AppModel.SchoolItem
    var day = true
    @Environment(AppModel.self) private var app
    var body: some View {
        LineRow(text: item.title, side: day ? (item.dk < IL.today ? "was for \(IL.whenMid(item.dk))" : "for \(IL.whenMid(item.dk))") : nil, done: item.done) { app.setHomework(item.id, done: !item.done) }
            .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { withAnimation(Look.spring) { app.removeSchoolItem(item) } } }
    }
}

/// Dash, words, a small note. Ticking draws the check, then a line through the words.
struct LineRow: View {
    let text: String
    var side: String? = nil
    let done: Bool
    let tick: () -> Void
    @Environment(\.pal) private var pal
    var body: some View {
        Button {
            if done { Buzz.tap() } else { Buzz.done() }
            withAnimation(Look.spring) { tick() }
        } label: {
            HStack(alignment: .top, spacing: 0) {
                TickMark(done: done, size: 20, weight: 2.5).frame(width: 40, height: 27, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text).face(.lead, .regular)
                        .foregroundStyle(done ? pal.faint : pal.ink)
                        .strikethrough(done, color: pal.faint)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let side, !done { Text(side).face(.small).foregroundStyle(pal.faint) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 11)
            .frame(minHeight: 52)
        }
        .buttonStyle(PressRow())
        .accessibilityLabel(text)
        .accessibilityValue(done ? "Done" : "Not done")
    }
}

/// Everything: today, tomorrow and later.
struct TodosSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pal) private var pal
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                ForEach(0..<8, id: \.self) { off in
                    let dk = IL.add(IL.today, off), list = app.todos(dk)
                    if !list.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(IL.when(dk)).face(.title)
                            ForEach(list.filter { !$0.done } + list.filter(\.done)) { TodoRow(t: $0) }
                        }
                    }
                }
            }
            .padding(.horizontal, Look.side).padding(.top, 34).padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay(alignment: .bottom) { if let u = app.undo { UndoBar(text: u.text) { app.runUndo() }.padding(.bottom, 8) } }
        .animation(Look.quick, value: app.undo?.id)
    }
}
