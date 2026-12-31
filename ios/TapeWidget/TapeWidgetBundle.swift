import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct TapeWidgetBundle: WidgetBundle {
    var body: some Widget {
        DayTapeWidget()
        RecordLockWidget()
        TapeLiveActivity()
        RecordControl()
    }
}

struct FactsEntry: TimelineEntry { let date: Date; let facts: TapeFacts? }

struct FactsProvider: TimelineProvider {
    func placeholder(in context: Context) -> FactsEntry { FactsEntry(date: Date(), facts: nil) }
    func getSnapshot(in context: Context, completion: @escaping (FactsEntry) -> Void) { completion(FactsEntry(date: Date(), facts: TapeFacts.read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FactsEntry>) -> Void) {
        let f = TapeFacts.read(), at = Date().addingTimeInterval(f?.shift ?? 0)
        // at midnight "Today" becomes "Yesterday"
        let next = IL.start(IL.add(IL.dk(at), 1)).addingTimeInterval(5 - (f?.shift ?? 0))
        completion(Timeline(entries: [FactsEntry(date: Date(), facts: f), FactsEntry(date: next, facts: f)], policy: .never))
    }
}

/// "Today in 38:06" with a play button: your last school day, in the teachers' own words.
struct DayTapeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tape.day", provider: FactsProvider()) { e in DayTapeView(e: e).containerBackground(.black, for: .widget) }
            .configurationDisplayName("Lessons")
            .description("Play your school day in the short version.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct DayTapeView: View {
    let e: FactsEntry
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if let f = e.facts, !f.dk.isEmpty {
            if family == .systemSmall { one(f) }
            else {
                HStack(alignment: .top, spacing: 20) {
                    one(f).frame(width: 142)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(f.rows.prefix(f.rows.count > 4 ? 3 : 4)) { r in
                            if r != f.rows.first { Spacer(minLength: 0) }
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(r.name).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(r.heard ? 0.46 : 1)).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 0)
                                Text("\(r.minutes) min").font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.46))
                            }
                        }
                        if f.rows.count > 4 { Spacer(minLength: 0); Text("\(f.rows.count - 3) more").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.46)) }
                        if f.rows.count < 4 { Spacer(minLength: 0) }
                    }
                    .padding(.vertical, 3)
                }
                .foregroundStyle(.white)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(first).font(.system(size: 17, weight: .semibold)).lineLimit(3).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button(intent: RecordDayIntent()) { Image(systemName: "mic.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(.black).frame(width: 48, height: 48).background(.white, in: .circle) }.buttonStyle(.plain).accessibilityLabel("Record school")
            }
            .foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
    private var first: String { e.facts.flatMap { f in f.first.map { "\(f.firstName) at \(IL.hhmm($0))" } } ?? "Nothing on tape yet" }

    private func one(_ f: TapeFacts) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title(f)).font(.system(size: 17, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            number(f).font(.system(size: 54, weight: .medium)).monospacedDigit().tracking(-2.4).lineLimit(1).minimumScaleFactor(0.5).padding(.top, -3).padding(.leading, -2)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 12) {
                Button(intent: PlayDayIntent()) {
                    Image(systemName: f.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold)).foregroundStyle(.black).offset(x: f.playing ? 0 : 1.5)
                        .frame(width: 48, height: 48).background(.white, in: .circle)
                }
                .buttonStyle(.plain).accessibilityLabel(f.playing ? "Pause" : "Play")
                Canvas { ctx, size in
                    let gap: CGFloat = 6, n = Int((size.width + 14) / gap)
                    for i in 0..<n {
                        let v = f.marks.isEmpty ? 0.4 : f.marks[min(f.marks.count - 1, i * f.marks.count / max(1, n))], h = max(4, CGFloat(v) * size.height)
                        ctx.fill(Path(roundedRect: CGRect(x: CGFloat(i) * gap, y: size.height - h, width: 2.5, height: h), cornerRadius: 1.25), with: .color(.white.opacity(0.9)))
                    }
                }
                .frame(height: 40).padding(.trailing, family == .systemSmall ? -16 : 0)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    @ViewBuilder private func number(_ f: TapeFacts) -> some View {
        if let e = f.ends, e > Date() { Text(timerInterval: Date()...e, countsDown: true) }
        else { Text(IL.clock(f.lesson == nil ? f.seconds : f.left)) }
    }
    private func title(_ f: TapeFacts) -> String {
        if let l = f.lesson { return l }
        let today = IL.dk(e.date.addingTimeInterval(f.shift)), d = IL.daysFrom(f.dk, to: today)
        return (d == 0 ? "Today" : d == -1 ? "Yesterday" : d > -7 ? IL.dayLong[IL.weekday(f.dk)] : IL.shortDate(f.dk)) + " in"
    }
}

/// The round one on the lock screen: tap it and school is being taped.
struct RecordLockWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "tape.record", provider: FactsProvider()) { _ in
            Button(intent: RecordDayIntent()) {
                ZStack { AccessoryWidgetBackground(); Image(systemName: "mic.fill").font(.system(size: 24, weight: .semibold)) }
            }
            .buttonStyle(.plain).widgetAccentable().accessibilityLabel("Record school")
            .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Record school")
        .description("Tapes today’s lessons by your timetable.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "tape.record.control") {
            ControlWidgetButton(action: RecordDayIntent()) { Label("Record school", systemImage: "mic.fill") }
        }
        .displayName("Record school")
        .description("Tapes today’s lessons by your timetable.")
    }
}

struct TapeLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TapeAttributes.self) { c in
            LockTapeView(s: c.state).activityBackgroundTint(.black).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let v = LockTapeView(s: c.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(v.lead).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.62)).lineLimit(1).fixedSize()
                        v.number.font(.system(size: 44, weight: .medium)).monospacedDigit().tracking(-1.8).lineLimit(1)
                    }
                    .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) { v.button.padding(.top, 6) }
                DynamicIslandExpandedRegion(.bottom) { if let to = c.state.to { TapeBar(from: c.state.mode == .waiting ? Date() : c.state.from, to: to).padding(.horizontal, 6).padding(.top, 6) } }
            } compactLeading: {
                Image(systemName: c.state.mode == .paused ? "pause.fill" : c.state.mode == .on ? "waveform" : "mic.fill").font(.system(size: 14, weight: .semibold))
            } compactTrailing: {
                v.number.font(.system(size: 15, weight: .semibold)).monospacedDigit().frame(width: 46).multilineTextAlignment(.trailing)
            } minimal: { Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)) }
            .keylineTint(.orange)
        }
    }
}
