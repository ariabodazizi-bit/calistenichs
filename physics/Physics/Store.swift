import SwiftUI
import UserNotifications

struct AppData: Codable, Equatable {
    var problems: [Problem] = []
    /// Kept even when the problem is deleted. Optional, because older files don't have it.
    var formulas: [Formula]?
    /// Chats by problem id, or "main".
    var chats: [String: [ChatLine]]?
    var subjects: [String]?
    var weekly: [WeeklyQuiz]?
    /// Electricity has moved to the other half.
    var electricityMoved: Bool?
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
    static let electronics = Store(dir: FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Electronics"), area: .electronics)
    static func of(_ a: Area) -> Store { a == .physics ? shared : electronics }
    let area: Area
    /// Days until the next quiz, by stage.
    static let gaps = [1, 3, 7, 30]

    @Published private(set) var data = AppData()
    @Published var loadProblem: String?
    let dir: URL
    private var file: URL { dir.appendingPathComponent("physics.json") }

    init(dir: URL? = nil, area: Area = .physics) {
        self.area = area
        Topics.set(Topics.starter(area), in: area)
        self.dir = dir ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: self.dir, withIntermediateDirectories: true)
        guard let raw = try? Data(contentsOf: file) else { return }
        do {
            data = try Self.decoder.decode(AppData.self, from: raw)
            if data.subjects == nil, area == .physics {
                // Version 1.0 had fixed English subjects.
                for i in data.problems.indices { if let n = Topics.old.firstIndex(of: data.problems[i].topic) { data.problems[i].topic = Topics.firstList[n] } }
            }
            Topics.set(subjects, in: area)
        } catch {
            // Keep the unreadable file instead of writing over it.
            try? raw.write(to: self.dir.appendingPathComponent("physics-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
            loadProblem = "Your saved problems couldn't be read. A copy is in the Files app, in the Physics folder."
        }
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()

    var problems: [Problem] { data.problems }
    func problem(_ id: UUID) -> Problem? { data.problems.first { $0.id == id } }

    @discardableResult private func save() -> Bool {
        var ok = false
        if let d = try? Self.encoder.encode(data) { ok = (try? d.write(to: file, options: .atomic)) != nil }
        if self === Store.shared || self === Store.electronics { Store.scheduleReminders() }
        return ok
    }

    func add(_ p: Problem) { data.problems.insert(p, at: 0); save() }
    func update(_ id: UUID, _ change: (inout Problem) -> Void) {
        guard let i = data.problems.firstIndex(where: { $0.id == id }) else { return }
        change(&data.problems[i]); save()
    }
    /// Puts a problem saved in the wrong half into the other one, with its photo and formulas.
    func moveOver(_ id: UUID, to other: Store) {
        guard var p = problem(id), other !== self else { return }
        p.photo = photoData(p).flatMap(other.savePhoto)
        p.topic = Topics.other; p.solution?.topic = Topics.other
        other.add(p)
        other.learn((p.solution?.formulas ?? []).map { var f = $0; f.topic = Topics.other; return f }, problem: id)
        delete(id)
    }
    /// Until 1.3 electricity and magnetism were in the first half. Moves those subjects once, with their problems, photos, chats
    /// and formulas. Nothing is removed here before the other half is safely saved.
    func moveElectricity(to other: Store) {
        guard data.electricityMoved != true, loadProblem == nil, other.loadProblem == nil else { return }
        let before = other.data
        var to = other.data, copied: [String] = []
        let names = (data.subjects ?? Topics.firstList).filter(Topics.isElectric)
        let missing = names.filter { n in !other.subjects.contains { Topics.equal($0, n) } }
        if !missing.isEmpty { to.subjects = other.subjects + missing }
        let all = to.subjects ?? other.subjects
        func name(_ t: String) -> String { all.first { Topics.equal($0, t) } ?? t }

        let ps = problems.filter { Topics.isElectric($0.topic) }, ids = Set(ps.map(\.id))
        for var p in ps where other.problem(p.id) == nil {
            if let d = photoData(p) {
                guard let n = other.savePhoto(d) else { copied.forEach(other.removePhoto); return }
                copied.append(n); p.photo = n
            }
            p.topic = name(p.topic)
            to.problems.append(p)
            if let c = data.chats?[p.id.uuidString] { to.chats = (to.chats ?? [:]).merging([p.id.uuidString: c]) { a, _ in a } }
        }
        to.problems.sort { $0.created > $1.created }
        for var f in formulas where Topics.isElectric(f.topic) {
            f.topic = name(f.topic)
            if let i = to.formulas?.firstIndex(where: { $0.same(as: f) }) {
                if to.formulas![i].topic == Topics.other { to.formulas![i].topic = f.topic }
            } else { to.formulas = (to.formulas ?? []) + [f] }
        }
        if to != before {
            other.data = to
            guard other.save() else { other.data = before; copied.forEach(other.removePhoto); return }
            Topics.set(other.subjects, in: other.area)
        }

        ps.compactMap(\.photo).forEach(removePhoto)
        for id in ids { data.chats?[id.uuidString] = nil }
        data.problems.removeAll { ids.contains($0.id) }
        data.formulas?.removeAll { Topics.isElectric($0.topic) }
        data.subjects?.removeAll(where: Topics.isElectric)
        // Open questions about them leave this half's weekly quiz. The other half asks them in its own next one.
        dropOpenQuestions { Topics.isElectric($0.topic) || $0.problem.map(ids.contains) == true }
        data.electricityMoved = true
        Topics.set(subjects, in: area); save()
    }
    private func dropOpenQuestions(_ gone: (WeeklyQuiz.Item) -> Bool) {
        guard var q = data.weekly?.last else { return }
        q.items.removeAll { $0.right == nil && gone($0) }
        data.weekly?.removeLast()
        if !q.items.isEmpty { data.weekly?.append(q) }
    }
    /// Moves one formula into a subject of the other half.
    func moveFormula(_ id: UUID, to other: Store, topic: String) {
        guard var f = formulas.first(where: { $0.id == id }), other !== self else { return }
        f.topic = topic; f.pinned = topic == Topics.other ? nil : true
        if let p = f.problem, other.problem(p) == nil { f.problem = nil }
        if let same = other.formulas.first(where: { $0.same(as: f) }) {
            if topic != Topics.other { other.setTopic(topic, formula: same.id) }
        } else {
            other.data.formulas = other.formulas + [f]
            guard other.save() else { other.data.formulas?.removeLast(); return }
        }
        dropOpenQuestions { $0.formula.map { $0.same(as: f) } == true }
        forget(id)
    }
    private func removePhoto(_ n: String) { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
    func delete(_ id: UUID) {
        if let n = problem(id)?.photo { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n)) }
        data.chats?[id.uuidString] = nil
        data.problems.removeAll { $0.id == id }; save()
    }

    // MARK: Subjects

    var subjects: [String] { data.subjects ?? Topics.starter(area) }
    private func setSubjects(_ s: [String]) { data.subjects = s; Topics.set(s, in: area); save() }
    @discardableResult func addSubject(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != Topics.other, !subjects.contains(where: { Topics.equal($0, n) }) else { return false }
        setSubjects(subjects + [n]); return true
    }
    private func move(from a: String, to b: String) {
        for i in data.problems.indices where data.problems[i].topic == a { data.problems[i].topic = b }
        data.formulas = data.formulas?.map { var f = $0; if f.topic == a { f.topic = b; if b == Topics.other { f.pinned = nil } }; return f }
    }
    @discardableResult func renameSubject(_ a: String, to name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, n != Topics.other, !subjects.contains(where: { $0 != a && Topics.equal($0, n) }) else { return false }
        move(from: a, to: n); setSubjects(subjects.map { $0 == a ? n : $0 }); return true
    }
    /// What was in it goes to Unsorted.
    func deleteSubject(_ s: String) { move(from: s, to: Topics.other); setSubjects(subjects.filter { $0 != s }) }

    /// Puts formulas and unsorted problems where they fit best among the user's subjects.
    func sort(formulas f: [UUID: String], problems p: [UUID: String]) {
        data.formulas = data.formulas?.map { x in var g = x; if x.pinned != true, let t = f[x.id] { g.topic = Topics.match(t) }; return g }
        for i in data.problems.indices where data.problems[i].topic == Topics.other {
            if let t = p[data.problems[i].id] { data.problems[i].topic = Topics.match(t) }
        }
        save()
    }
    func setTopic(_ t: String, formula id: UUID) {
        data.formulas = data.formulas?.map { var f = $0; if f.id == id { f.topic = t; f.pinned = true }; return f }; save()
    }

    // MARK: Weekly quiz

    var quizDay: Int { UserDefaults.standard.object(forKey: "quizDay") as? Int ?? 7 } // 1 is Sunday, 7 is Saturday
    var weekly: WeeklyQuiz? { data.weekly?.last }

    /// Since the last weekly quiz, but at most two weeks back.
    func weekMaterial(_ now: Date = Date()) -> (problems: [Problem], formulas: [Formula]) {
        let from = max(weekly?.made ?? .distantPast, Self.day(now, plus: -14))
        let ps = problems.filter { $0.created > from && $0.quizzable }
        let used = ps.flatMap { $0.solution?.formulas ?? [] }
        return (ps, formulas.filter { f in (f.problem == nil && (f.created ?? .distantPast) > from) || used.contains { $0.same(as: f) } })
    }
    func lastQuizDay(_ now: Date = Date()) -> Date {
        let back = (Calendar.current.component(.weekday, from: now) - quizDay + 7) % 7
        return Self.day(now, plus: -back)
    }
    /// Ready from the quiz day on, when there was something to learn by the end of that day.
    func weeklyReady(_ now: Date = Date()) -> Bool {
        let d = lastQuizDay(now)
        guard (weekly?.made ?? .distantPast) < d else { return false }
        let m = weekMaterial(now), end = Self.day(d, plus: 1)
        return m.problems.contains { $0.created < end } || m.formulas.contains { ($0.created ?? .distantFuture) < end }
    }
    func addWeekly(_ q: WeeklyQuiz) { data.weekly = Array(((data.weekly ?? []) + [q]).suffix(20)); save() }
    func answerWeekly(_ item: UUID, right: Bool) {
        guard var q = weekly, let i = q.items.firstIndex(where: { $0.id == item }), q.items[i].right == nil else { return }
        q.items[i].right = right
        data.weekly = Array((data.weekly ?? []).dropLast()) + [q]
        save()
        if let p = q.items[i].problem, q.items[i].formula == nil { record(p, right: right, newNumbers: q.items[i].newNumbers) }
    }

    // MARK: Formulas and chats

    var formulas: [Formula] { data.formulas ?? [] }
    func learn(_ new: [Formula], topic: String? = nil, problem: UUID? = nil) {
        var all = formulas
        for f in new where !f.name.isEmpty && !all.contains(where: { $0.same(as: f) }) {
            var g = f
            g.id = UUID(); g.created = Date(); if let topic { g.topic = topic }; if let problem { g.problem = problem }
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
    static func scheduleReminders(now: Date = Date()) {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        for a in Area.allCases { of(a).remind(now) }
    }
    private func remind(_ now: Date) {
        let c = UNUserNotificationCenter.current()
        guard UserDefaults.standard.object(forKey: "reminders") as? Bool ?? true else { return }
        let open = data.problems.filter { !$0.mastered && $0.quizzable }
        let week = weekMaterial(now)
        if !week.problems.isEmpty || !week.formulas.isEmpty {
            let next = lastQuizDay(now)
            for d in [next, Self.day(next, plus: 7)] {
                guard let at = Calendar.current.date(bySettingHour: 16, minute: 0, second: 0, of: d), at > now else { continue }
                let m = UNMutableNotificationContent()
                m.title = "Weekly \(area.title.lowercased()) quiz"; m.body = "Your quiz about this week's problems and formulas is ready."; m.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
                c.add(UNNotificationRequest(identifier: "weekly-\(area.rawValue)", content: m, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                break
            }
        }
        for n in 0..<30 { // iOS keeps 64 reminders for both halves together
            let start = Self.day(now, plus: n), end = Self.day(now, plus: n + 1)
            let new = open.filter { $0.due >= start && $0.due < end }.count
            let total = open.filter { $0.due < end }.count
            guard new > 0 || (n < 3 && total > 0),
                  let at = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: start), at > now else { continue }
            let m = UNMutableNotificationContent()
            m.title = "\(area.title) quiz"
            m.body = total == 1 ? "1 problem is ready to try again." : "\(total) problems are ready to try again."
            m.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            c.add(UNNotificationRequest(identifier: "quiz-\(area.rawValue)-\(n)", content: m, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}
