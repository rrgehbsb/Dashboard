import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TankWidgetBundle: WidgetBundle {
    var body: some Widget {
        FuelWidget()
        GymWidget()
        FuelLockWidget()
        TankLiveActivity()
        EatControl()
    }
}

struct TankEntry: TimelineEntry { let date: Date; let facts: TankFacts? }

struct TankProvider: TimelineProvider {
    func placeholder(in context: Context) -> TankEntry { TankEntry(date: Date(), facts: nil) }
    func getSnapshot(in context: Context, completion: @escaping (TankEntry) -> Void) { completion(TankEntry(date: Date(), facts: now())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TankEntry>) -> Void) {
        guard let f = TankFacts.read() else { completion(Timeline(entries: [TankEntry(date: Date(), facts: nil)], policy: .never)); return }
        // at midnight the tank is empty again
        let tomorrow = IL.add(IL.dk(Date().addingTimeInterval(f.shift)), 1)
        completion(Timeline(entries: [TankEntry(date: Date(), facts: now()), TankEntry(date: IL.start(tomorrow).addingTimeInterval(5 - f.shift), facts: f.on(tomorrow))], policy: .never))
    }
    private func now() -> TankFacts? { TankFacts.read().map { $0.on(IL.dk(Date().addingTimeInterval($0.shift))) } }
}

/// The gauge drawn small: what's left of the tank is to the right of the hand.
private struct SmallGauge: View {
    let f: TankFacts
    var tall: CGFloat = 34
    var body: some View {
        Canvas { ctx, size in
            let goal = Double(f.goalKcal ?? 2500), gap: CGFloat = 6, unit = goal / Double(max(8, (size.width - 6) / gap)) // one mark
            func bar(_ x: CGFloat, _ h: CGFloat, _ o: Double, _ w: CGFloat = 2, _ c: Color = .white) {
                ctx.fill(Path(roundedRect: CGRect(x: x - w / 2, y: size.height - h, width: w, height: h), cornerRadius: w / 2), with: .color(c.opacity(o)))
            }
            let done = f.goalKcal != nil && f.left == nil
            var u = 0.0, i = 0
            while u <= goal + unit * 0.5 {
                let x = 2 + CGFloat(u / unit) * gap, past = Double(f.kcal) > u + unit * 0.4
                bar(x, tall * (i % 5 == 0 ? 0.62 : 0.34), past && !done ? 0.24 : 0.9)
                u += unit; i += 1
            }
            if !done { bar(2 + CGFloat(min(goal, Double(f.kcal)) / unit) * gap, tall, 1, 3, .orange) }
        }
    }
}

