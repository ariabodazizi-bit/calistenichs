#if targetEnvironment(simulator)
import Foundation

/// Checks the time and goal rules. CI runs it in the simulator with -selftest YES.
@MainActor
enum SelfTest {
    static func run() -> String {
        var bad: [String] = []
        func check(_ ok: Bool, _ name: String) { if !ok { bad.append(name) } }
        let s = Store.shared, now = Date()
        s.data.program["\(Day.weekday(now))"] = [
            PlanItem(title: "Physics", category: .physics, targetMinutes: 60),
            PlanItem(title: "Math", category: .study, targetMinutes: 60),
            PlanItem(title: "Chemistry", category: .study, targetMinutes: 30),
        ]
        s.startFresh(keepPlan: true, keepAgenda: false)
        check(s.data.sessions.isEmpty && s.streak() == 0 && !s.isPlanLocked && !s.needsFreshStart, "fresh start")
        for _ in 0..<12 { s.addSession(.physics, label: "", minutes: 60) }
        check(s.minutes(.physics, on: now) == 480, "8h cap")
        s.setTotal(.physics, on: now, to: 45)
        check(s.minutes(.physics, on: now) == 45, "reduce")
        s.undoLast()
        check(s.minutes(.physics, on: now) == 480, "undo")
        s.setTotal(.physics, on: now, to: 9999)
        check(s.minutes(.physics, on: now) == 480, "set cap")
        s.setTotal(.physics, on: now, to: 0)
        check(s.minutes(.physics, on: now) == 0, "zero")
        check(AssistantBrain.instantAnswer("Add 30 min physics", store: s) != nil && s.minutes(.physics, on: now) == 30, "ten add")
        _ = AssistantBrain.instantAnswer("set physics to 1.5 hours", store: s)
        check(s.minutes(.physics, on: now) == 90, "ten set")
        check(AssistantBrain.instantAnswer("remove 2 hours of physics", store: s) != nil && s.minutes(.physics, on: now) == 0, "ten remove")
        check(AssistantBrain.instantAnswer("add 30 min physics yesterday", store: s) == nil, "ten leaves the rest to AI")
        if !Day.isRest(now) {
            let p = s.plan(for: now)
            check(s.goal(.physics, on: now) == 60 && s.goal(.study, on: now) == 90, "goal comes from plan")
            s.setGoal(p[0], to: 20, on: now)
            check(s.goal(.physics, on: now) == 20 && s.data.program["\(Day.weekday(now))"]![0].targetMinutes == 60, "today's goal only")
            s.addSession(.study, label: "Chemistry", minutes: 10)
            s.addSession(.study, label: "", minutes: 70)
            check(s.minutes(p[1], on: now) == 60 && s.minutes(p[2], on: now) == 20, "split between tasks")
        }
        // Old file with two kinds of storage and an impossible day.
        var old = AppData()
        let it = PlanItem(title: "Read", category: .study, targetMinutes: 60)
        old.program["2"] = [it]
        old.days["2026-12-20"] = DayLog(minutes: [it.id.uuidString: 900])
        old.sessions = [Session(kind: .study, label: "", date: Day.fmt.date(from: "2026-12-20")!.addingTimeInterval(3600), minutes: 420)]
        if let d = try? Store.encoder.encode(old) { try? s.importData(d) }
        check(s.minutes(.study, on: Day.fmt.date(from: "2026-12-20")!) == 480, "old data trimmed to 8h")
        return bad.isEmpty ? "SELFTEST OK" : "SELFTEST FAILED: " + bad.joined(separator: "; ")
    }
}
#endif
