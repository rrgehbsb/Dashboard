import SwiftUI

/// An app that knows your class (Tick and Tape ask the same two questions, once for both).
@MainActor protocol KnowsSchool: AnyObject, Observable {
    var school: School { get }
    var schoolSettings: School.Settings { get }
    func setSchoolSettings(_ s: School.Settings)
}
extension KnowsSchool {
    func picked(_ g: String) -> Bool { schoolSettings.mine.contains { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } }
    var classText: String { schoolSettings.cls.map { id in "\u{2068}" + (school.classes.first { $0.id == id }?.name ?? id) + "\u{2069}" } ?? "Pick yours" }
    var groupsText: String {
        let g = school.groupSubjects.filter { picked($0) }.map(Subjects.name)
        return g.isEmpty ? "Pick yours" : g.joined(separator: ", ")
    }
}

/// Every class of the school, one row per grade.
struct ClassGrid: View {
    let app: any KnowsSchool
    var picked: (String) -> Void
    @Environment(\.pal) private var pal
    private var grades: [[(id: String, name: String)]] {
        var out: [(g: String, l: [(id: String, name: String)])] = []
        for c in app.school.classes {
            let g = String(c.id.prefix { $0 != "-" })
            if out.last?.g == g { out[out.count - 1].l.append(c) } else { out.append((g, [c])) }
        }
        return out.map(\.l)
    }
    var body: some View {
        let rows = grades, wide = max(4, rows.map(\.count).max() ?? 4)
        if rows.isEmpty { ProgressView().tint(pal.dim).frame(maxWidth: .infinity, minHeight: 200) }
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(rows, id: \.first!.id) { row in
                GridRow {
                    ForEach(row, id: \.id) { c in one(c) }
                    ForEach(row.count..<max(row.count, wide), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity).frame(height: 1).gridCellUnsizedAxes(.vertical) }
                }
            }
        }
    }
    private func one(_ c: (id: String, name: String)) -> some View {
        let on = c.id == app.schoolSettings.cls
        return Button {
            Buzz.tap()
            var s = app.schoolSettings
            if s.cls != c.id { s.cls = c.id; s.mine = []; app.setSchoolSettings(s) }
            picked(c.id)
        } label: {
            Text("\u{2068}\(c.name)\u{2069}").face(.lead, on ? .semibold : .regular).foregroundStyle(on || app.schoolSettings.cls == nil ? pal.ink : pal.dim)
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(PressRow())
    }
}

struct GroupTicks: View {
    let app: any KnowsSchool
    var body: some View {
        ForEach(app.school.groupSubjects, id: \.self) { g in
            SwitchLine(label: Subjects.name(g), on: app.picked(g)) { v in
                var n = app.schoolSettings
                if v { n.mine.append(g) } else { n.mine.removeAll { School.norm($0.split(separator: "|").first.map(String.init) ?? $0) == g } }
                app.setSchoolSettings(n)
            }
        }
    }
}

/// A page inside a sheet: a round back button, a title, a line of help.
struct PickerPage<C: View>: View {
    let title: String
    var note: String? = nil
    @ViewBuilder var content: C
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                BackButton()
                Text(title).face(.title).padding(.top, 22).fixedSize(horizontal: false, vertical: true)
                if let note { Text(note).face(.body).foregroundStyle(pal.dim).padding(.top, 6).fixedSize(horizontal: false, vertical: true) }
                content.padding(.top, 18)
            }
            .padding(.horizontal, Look.side).padding(.top, 26).padding(.bottom, 60)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(pal == .dark ? Color(white: 0.055) : pal.bg)
    }
}

struct BackButton: View {
    @Environment(\.pal) private var pal
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button { dismiss() } label: { Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold)).foregroundStyle(pal.ink).frame(width: 44, height: 44) }
            .glassEffect(.regular.interactive(), in: .circle).padding(.leading, -4).accessibilityLabel("Back")
    }
}

struct ClassPage: View {
    let app: any KnowsSchool
    @Environment(\.dismiss) private var dismiss
    var body: some View { PickerPage(title: "Class") { ClassGrid(app: app) { _ in dismiss() } } }
}
struct GroupsPage: View {
    let app: any KnowsSchool
    var note = "Some lessons split. Tick yours, so your day starts and ends right."
    var body: some View { PickerPage(title: "Groups", note: note) { GroupTicks(app: app) } }
}
