import SwiftUI
import UserNotifications

enum Category: String, Codable, CaseIterable, Identifiable {
    case sport, study, claude, language, physics, other
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sport: "Sport"
        case .study: "Study"
        case .claude: "Claude"
        case .language: "Language"
        case .physics: "Physics"
        case .other: "Other"
        }
    }
    var icon: String {
        switch self {
        case .sport: "figure.strengthtraining.traditional"
        case .study: "book.fill"
        case .claude: "sparkles"
        case .language: "character.bubble.fill"
        case .physics: "atom"
        case .other: "star.fill"
        }
    }
    var color: Color {
        switch self {
        case .sport: Color(hex: 0xE8A55C)
        case .study: Color(hex: 0xF0607A)
        case .claude: Color(hex: 0xDE8A62)
        case .language: Color(hex: 0x93BF9B)
        case .physics: Color(hex: 0x9AAEF2)
        case .other: Color(hex: 0xB9AAA2)
        }
    }
}

struct PlanItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var category: Category
    var targetMinutes: Int   // 0 = sadece tik
}

struct DayLog: Codable {
    var minutes: [String: Int] = [:]   // legacy (moved into sessions)
    var checked: [String] = []         // ticked plan item ids
    var rating: Int?
    var note: String = ""
    var goals: [String: Int]?          // that day's goal changes: plan item id -> minutes
    var plan: [PlanItem]?              // the plan as it was, saved once the day is over
}

struct Session: Codable, Identifiable {
    var id = UUID()
    var kind: Category        
    var label: String         // topic, or the plan task title
    var date: Date
    var minutes: Int
}

struct RunningTimer: Codable {
    var kind: Category
    var label: String
    var start: Date
}

struct AppData: Codable {
    var program: [String: [PlanItem]] = [:]   // "1"(Pazar)..."7"(Cumartesi)
    var days: [String: DayLog] = [:]          // "yyyy-MM-dd"
    var weekRatings: [String: Int] = [:]      // hafta başı (Cumartesi) anahtarı
    var weekNotes: [String: String] = [:]
    var sessions: [Session] = []
    var timer: RunningTimer?
    var languageGoal: Int = 30
    var physicsGoal: Int = 30
    var studyGoal: Int?
    var banStart: Date?
    var agenda: [AgendaItem]?
    var startDate: Date?                      // nothing before this day counts
    var version: Int?
}