/// "Still to eat 1,240". Tap it and say what you ate; the big one also has your usual food to tick.
struct FuelWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tank.fuel", provider: TankProvider()) { e in FuelView(e: e).containerBackground(.black, for: .widget).widgetURL(URL(string: "tank://eat")) }
            .configurationDisplayName("Food")
            .description("What’s still to eat today.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
private struct FuelView: View {
    let e: TankEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let f = e.facts ?? TankFacts()
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                Text(f.goalKcal == nil ? "Eaten today" : f.left == nil ? "The tank is full" : "Still to eat").font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                Text((f.left ?? f.kcal).formatted()).font(.system(size: 54, weight: .medium)).monospacedDigit().tracking(-2.4).lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText()).padding(.top, -3).padding(.leading, -2)
                Text(protein(f)).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                SmallGauge(f: f).frame(height: 34).padding(.trailing, family == .systemSmall ? -6 : 0)
            }
            .frame(maxWidth: family == .systemSmall ? .infinity : 142, alignment: .leading)
            if family == .systemMedium {
                VStack(alignment: .leading, spacing: 0) {
                    if f.quick.isEmpty { Text("Your usual food shows up here, to tick.").font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.46)); Spacer(minLength: 0) }
                    ForEach(f.quick) { q in
                        Button(intent: EatAgainIntent(q.id)) {
                            HStack(spacing: 10) {
                                Capsule().fill(.white).frame(width: 12, height: 2.4)
                                Text(q.name).font(.system(size: 15, weight: .medium)).lineLimit(2).minimumScaleFactor(0.85).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .frame(maxHeight: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Had \(q.name)")
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func protein(_ f: TankFacts) -> String {
        if let g = f.goalProtein, f.goalKcal != nil { return g > f.protein ? "and \(g - f.protein) g protein" : "Protein is done" }
        return "\(f.protein) g protein"
    }
}

/// The next workout: which lift comes first, and what goes on the bar.
struct GymWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tank.gym", provider: TankProvider()) { e in GymSmall(e: e).containerBackground(.black, for: .widget).widgetURL(URL(string: "tank://gym")) }
            .configurationDisplayName("Gym")
            .description("Your next workout.")
            .supportedFamilies([.systemSmall])
    }
}
private struct GymSmall: View {
    let e: TankEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let f = e.facts, f.gym {
                let today = IL.dk(e.date.addingTimeInterval(f.shift))
                if f.trained == today {
                    Text(f.workout).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Text("Done").font(.system(size: 46, weight: .medium)).tracking(-2).padding(.leading, -2)
                    Spacer(minLength: 0)
                    TickMarkStill().frame(width: 40, height: 40)
                } else {
                    Text(f.lift).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(f.big).font(.system(size: 54, weight: .medium)).monospacedDigit().tracking(-2.4)
                        Text(f.unit).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.46))
                    }
                    .lineLimit(1).minimumScaleFactor(0.5).padding(.top, -3).padding(.leading, -2)
                    Text(f.todo).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                    Spacer(minLength: 4)
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(f.then.prefix(2), id: \.self) { Text($0).lineLimit(1).minimumScaleFactor(0.8) }
                    }
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.46))
                }
            } else {
                Text("Pick your workouts in Tank").font(.system(size: 17, weight: .semibold))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
private struct TickMarkStill: View {
    var body: some View { TickShape(t: 1).stroke(.white, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)) }
}

/// The round one on the lock screen: how full you are. Tap it to add food.
struct FuelLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tank.lock", provider: TankProvider()) { e in
            let f = e.facts ?? TankFacts(), goal = Double(f.goalKcal ?? 2500)
            SwiftUI.Gauge(value: min(goal, Double(f.kcal)), in: 0...goal) { Image(systemName: "fork.knife") } currentValueLabel: {
                Text((f.left ?? f.kcal).formatted()).monospacedDigit()
            }
            .gaugeStyle(.accessoryCircular).widgetAccentable()
            .containerBackground(.clear, for: .widget).widgetURL(URL(string: "tank://eat"))
            .accessibilityLabel(f.left == nil ? "\(f.kcal) calories eaten" : "\(f.left!) calories still to eat")
        }
        .configurationDisplayName("Food")
        .description("What’s still to eat. Tap to add food.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct EatControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "tank.eat") { ControlWidgetButton(action: OpenEatIntent()) { Label("Add food", systemImage: "fork.knife") } }
            .displayName("Add food")
            .description("Opens Tank, ready to type what you ate.")
    }
}

struct TankLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TankAttributes.self) { c in
            LockTankView(s: c.state, over: c.isStale).activityBackgroundTint(.black).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let v = LockTankView(s: c.state, over: c.isStale), resting = c.state.mode == .rest && !c.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(v.lead).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).fixedSize()
                        v.number(44)
                    }
                    .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) { v.tick.padding(.top, 10) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        if resting, let a = c.state.from, let b = c.state.until { RestBar(from: a, until: b) }
                        Text(resting ? "\(c.state.big) \(c.state.unit)\(c.state.todo.isEmpty ? "" : ", \(c.state.todo)")" : [c.state.todo, c.state.count].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "dumbbell.fill").font(.system(size: 13, weight: .semibold))
            } compactTrailing: {
                Group {
                    if resting, let b = c.state.until { Text(timerInterval: min(Date(), b)...b, countsDown: true).frame(width: 40) }
                    else { Text(c.state.mode == .done ? "Done" : "\(c.state.big)") }
                }
                .font(.system(size: 15, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing)
            } minimal: { Image(systemName: "dumbbell.fill").font(.system(size: 12, weight: .semibold)) }
            .keylineTint(.orange)
        }
    }
}
