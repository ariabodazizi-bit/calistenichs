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
        case .sport: Color(hex: 0xFF8A3D)
        case .study: Color(hex: 0x5B8CFF)
        case .claude: Color(hex: 0xE07A5F)
        case .language: Color(hex: 0x3DDC97)
        case .physics: Color(hex: 0x22D3EE)
        case .other: Color(hex: 0xA1A1AA)
        }
    }
    /// Dil ve Fizik süreleri oturumlardan otomatik gelir.
    var isSessionBased: Bool { self == .language || self == .physics }
}

struct PlanItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var category: Category
    var targetMinutes: Int   // 0 = sadece tik
}

struct DayLog: Codable {
    var minutes: [String: Int] = [:]   // plan item id -> dakika
    var checked: [String] = []         // tik atılan plan item id'leri
    var rating: Int?
    var note: String = ""
}

struct Session: Codable, Identifiable {
    var id = UUID()
    var kind: Category        // .language veya .physics
    var label: String         // dil adı / fizik konusu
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
    var banStart: Date?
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
    /// Cumartesi'den Perşembe'ye sıralı, Cuma hariç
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

@MainActor
final class Store: ObservableObject {
    @Published var data = AppData() { didSet { save() } }

    private let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("rutin.json")

    init() {
        if let d = try? Data(contentsOf: url), let v = try? Self.decoder.decode(AppData.self, from: d) {
            data = v
        } else {
            data = Self.sample()
        }
        if data.banStart == nil { data.banStart = Day.cal.startOfDay(for: Date()) }
    }