enum Day {
    static let friday = 6
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 1 // Sunday
        c.locale = Locale(identifier: "en_US")
        return c
    }()
    static let fmt: DateFormatter = {
        let f = DateFormatter(); f.calendar = cal; f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func key(_ d: Date) -> String { fmt.string(from: d) }
    static func weekday(_ d: Date) -> Int { cal.component(.weekday, from: d) }
    /// Friday + Saturday are off. Sunday–Thursday are required.
    static func isRest(_ d: Date) -> Bool { weekday(d) == 6 || weekday(d) == 7 }
    static func weekStart(_ d: Date) -> Date {
        let day = cal.startOfDay(for: d)
        let back = weekday(day) - 1 // days since Sunday
        return cal.date(byAdding: .day, value: -back, to: day)!
    }
    static func weekDays(_ d: Date) -> [Date] {
        let s = weekStart(d)
        return (0..<7).map { cal.date(byAdding: .day, value: $0, to: s)! }
    }
    static let order = [1, 2, 3, 4, 5]
    static func name(_ wd: Int) -> String {
        ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][wd]
    }
    static func pretty(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f.string(from: d)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

struct Undo: Equatable {
    let id = UUID()
    let text: String
    let sessions: [Session]
    let timer: RunningTimer?
    static func == (a: Undo, b: Undo) -> Bool { a.id == b.id }
}

@MainActor
final class Store: ObservableObject {
    /// One store for the app, Siri and Shortcuts, so they never overwrite each other.
    static let shared = Store()

    @Published var data = AppData() { didSet { reindex(); scheduleSave() } }
    @Published var undo: Undo?

    static let currentVersion = 4
    static let maxDaily = 480 // 8 hours per subject per day

    private let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("rutin.json")
    private var byDay: [String: [Session]] = [:]
    private var keyCache: [UUID: (Date, String)] = [:]
    private var saveTask: Task<Void, Never>?
    private var isDemo = false

    init() {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "demo") {
            isDemo = true
            data = Self.demo()
            reindex()
            return
        }
        #endif
        if let d = try? Data(contentsOf: url) {
            if let v = try? Self.decoder.decode(AppData.self, from: d) {
                data = Self.migrated(v)
            } else {
                // Never lose a file we can't read.
                try? d.write(to: url.deletingLastPathComponent().appendingPathComponent("unreadable-\(Day.key(Date())).json"))
                data = Self.sample()
            }
        } else {
            data = Self.sample()
        }
        reindex()
        snapshotPastPlans()
        flush()
    }

    /// The update asks once how to start over.
    var needsFreshStart: Bool { (data.version ?? 0) < Self.currentVersion }

    // MARK: Loading and saving

    private static func migrated(_ old: AppData) -> AppData {
        var a = old
        // Minutes used to live in two places. Now everything is a session.
        let items = Dictionary(a.program.values.flatMap { $0 }.map { ($0.id.uuidString, $0) }, uniquingKeysWith: { x, _ in x })
        for (key, log) in a.days {
            guard !log.minutes.isEmpty, let day = Day.fmt.date(from: key) else { continue }
            var l = log
            for (id, m) in log.minutes {
                guard let it = items[id] else { continue }
                if m > 0 { a.sessions.append(Session(kind: it.category, label: it.title, date: day.addingTimeInterval(12 * 3600), minutes: m)) }
                l.minutes[id] = nil
            }
            a.days[key] = l
        }
        // Trim impossible days down to the cap, newest first.
        for (_, group) in Dictionary(grouping: a.sessions, by: { "\(Day.key($0.date))\($0.kind.rawValue)" }) {
            var over = group.reduce(0) { $0 + $1.minutes } - maxDaily
            for s in group.sorted(by: { $0.date > $1.date }) where over > 0 {
                guard let i = a.sessions.firstIndex(where: { $0.id == s.id }) else { continue }
                let cut = min(over, a.sessions[i].minutes)
                a.sessions[i].minutes -= cut
                over -= cut
            }
        }
        a.sessions.removeAll { $0.minutes <= 0 }
        return a
    }

    private func reindex() {
        var out: [String: [Session]] = [:]
        for s in data.sessions {
            let k: String
            if let c = keyCache[s.id], c.0 == s.date { k = c.1 } else { k = Day.key(s.date); keyCache[s.id] = (s.date, k) }
            out[k, default: []].append(s)
        }
        byDay = out
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            if !Task.isCancelled { self?.flush() }
        }
    }

    func flush() {
        saveTask?.cancel()
        if isDemo { return }
        try? Self.encoder.encode(data).write(to: url, options: .atomic)
    }

    func exportData() -> Data { (try? Self.encoder.encode(data)) ?? Data() }

    func importData(_ d: Data) throws {
        var v = Self.migrated(try Self.decoder.decode(AppData.self, from: d))
        v.version = Self.currentVersion
        data = v
        flush()
    }

    /// Clears the history so the app starts today. The old data stays in the Files app.
    func startFresh(keepPlan: Bool, keepAgenda: Bool) {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"
        if !isDemo { try? exportData().write(to: url.deletingLastPathComponent().appendingPathComponent("before-reset-\(f.string(from: Date())).json")) }
        var a = keepPlan ? data : Self.sample()
        a.agenda = keepAgenda ? data.agenda : nil
        a.days = [:]; a.weekRatings = [:]; a.weekNotes = [:]; a.sessions = []; a.timer = nil; a.banStart = nil
        a.startDate = Day.cal.startOfDay(for: Date())
        a.version = Self.currentVersion
        Self.cancelTimerAlerts()
        undo = nil
        data = a
        flush()
    }

    func keepHistory() {
        data.version = Self.currentVersion
        flush()
    }

    static func sample() -> AppData {
        var a = AppData()
        for wd in Day.order {
            a.program[String(wd)] = [
                PlanItem(title: "Workout", category: .sport, targetMinutes: 45),
                PlanItem(title: "Study session", category: .study, targetMinutes: 120),
                PlanItem(title: "Language lesson", category: .language, targetMinutes: 30),
                PlanItem(title: "Physics", category: .physics, targetMinutes: 60),
                PlanItem(title: "Build with Claude", category: .claude, targetMinutes: 30),
            ]
        }
        a.startDate = Day.cal.startOfDay(for: Date())
        a.version = currentVersion
        return a
    }

    // MARK: Plan

    /// The weekly plan opens every Sunday. It is also open on the day you start over.
    var isPlanLocked: Bool { !(Day.weekday(Date()) == 1 || isStartDay) }
    var isStartDay: Bool { data.startDate.map { Day.cal.isDateInToday($0) } ?? false }

    func isBeforeStart(_ d: Date) -> Bool { data.startDate.map { d < Day.cal.startOfDay(for: $0) } ?? false }

    /// The tasks for a day, with that day's goal changes applied.
    func plan(for d: Date) -> [PlanItem] {
        if Day.isRest(d) || isBeforeStart(d) { return [] }
        let l = log(d)
        let isPast = d < Day.cal.startOfDay(for: Date())
        var items = (isPast ? l.plan : nil) ?? data.program[String(Day.weekday(d))] ?? []
        if let g = l.goals {
            for i in items.indices { if let m = g[items[i].id.uuidString] { items[i].targetMinutes = m } }
        }
        return items
    }

    /// Finished days keep the plan they had, so editing the plan never rewrites the past.
    func snapshotPastPlans() {
        let today = Day.cal.startOfDay(for: Date())
        var days = data.days
        var changed = false
        for back in 1...30 {
            let d = Day.cal.date(byAdding: .day, value: -back, to: today)!
            if isBeforeStart(d) { break }
            let k = Day.key(d)
            if Day.isRest(d) || days[k]?.plan != nil { continue }
            var l = days[k] ?? DayLog()
            l.plan = data.program[String(Day.weekday(d))] ?? []
            days[k] = l
            changed = true
        }
        if changed { data.days = days }
    }

    /// The day's goal for a subject. It always comes from the plan, 0 means no goal.
    func goal(_ c: Category, on d: Date) -> Int { plan(for: d).filter { $0.category == c }.reduce(0) { $0 + $1.targetMinutes } }

    /// Changes one day's goal. The weekly plan stays the same.
    func setGoal(_ item: PlanItem, to m: Int, on d: Date) {
        guard item.targetMinutes > 0 else { return }
        let base = data.program[String(Day.weekday(d))]?.first { $0.id == item.id }?.targetMinutes
        let v = min(max(5, m), Self.maxDaily)
        updateLog(d) { l in
            var g = l.goals ?? [:]
            g[item.id.uuidString] = v == base ? nil : v
            l.goals = g.isEmpty ? nil : g
        }
    }

    // MARK: Day

    func log(_ d: Date) -> DayLog { data.days[Day.key(d)] ?? DayLog() }
    func updateLog(_ d: Date, _ f: (inout DayLog) -> Void) {
        var l = log(d); f(&l); data.days[Day.key(d)] = l
    }

    func sessions(on d: Date) -> [Session] { byDay[Day.key(d)] ?? [] }
    func minutes(_ c: Category, on d: Date) -> Int { sessions(on: d).reduce(0) { $1.kind == c ? $0 + $1.minutes : $0 } }
    func totalMinutes(on d: Date) -> Int { sessions(on: d).reduce(0) { $0 + $1.minutes } }

    /// Minutes for one task. Sessions named after the task count for it first,
    /// the rest of the subject's time fills its tasks in order.
    func minutes(_ item: PlanItem, on d: Date) -> Int {
        let same = plan(for: d).filter { $0.category == item.category && $0.targetMinutes > 0 }
        if same.count <= 1 { return minutes(item.category, on: d) }
        var out: [UUID: Int] = [:]
        var pool = 0
        for s in sessions(on: d) where s.kind == item.category {
            if let hit = same.first(where: { $0.title.caseInsensitiveCompare(s.label) == .orderedSame }) { out[hit.id, default: 0] += s.minutes } else { pool += s.minutes }
        }
        for it in same where pool > 0 {
            let take = min(pool, max(0, it.targetMinutes - out[it.id, default: 0]))
            out[it.id, default: 0] += take
            pool -= take
        }
        if pool > 0, let first = same.first { out[first.id, default: 0] += pool }
        return out[item.id] ?? 0
    }

    func isDone(_ item: PlanItem, on d: Date) -> Bool {
        if item.targetMinutes > 0 { return minutes(item, on: d) >= item.targetMinutes }
        return log(d).checked.contains(item.id.uuidString)
    }

    func toggle(_ item: PlanItem, on d: Date) {
        updateLog(d) { l in
            let k = item.id.uuidString
            if let i = l.checked.firstIndex(of: k) { l.checked.remove(at: i) } else { l.checked.append(k) }
        }
    }

    /// 0...1
    func progress(_ d: Date) -> Double {
        let items = plan(for: d)
        guard !items.isEmpty else { return 0 }
        let sum = items.reduce(0.0) { acc, it in
            if it.targetMinutes > 0 { return acc + min(1, Double(minutes(it, on: d)) / Double(it.targetMinutes)) }
            return acc + (isDone(it, on: d) ? 1 : 0)
        }
        return sum / Double(items.count)
    }

    // MARK: Time

    /// Minutes that still fit: 8 hours per subject, 24 hours for everything together.
    func room(_ c: Category, on d: Date, excluding id: UUID? = nil) -> Int {
        let all = sessions(on: d).filter { $0.id != id }
        let mine = all.reduce(0) { $1.kind == c ? $0 + $1.minutes : $0 }
        let total = all.reduce(0) { $0 + $1.minutes }
        return max(0, min(Self.maxDaily - mine, 1440 - total))
    }

    private func remember(_ text: String) { undo = Undo(text: text, sessions: data.sessions, timer: data.timer) }

    func undoLast() {
        guard let u = undo else { return }
        undo = nil
        data.sessions = u.sessions
        data.timer = u.timer
        flush()
    }

    @discardableResult
    func addSession(_ c: Category, label: String, minutes: Int, date: Date = Date()) -> Int {
        let m = min(minutes, room(c, on: date))
        guard m > 0 else { return 0 }
        remember("Added \(fmtMin(m)) to \(c.title)")
        data.sessions.append(Session(kind: c, label: label, date: date, minutes: m))
        return m
    }

    /// Sets the day's exact time for a subject. Going down trims the newest sessions first.
    func setTotal(_ c: Category, on d: Date, to minutes: Int) {
        let now = self.minutes(c, on: d)
        let target = min(max(0, minutes), Self.maxDaily)
        if target == now { return }
        if target > now {
            let when = Day.cal.isDateInToday(d) ? Date() : Day.cal.startOfDay(for: d).addingTimeInterval(12 * 3600)
            addSession(c, label: "", minutes: target - now, date: when)
            return
        }
        remember("\(c.title) set to \(fmtMin(target))")
        var over = now - target
        var list = data.sessions
        for s in sessions(on: d).filter({ $0.kind == c }).sorted(by: { $0.date > $1.date }) where over > 0 {
            guard let i = list.firstIndex(where: { $0.id == s.id }) else { continue }
            let cut = min(over, list[i].minutes)
            list[i].minutes -= cut
            over -= cut
        }
        data.sessions = list.filter { $0.minutes > 0 }
    }

    func deleteSession(_ id: UUID) {
        guard let s = data.sessions.first(where: { $0.id == id }) else { return }
        remember("Removed \(fmtMin(s.minutes)) of \(s.kind.title)")
        data.sessions.removeAll { $0.id == id }
    }

    // MARK: Timer

    func startTimer(_ c: Category, label: String) {
        stopTimer()
        data.timer = RunningTimer(kind: c, label: label, start: Date())
        flush()
        Self.scheduleTimerAlerts(c, toGoal: goal(c, on: Date()) - minutes(c, on: Date()))
    }

    /// Stops and saves. Returns the raw minutes the timer ran for.
    @discardableResult
    func stopTimer() -> Int {
        guard let t = data.timer else { return 0 }
        let ran = Int(Date().timeIntervalSince(t.start) / 60)
        let m = min(ran, room(t.kind, on: t.start))
        remember(m > 0 ? "Saved \(fmtMin(m)) of \(t.kind.title)" : "Timer stopped, nothing to save")
        if m > 0 { data.sessions.append(Session(kind: t.kind, label: t.label, date: t.start, minutes: m)) }
        data.timer = nil
        flush()
        Self.cancelTimerAlerts()
        return ran
    }

    nonisolated static func scheduleTimerAlerts(_ c: Category, toGoal: Int) {
        cancelTimerAlerts()
        func add(_ id: String, _ title: String, _ body: String, _ minutes: Int) {
            let n = UNMutableNotificationContent()
            n.title = title; n.body = body; n.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(minutes * 60), repeats: false)))
        }
        if toGoal > 0 { add("timer-goal", "\(c.title) goal reached", "Stop the timer, or keep going.", toGoal) }
        add("timer-long", "Still on \(c.title)?", "The timer has been running for 3 hours. Stop it if you forgot.", 180)
    }

    nonisolated static func cancelTimerAlerts() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["timer-goal", "timer-long"])
    }

    // MARK: Streak, labels, weeks

    /// Consecutive finished days (weekends skipped).
    func streak() -> Int {
        var d = Day.cal.startOfDay(for: Date())
        var n = 0
        if progress(d) < 1 { d = Day.cal.date(byAdding: .day, value: -1, to: d)! }
        for _ in 0..<400 {
            if isBeforeStart(d) { break }
            if !Day.isRest(d) {
                if progress(d) < 1 { break }
                n += 1
            }
            d = Day.cal.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }

    func recentLabels(_ c: Category) -> [String] {
        var seen: [String] = []
        for s in data.sessions.sorted(by: { $0.date > $1.date }) where s.kind == c && !s.label.isEmpty && !seen.contains(s.label) {
            seen.append(s.label); if seen.count == 6 { break }
        }
        return seen
    }

    func weekKey(_ d: Date) -> String { Day.key(Day.weekStart(d)) }
    func weekAverage(_ d: Date) -> Double? {
        let r = Day.weekDays(d).filter { !Day.isRest($0) }.compactMap { log($0).rating }
        return r.isEmpty ? nil : Double(r.reduce(0, +)) / Double(r.count)
    }

    // MARK: Reminders

    nonisolated static func scheduleReminders() {
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            c.removePendingNotificationRequests(withIdentifiers: Day.order.map { "day-\($0)" } + ["week", "plan-1", "plan-6", "plan-7"])
            func add(_ id: String, _ title: String, _ body: String, _ wd: Int, _ h: Int, _ m: Int) {
                let n = UNMutableNotificationContent()
                n.title = title; n.body = body; n.sound = .default
                var dc = DateComponents(); dc.weekday = wd; dc.hour = h; dc.minute = m
                c.add(UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)))
            }
            add("plan-1", "Your plan is open today", "Set this week's plan. It locks again at midnight.", 1, 10, 0)
            for wd in Day.order { add("day-\(wd)", "Log your day", "Write what you did today and rate it out of 10.", wd, 21, 0) }
            add("week", "Rate your week", "The week is done. How was it, out of 10?", 5, 22, 30)
        }
    }
}

