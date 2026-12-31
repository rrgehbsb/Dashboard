import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TickWidgetBundle: WidgetBundle {
    var body: some Widget {
        NowWidget()
        TodayWidget()
        TodoWidget()
        TripLiveActivity()
        AddControl()
    }
}

// MARK: Home Screen

/// The sentence and the ruler. Small, wide, and on the lock screen.
struct NowWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tick.now", provider: SnapProvider()) { e in NowView(e: e).containerBackground(.black, for: .widget) }
            .configurationDisplayName("Now")
            .description("What’s next, counting down.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}

struct NowView: View {
    let e: Moment24
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryInline: Text(inline)
        case .accessoryCircular: LockDial(e: e)
        case .accessoryRectangular: LockLines(e: e)
        default:
            if e.snap == nil { Empty() }
            else if family == .systemSmall {
                VStack(alignment: .leading, spacing: 0) {
                    Text(e.say?.lead ?? "").font(.system(size: 17, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    BigNumber(e: e, size: 54).padding(.top, -3)
                    Spacer(minLength: 0)
                    AheadRuler(e: e, gap: 5, names: false).frame(height: 57)
                }
                .foregroundStyle(.white)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(e.say?.lead ?? "").font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            BigNumber(e: e, size: 54).padding(.top, -3)
                        }
                        .layoutPriority(1)
                        Spacer(minLength: 0)
                        Text((e.say?.line ?? "").replacingOccurrences(of: ". ", with: ".\n")).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.62)).multilineTextAlignment(.leading).lineSpacing(1.5)
                            .minimumScaleFactor(0.8).frame(width: 136, alignment: .leading).padding(.top, 3)
                    }
                    Spacer(minLength: 0)
                    AheadRuler(e: e, gap: 5).frame(height: 70)
                }
                .foregroundStyle(.white)
            }
        }
    }
    private var inline: String {
        guard let s = e.say else { return "Tick" }
        if let t = s.target { return s.lead.hasSuffix(" in") ? "\(s.lead.dropLast(3)) at \(IL.hhmm(Int(t / 60)))" : "\(s.lead) \(IL.hhmm(Int(t / 60)))" }
        return "\(s.lead) \(s.clock.map(IL.hhmm) ?? "")"
    }
}

/// The whole Today page: the sentence, the ruler, the list you can tick right there.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tick.today", provider: SnapProvider()) { e in
            Group {
                if let snap = e.snap {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(e.say?.lead ?? "").font(.system(size: 20, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        BigNumber(e: e, size: 84).padding(.top, -8)
                        Text(e.say?.line ?? "").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8).padding(.top, -4)
                        AheadRuler(e: e, gap: 5).frame(height: 76).padding(.top, 8)
                        Spacer(minLength: 12)
                        TodoLines(snap: snap, rows: 4)
                    }
                    .foregroundStyle(.white)
                } else { Empty() }
            }
            .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("What’s next, your day, and your list to tick.")
        .supportedFamilies([.systemLarge])
    }
}

/// Just the list.
struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tick.todo", provider: SnapProvider()) { e in
            TodoView(e: e).containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("To do")
        .description("Tick things off right here.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
struct TodoView: View {
    let e: Moment24
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if let snap = e.snap {
            VStack(alignment: .leading, spacing: 0) {
                if family == .systemSmall { TodoLines(snap: snap, rows: 3, size: 15, gap: 9, lines: 2) }
                else { TodoLines(snap: snap, rows: 4, gap: 15) }
                Spacer(minLength: 0)
            }
            .padding(.top, 2)
            .overlay(alignment: .bottomTrailing) {
                if family == .systemMedium {
                    Button(intent: AddIntent()) { Image(systemName: "plus").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36).background(.white.opacity(0.14), in: .circle) }.buttonStyle(.plain).foregroundStyle(.white)
                        .accessibilityLabel("Add")
                }
            }
        } else { Empty() }
    }
}

// MARK: lock screen

/// Minutes left as marks around a circle, like a watch bezel.
struct LockDial: View {
    let e: Moment24
    var body: some View {
        ZStack {
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2), r = min(size.width, size.height) / 2 - 1
                let left = e.say?.target.map { max(0, ($0 - IL.seconds(e.at)) / 60) } ?? 60
                for i in 0..<30 {
                    let a = Double(i) / 30 * 2 * .pi - .pi / 2, on = Double(i) < left / 2
                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(a) * (r - (i % 5 == 0 ? 7 : 5)), y: c.y + sin(a) * (r - (i % 5 == 0 ? 7 : 5))))
                    p.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                    ctx.stroke(p, with: .color(.white.opacity(on ? 1 : 0.3)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                }
            }
            VStack(spacing: 0) {
                if let s = e.say {
                    if let i = sign(s.lead) { Image(systemName: i).font(.system(size: 11, weight: .semibold)).frame(height: 13) }
                    Text(clock(s)).font(.system(size: 15, weight: .semibold)).monospacedDigit().tracking(-0.5).lineLimit(1).fixedSize()
                }
            }
        }
        .widgetAccentable()
        .accessibilityElement().accessibilityLabel(e.say.map { "\($0.lead) \(clock($0))" } ?? "Tick")
    }
    /// 6:39, without the zero: there's little room inside the ring.
    private func clock(_ s: TickSnap.Say) -> String {
        let t = IL.hhmm(s.target.map { Int($0 / 60) } ?? s.clock ?? 0)
        return t.hasPrefix("0") ? String(t.dropFirst()) : t
    }
    private func sign(_ lead: String) -> String? {
        if lead.contains("eave") { return "figure.walk" }
        if lead.hasPrefix("Bus") { return "bus.fill" }
        if lead.contains("rain") { return "tram.fill" }
        if lead.contains("leep") { return "moon.fill" }
        if lead.contains("chool") || lead.hasPrefix("Out") { return "graduationcap.fill" }
        return nil
    }
}

struct LockLines: View {
    let e: Moment24
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(e.say?.lead ?? "Open Tick").font(.system(size: 16, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                BigNumber(e: e, size: 20).padding(.leading, 2)
            }
            // as many whole sentences as fit, never a cut one
            ViewThatFits(in: .horizontal) {
                ForEach(whole(e.say?.line ?? ""), id: \.self) { Text($0).lineLimit(1).fixedSize() }
                Color.clear.frame(height: 1)
            }
            .font(.system(size: 13, weight: .medium)).opacity(0.75)
            Spacer(minLength: 2)
            AheadRuler(e: e, gap: 4, names: false, hours: false, tall: 16).frame(height: 22)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetAccentable()
    }
    private func whole(_ line: String) -> [String] {
        let parts = line.components(separatedBy: ". ").map { $0.hasSuffix(".") ? $0 : $0 + "." }
        guard line.count > 1 else { return [] }
        return (1...parts.count).reversed().map { parts.prefix($0).joined(separator: " ") }
    }
}

// MARK: Control Center

struct AddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "tick.add") {
            ControlWidgetButton(action: AddIntent()) { Label("Add to Tick", systemImage: "plus") }
        }
        .displayName("Add to Tick")
        .description("Opens the add box.")
    }
}
