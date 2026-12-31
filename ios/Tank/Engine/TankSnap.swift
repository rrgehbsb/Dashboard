import Foundation
import WidgetKit

/// Leaves what the widgets show in the shared folder, whenever something changed.
@MainActor
enum TankSnap {
    private static var last: TankFacts?
    private static var waiting: Task<Void, Never>?
    static func soon(_ m: TankModel) {
        waiting?.cancel()
        waiting = Task { try? await Task.sleep(nanoseconds: 600_000_000); if !Task.isCancelled { write(m) } }
    }
    static func write(_ m: TankModel) {
        guard m.signedIn || m.demo else { return }
        var f = TankFacts()
        let t = IL.today, e = m.eaten(t), g = m.goal
        f.dk = t; f.kcal = Int(e.kcal.rounded()); f.protein = Int(e.protein.rounded())
        f.goalKcal = g.kcal; f.goalProtein = g.protein
        f.quick = m.usual(3).map { .init(id: $0.id, name: $0.name, kcal: Int($0.kcal ?? 0)) }
        f.food = m.shows.food; f.gym = m.shows.gym && !m.workouts.isEmpty
        if let w = m.workout {
            f.workout = w.name
            if let n = m.next {
                f.lift = n.lift.name; f.big = n.w.map(Gym.num) ?? String(n.r)
                f.unit = n.lift.body ? "reps" : n.lift.gear == .hands ? "\(n.lift.unit) each" : n.lift.unit
                f.todo = n.lift.body ? "\(n.lift.sets) sets" : "\(n.r) reps"
                f.then = w.lifts.filter { $0.id != n.lift.id && !m.finished($0) }.map(\.name)
            } else { f.trained = t }
        }
        f.shift = IL.shift
        guard f != last else { return }
        last = f
        Box.write(f, TankFacts.file)
        WidgetCenter.shared.reloadAllTimelines()
    }
    static func clear() { last = nil; Box.remove(TankFacts.file); WidgetCenter.shared.reloadAllTimelines() }
}