    // MARK: TikTok ban
    func isLogged(_ d: Date) -> Bool { !log(d).note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Banned today if yesterday was a required day (Sun–Thu) and nothing was logged. Past days can't be edited, so it can't be undone.
    func isTikTokBanned(_ now: Date = Date()) -> Bool {
        let today = Day.cal.startOfDay(for: now)
        let y = Day.cal.date(byAdding: .day, value: -1, to: today)!
        guard let start = data.banStart, y >= start else { return false }
        return !Day.isRest(y) && !isLogged(y)
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    func save() { try? Self.encoder.encode(data).write(to: url, options: .atomic) }
    func exportData() -> Data { (try? Self.encoder.encode(data)) ?? Data() }
    func importData(_ d: Data) throws {
        var new = try Self.decoder.decode(AppData.self, from: d)
        // Restoring a backup can't rewrite past days (no cheating the ban).
        let today = Day.key(Date())
        for (k, v) in data.days where k < today { new.days[k] = v }
        for k in new.days.keys where k < today && data.days[k] == nil { new.days[k] = nil }
        new.banStart = data.banStart
        data = new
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
        return a
    }

    // MARK: Program
    func plan(for d: Date) -> [PlanItem] { Day.isRest(d) ? [] : (data.program[String(Day.weekday(d))] ?? []) }

    // MARK: Gün
    func log(_ d: Date) -> DayLog { data.days[Day.key(d)] ?? DayLog() }
    func updateLog(_ d: Date, _ f: (inout DayLog) -> Void) {
        var l = log(d); f(&l); data.days[Day.key(d)] = l
    }

    func sessionMinutes(_ kind: Category, on d: Date) -> Int {
        let k = Day.key(d)
        return data.sessions.filter { $0.kind == kind && Day.key($0.date) == k }.reduce(0) { $0 + $1.minutes }
    }

    func minutes(_ item: PlanItem, on d: Date) -> Int {
        if item.category.isSessionBased { return sessionMinutes(item.category, on: d) }
        return log(d).minutes[item.id.uuidString] ?? 0
    }

    func isDone(_ item: PlanItem, on d: Date) -> Bool {
        if item.targetMinutes > 0 { return minutes(item, on: d) >= item.targetMinutes }
        return log(d).checked.contains(item.id.uuidString)
    }

    func addMinutes(_ item: PlanItem, _ m: Int, on d: Date) {
        updateLog(d) { $0.minutes[item.id.uuidString] = max(0, ($0.minutes[item.id.uuidString] ?? 0) + m) }
    }

    func toggle(_ item: PlanItem, on d: Date) {
        updateLog(d) { l in
            let k = item.id.uuidString
            if let i = l.checked.firstIndex(of: k) { l.checked.remove(at: i) } else { l.checked.append(k) }
        }
    }

    /// 0...1 tamamlanma oranı
    func progress(_ d: Date) -> Double {
        let items = plan(for: d)
        guard !items.isEmpty else { return 0 }
        let sum = items.reduce(0.0) { acc, it in
            if it.targetMinutes > 0 { return acc + min(1, Double(minutes(it, on: d)) / Double(it.targetMinutes)) }
            return acc + (isDone(it, on: d) ? 1 : 0)
        }
        return sum / Double(items.count)
    }

    func categoryMinutes(_ c: Category, on d: Date) -> Int {
        if c.isSessionBased { return sessionMinutes(c, on: d) }
        return plan(for: d).filter { $0.category == c }.reduce(0) { $0 + minutes($1, on: d) }
    }

    // MARK: Zamanlayıcı
    func startTimer(_ kind: Category, label: String) {
        stopTimer()
        data.timer = RunningTimer(kind: kind, label: label, start: Date())
    }

    func stopTimer() {
        guard let t = data.timer else { return }
        let m = Int(Date().timeIntervalSince(t.start) / 60)
        if m > 0 { data.sessions.append(Session(kind: t.kind, label: t.label, date: t.start, minutes: m)) }
        data.timer = nil
    }

    func addSession(_ kind: Category, label: String, minutes: Int, date: Date = Date()) {
        guard minutes > 0 else { return }
        data.sessions.append(Session(kind: kind, label: label, date: date, minutes: minutes))
    }

    func deleteSession(_ id: UUID) { data.sessions.removeAll { $0.id == id } }

    /// Consecutive fully-completed days (weekends skipped).
    func streak() -> Int {
        var d = Day.cal.startOfDay(for: Date())
        var n = 0
        if plan(for: d).isEmpty || progress(d) < 1 { d = Day.cal.date(byAdding: .day, value: -1, to: d)! }
        for _ in 0..<400 {
            if Day.isRest(d) { d = Day.cal.date(byAdding: .day, value: -1, to: d)!; continue }
            if plan(for: d).isEmpty || progress(d) < 1 { break }
            n += 1
            d = Day.cal.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }

    func totalMinutes(on d: Date) -> Int { Category.allCases.reduce(0) { $0 + categoryMinutes($1, on: d) } }

    func recentLabels(_ kind: Category) -> [String] {
        var seen: [String] = []
        for s in data.sessions.sorted(by: { $0.date > $1.date }) where s.kind == kind && !s.label.isEmpty && !seen.contains(s.label) {
            seen.append(s.label); if seen.count == 6 { break }
        }
        return seen
    }

    // MARK: Hafta
    func weekKey(_ d: Date) -> String { Day.key(Day.weekStart(d)) }
    func weekAverage(_ d: Date) -> Double? {
        let r = Day.weekDays(d).filter { !Day.isRest($0) }.compactMap { log($0).rating }
        return r.isEmpty ? nil : Double(r.reduce(0, +)) / Double(r.count)
    }

    // MARK: Bildirimler
    nonisolated static func scheduleReminders() {
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { return }
            c.removeAllPendingNotificationRequests()
            for wd in Day.order {
                let n = UNMutableNotificationContent()
                n.title = "Log your day"
                n.body = "Write what you did today, or TikTok is banned all day tomorrow."
                n.sound = .default
                var dc = DateComponents(); dc.weekday = wd; dc.hour = 21; dc.minute = 0
                c.add(UNNotificationRequest(identifier: "day-\(wd)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)))
            }
            let w = UNMutableNotificationContent()
            w.title = "Rate your week"
            w.body = "Week is done. How was it, out of 10?"
            w.sound = .default
            var dc = DateComponents(); dc.weekday = 5; dc.hour = 22; dc.minute = 30
            c.add(UNNotificationRequest(identifier: "week", content: w, trigger: UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)))
        }
    }
}
