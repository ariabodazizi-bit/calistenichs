import SwiftUI
import UserNotifications

struct AppData: Codable, Equatable {
    var problems: [Problem] = []
    /// Kept even when the problem is deleted. Optional, because older files don't have it.
    var formulas: [Formula]?
    /// Chats by problem id, or "main".
    var chats: [String: [ChatLine]]?
}

struct TopicStat: Identifiable {
    var topic: String, saved: Int, quizzes: Int, wrong: Int
    var id: String { topic }
    /// Every saved problem is one you already got wrong.
    var misses: Int { saved + wrong }
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    /// Days until the next quiz, by stage.
    static let gaps = [1, 3, 7, 30]

    @Published private(set) var data = AppData()
    @Published var loadProblem: String?
    let dir: URL
    private var file: URL { dir.appendingPathComponent("physics.json") }

    init(dir: URL? = nil) {
        self.dir = dir ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: self.dir, withIntermediateDirectories: true)
        guard let raw = try? Data(contentsOf: file) else { return }
        do { data = try Self.decoder.decode(AppData.self, from: raw) } catch {
            // Keep the unreadable file instead of writing over it.
            try? raw.write(to: self.dir.appendingPathComponent("physics-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            loadProblem = "Your saved problems couldn't be read. A copy is in the Files app, in the Physics folder."
        }
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    var problems: [Problem] { data.problems }
    func problem(_ id: UUID) -> Problem? { data.problems.first { $0.id == id } }

    private func save() {
        if let d = try? Self.encoder.encode(data) { try? d.write(to: file, options: .atomic) }
        if self === Store.shared { scheduleReminders() }
    }

    func add(_ p: Problem) { data.problems.insert(p, at: 0); save() }
    func update(_ id: UUID, _ change: (inout Problem) -> Void) {
        guard let i = data.problems.firstIndex(where: { $0.id == id }) else { return }
        change(&data.problems[i]); save()
    }
    func delete(_ id: UUID) {
        if let n = problem(id)?.photo { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
        data.chats?[id.uuidString] = nil
        data.problems.removeAll { $0.id == id }; save()
    }

    // MARK: Formulas and chats

    var formulas: [Formula] { data.formulas ?? [] }
    func learn(_ new: [Formula], topic: String? = nil, problem: UUID? = nil) {
        var all = formulas
        for f in new where !f.name.isEmpty && !all.contains(where: { $0.same(as: f) }) {
            var g = f
            g.id = UUID(); if let topic { g.topic = topic }; if let problem { g.problem = problem }
            all.append(g)
        }
        if all != formulas { data.formulas = all; save() }
    }
    func forget(_ id: UUID) { data.formulas?.removeAll { $0.id == id }; save() }
    /// Solved before the app collected formulas.
    var withoutFormulas: [Problem] { problems.filter { $0.solution != nil && $0.solution?.formulas == nil } }

    func chat(_ key: String) -> [ChatLine] { data.chats?[key] ?? [] }
    func setChat(_ key: String, _ lines: [ChatLine]) {
        var c = data.chats ?? [:]
        c[key] = lines.isEmpty ? nil : Array(lines.suffix(200))
        data.chats = c; save()
    }

    // MARK: Photos

    func savePhoto(_ jpeg: Data) -> String? {
        let n = "photo-\(UUID().uuidString).jpg"
        do { try jpeg.write(to: dir.appendingPathComponent(n)); return n } catch { return nil }
    }
    func photoData(_ p: Problem) -> Data? { p.photo.flatMap { try? Data(contentsOf: dir.appendingPathComponent($0)) } }

    // MARK: Quizzes

    static func day(_ d: Date, plus n: Int = 0) -> Date {
        let c = Calendar.current
        return c.date(byAdding: .day, value: n, to: c.startOfDay(for: d))!
    }

    /// Only problems with an answer we can stand behind.
    func due(_ now: Date = Date()) -> [Problem] {
        data.problems.filter { !$0.mastered && $0.due <= now && $0.quizzable }.sorted { $0.due < $1.due }
    }

    func isDue(_ p: Problem, _ now: Date = Date()) -> Bool { !p.mastered && p.due <= now }

    /// Extra practice before the due day counts for topics, but only a wrong answer moves the schedule.
    func record(_ id: UUID, right: Bool, newNumbers: Bool, now: Date = Date()) {
        update(id) { p in
            let wasDue = !p.mastered && p.due <= now
            p.attempts.append(Attempt(date: now, right: right, newNumbers: newNumbers))
            if !right {
                p.stage = 0; p.mastered = false; p.due = Self.day(now, plus: Self.gaps[0])
            } else if wasDue {
                p.stage += 1
                if p.stage >= Self.gaps.count { p.mastered = true } else { p.due = Self.day(now, plus: Self.gaps[p.stage]) }
            }
        }
    }

    func topicStats() -> [TopicStat] {
        Dictionary(grouping: data.problems, by: \.topic).map { t, ps in
            let a = ps.flatMap(\.attempts)
            return TopicStat(topic: t, saved: ps.count, quizzes: a.count, wrong: a.filter { !$0.right }.count)
        }.sorted { ($0.misses, $0.wrong, $1.topic) > ($1.misses, $1.wrong, $0.topic) }
    }

    // MARK: Reminders

    static func askForReminders() { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in } }

    /// One reminder at 17:00 on each day that has quizzes coming up.
    func scheduleReminders(now: Date = Date()) {
        let c = UNUserNotificationCenter.current()
        c.removeAllPendingNotificationRequests()
        guard UserDefaults.standard.object(forKey: "reminders") as? Bool ?? true else { return }
        let open = data.problems.filter { !$0.mastered && $0.quizzable }
        for n in 0..<31 {
            let start = Self.day(now, plus: n), end = Self.day(now, plus: n + 1)
            let new = open.filter { $0.due >= start && $0.due < end }.count
            let total = open.filter { $0.due < end }.count
            guard new > 0 || (n < 3 && total > 0),
                  let at = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: start), at > now else { continue }
            let m = UNMutableNotificationContent()
            m.title = "Physics quiz"
            m.body = total == 1 ? "1 problem is ready to try again." : "\(total) problems are ready to try again."
            m.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            c.add(UNNotificationRequest(identifier: "quiz-\(n)", content: m, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
