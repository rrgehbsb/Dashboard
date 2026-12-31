import AVFoundation
import SwiftUI
import UserNotifications

/// The first open: your class (if Tick didn't already ask) and the microphone.
struct TapeSetup: View {
    let done: () -> Void
    @Environment(TapeModel.self) private var app
    @Environment(\.pal) private var pal
    enum Step: Int { case cls, groups, mic }
    @State private var step: Step?
    @State private var waiting = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            pal.bg.ignoresSafeArea()
            ScrollView {
                if let step {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(title(step)).face(.title).padding(.top, 46).fixedSize(horizontal: false, vertical: true)
                        Text(note(step)).face(.body).foregroundStyle(pal.dim).lineSpacing(2).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
                        Group {
                            switch step {
                            case .cls:
                                ClassGrid(app: app) { wait($0) }.allowsHitTesting(!waiting)
                                if waiting { ProgressView().tint(pal.dim).frame(minHeight: 56) } else { Button("I’m not at this school") { go(.mic) }.face(.body).foregroundStyle(pal.faint).frame(minHeight: 56) }
                            case .groups: GroupTicks(app: app)
                            case .mic:
                                Demo().frame(height: 150).padding(.horizontal, -Look.side).padding(.top, 6)
                                Button("Use the microphone") { allow() }.buttonStyle(MainButton()).padding(.top, 26)
                                Button("Not now", action: done).face(.body).foregroundStyle(pal.dim).frame(maxWidth: .infinity, minHeight: 56)
                            }
                        }
                        .padding(.top, 22)
                    }
                    .padding(.horizontal, Look.side).padding(.bottom, 40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(step).transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                }
            }
            .safeAreaBar(edge: .bottom) {
                if step == .groups {
                    Button(app.schoolSettings.mine.isEmpty ? "None of these" : "Next") { go(.mic) }.buttonStyle(MainButton()).padding(.horizontal, Look.side).padding(.vertical, 8)
                }
            }
        }
        .foregroundStyle(pal.ink)
        .task {
            step = app.schoolSettings.cls == nil ? .cls : .mic
            if app.demo, UserDefaults.standard.string(forKey: "setupStep") == "mic" { step = .mic }
            await app.school.loadClasses()
        }
    }
    private func title(_ s: Step) -> String { switch s { case .cls: "Which class?"; case .groups: "Which groups?"; case .mic: "It writes down what your teacher says" } }
    private func note(_ s: Step) -> String {
        switch s {
        case .cls: "Every tape gets its name from the school’s timetable, so you never file anything."
        case .groups: "Some lessons split. Tick yours, so each tape gets the right name."
        case .mic: "Put the phone on your table and forget about it. The sound never leaves this phone. Only tape lessons where the teacher said yes."
        }
    }
    private func go(_ s: Step) { withAnimation(Look.spring) { step = s } }
    private func wait(_ id: String) {
        waiting = true
        Task {
            for _ in 0..<60 {
                if app.school.cls == id, app.school.fetchedAt != nil || app.school.failed { break }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            go(app.school.groupSubjects.isEmpty ? .mic : .groups)
            waiting = false
        }
    }
    private func allow() {
        Buzz.firm()
        Task {
            _ = await Rec.allowed()
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            done()
        }
    }

    /// The marks move the way they do when someone talks.
    private struct Demo: View {
        @Environment(\.pal) private var pal
        var body: some View {
            TimelineView(.animation) { t in
                let s = t.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let hx = size.width * 0.66, base = size.height - 30
                    var i = Int(s * 4)
                    while true {
                        let x = hx - CGFloat(s * 4 - Double(i)) * 6
                        if x < -4 { break }
                        let d = Double(i), v = abs(sin(d * 0.31) * sin(d * 0.113 + 1)) * 0.8 + abs(sin(d * 1.7)) * 0.2, h = max(5, CGFloat(sin(d * 0.045) > -0.72 ? v : 0.05) * 78)
                        ctx.fill(Path(roundedRect: CGRect(x: x - 1.5, y: base - h, width: 3, height: h), cornerRadius: 1.5), with: .color(pal.ink.opacity(0.4 + 0.55 * Double(x / hx))))
                        i -= 1
                    }
                    var x = hx + 6 - CGFloat((s * 24).truncatingRemainder(dividingBy: 6))
                    while x < size.width { ctx.fill(Path(roundedRect: CGRect(x: x - 1.5, y: base - 5, width: 3, height: 5), cornerRadius: 1.5), with: .color(pal.ink.opacity(0.24))); x += 6 }
                    ctx.fill(Path(roundedRect: CGRect(x: hx - 1.5, y: base - 84, width: 3, height: 92), cornerRadius: 1.5), with: .color(Palette.now))
                }
            }
            .accessibilityHidden(true)
        }
    }
}