#if targetEnvironment(simulator)
extension Store {
    /// Made-up data for screenshots only.
    static func demo() -> AppData {
        var a = sample()
        let today = Day.cal.startOfDay(for: Date())
        a.startDate = Day.cal.date(byAdding: .day, value: -20, to: today)
        for back in 0..<18 {
            let d = Day.cal.date(byAdding: .day, value: -back, to: today)!
            if Day.isRest(d) { continue }
            for (i, c) in [Category.sport, .study, .language, .physics].enumerated() where back > 0 || i != 2 {
                a.sessions.append(Session(kind: c, label: c == .physics ? "Mechanics" : c == .study ? "Math" : "", date: d.addingTimeInterval(Double(9 + i) * 3600), minutes: 20 + (back * 17 + i * 23) % 60))
            }
            a.days[Day.key(d)] = DayLog(rating: back == 0 ? nil : 5 + (back * 3) % 5, note: "")
        }
        for (i, t) in ["Physics homework", "Call with Sara", "Science fair"].enumerated() {
            a.agenda = (a.agenda ?? []) + [AgendaItem(kind: AgendaKind.allCases[i], title: t, notes: i == 0 ? "Chapter 4, questions 1 to 12" : "", date: today.addingTimeInterval(Double(i * 2 + 1) * 86400 + 61200), hasTime: i > 0)]
        }
        if UserDefaults.standard.bool(forKey: "demoTimer") { a.timer = RunningTimer(kind: .physics, label: "Mechanics", start: Date().addingTimeInterval(-1475)) }
        if UserDefaults.standard.integer(forKey: "demoTab") == 7 { a.version = 3 }
        return a
    }
}
#endif
