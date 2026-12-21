import SwiftUI
import AVFoundation
import AppIntents

// MARK: - Store helpers used by the assistant (and Siri)

extension Store {
    static let isoDay: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
    }()

    func parseDay(_ s: String?) -> Date {
        let t = (s ?? "").lowercased().trimmingCharacters(in: .whitespaces)
        let today = Calendar.current.startOfDay(for: Date())
        if t.isEmpty || t == "today" { return today }
        if t == "tomorrow" { return Calendar.current.date(byAdding: .day, value: 1, to: today)! }
        return Self.isoDay.date(from: t) ?? today
    }

    func dayBrief(_ d: Date) -> String {
        let cal = Calendar.current
        var s = "\(d.formatted(.dateTime.weekday(.wide).month(.wide).day())):\n"
        if Day.isRest(d) {
            s += "Day off, no plan.\n"
        } else {
            let plan = plan(for: d)
            if plan.isEmpty { s += "No plan tasks.\n" }
            for p in plan {
                let m = minutes(p, on: d)
                let state = isDone(p, on: d) ? "DONE" : (p.targetMinutes > 0 ? "\(m)/\(p.targetMinutes) min" : "not done")
                s += "- \(p.title) [\(p.category.title)] \(state)\n"
            }
        }
        let its = agenda.filter { cal.isDate($0.date, inSameDayAs: d) && !$0.done }
        for a in its {
            s += "- \(a.kind.title): \(a.title)\(a.hasTime ? " at " + a.date.formatted(date: .omitted, time: .shortened) : "")\(a.place.isEmpty ? "" : " @ " + a.place)\(a.notes.isEmpty ? "" : " (\(a.notes))")\n"
        }
        let soon = agenda.filter { !$0.done && $0.date >= cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d))! && $0.date < cal.date(byAdding: .day, value: 4, to: cal.startOfDay(for: d))! }
        if !soon.isEmpty {
            s += "Get ready for (next 3 days): " + soon.map { a -> String in
                let n = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: a.date)).day ?? 0
                return "\(a.kind.title) \(a.title) \(n == 1 ? "tomorrow" : "in \(n) days")\(a.notes.isEmpty ? "" : " (\(a.notes))")"
            }.joined(separator: "; ") + "\n"
        }
        return s
    }

    func weekPlanText() -> String {
        Day.order.map { wd in
            let items = (data.program[String(wd)] ?? []).map { "\($0.title) [\($0.category.title)] \($0.targetMinutes > 0 ? "\($0.targetMinutes)min" : "check")" }
            return "\(Day.name(wd)): \(items.isEmpty ? "-" : items.joined(separator: ", "))"
        }.joined(separator: "\n")
    }

    func upcomingText(_ days: Int) -> String {
        let end = Date().addingTimeInterval(Double(max(1, days)) * 86400)
        let list = agenda.filter { !$0.done && $0.date >= Calendar.current.startOfDay(for: Date()) && $0.date <= end }.sorted { $0.date < $1.date }
        if list.isEmpty { return "Nothing in the agenda for the next \(days) days." }
        return list.map { "\(Self.isoDay.string(from: $0.date))\($0.hasTime ? " " + $0.date.formatted(date: .omitted, time: .shortened) : "") \($0.kind.title): \($0.title)\($0.notes.isEmpty ? "" : " (\($0.notes))")" }.joined(separator: "\n")
    }

    func addAgendaItem(kind: String, title: String, date: String, time: String?, place: String?, notes: String?) -> String {
        guard let day = Self.isoDay.date(from: date) else { return "Error: date must be YYYY-MM-DD." }
        let k = AgendaKind(rawValue: kind.lowercased()) ?? .note
        var when = day
        var hasTime = false
        if let time, !time.isEmpty {
            let p = time.split(separator: ":").compactMap { Int($0) }
            if p.count >= 2, let d = Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: day) { when = d; hasTime = true }
        } else {
            when = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
        }
        saveAgenda(AgendaItem(kind: k, title: title, notes: notes ?? "", date: when, hasTime: hasTime, place: place ?? ""))
        return "Added \(k.title.lowercased()) '\(title)' on \(date)\(hasTime ? " at \(time!)" : ""). I'll remind you 3, 2 and 1 days before, and on the day."
    }

    func setPlanDay(weekday: String, tasks: [[String: Any]]) -> String {
        if isPlanLocked { return "Error: the weekly plan is locked. It can only be changed on Sunday. Today's goal can still be changed with set_today_goal." }
        guard let wd = Day.order.first(where: { Day.name($0).lowercased() == weekday.lowercased() }) else {
            return "Error: weekday must be Sunday, Monday, Tuesday, Wednesday or Thursday."
        }
        let old = data.program[String(wd)] ?? []
        let items: [PlanItem] = tasks.compactMap { t in
            guard let title = t["title"] as? String else { return nil }
            let cat = Self.subject(t["category"] as? String) ?? .other
            var it = PlanItem(title: title, category: cat, targetMinutes: max(0, min(Self.maxDaily, Self.int(t["minutes"]) ?? 0)))
            // Same task keeps its id, so ticks and goal changes stay with it.
            if let o = old.first(where: { $0.title.lowercased() == title.lowercased() && $0.category == cat }) { it.id = o.id }
            return it
        }
        data.program[String(wd)] = items
        return "\(Day.name(wd)): \(items.map { $0.targetMinutes > 0 ? "\($0.title) \(fmtMin($0.targetMinutes))" : $0.title }.joined(separator: ", "))"
    }

    static func subject(_ s: String?) -> Category? { Category.allCases.first { $0.title.lowercased() == (s ?? "").lowercased() } }
    static func int(_ v: Any?) -> Int? { (v as? Int) ?? (v as? Double).map { Int($0) } ?? (v as? String).flatMap { Int($0) } }

    func changeTime(_ c: Category, mode: String, minutes m: Int) -> String {
        let now = Date()
        let before = minutes(c, on: now)
        switch mode {
        case "set": setTotal(c, on: now, to: m)
        case "remove": setTotal(c, on: now, to: before - m)
        default: addSession(c, label: "", minutes: m)
        }
        let after = minutes(c, on: now)
        if after == before && mode != "set" { return mode == "remove" ? "There's no \(c.title) time to remove today." : "\(c.title) is already at the 8 hour limit today." }
        let g = goal(c, on: now)
        return "\(c.title) is now \(fmtMin(after)) today\(g > 0 ? (after >= g ? ". Goal reached!" : ", \(fmtMin(g - after)) to go.") : ".")"
    }

    func changeGoal(_ c: Category, title: String?, minutes m: Int) -> String {
        let now = Date()
        let items = plan(for: now).filter { $0.category == c && $0.targetMinutes > 0 }
        guard let it = items.first(where: { $0.title.lowercased() == (title ?? "").lowercased() }) ?? items.first else { return "Error: \(c.title) has no timed task today." }
        setGoal(it, to: m, on: now)
        return "Today's goal for \(it.title) is now \(fmtMin(min(Self.maxDaily, max(5, m)))). Your weekly plan didn't change."
    }
}

// MARK: - Brain

struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    var text: String
}

@MainActor
final class AssistantBrain: ObservableObject {
    static let shared = AssistantBrain()

    @Published var lines: [ChatLine] = []
    @Published var thinking = false
    @Published var apiKey: String { didSet { UserDefaults.standard.set(apiKey, forKey: "ai.key") } }
    @Published var model: String { didSet { UserDefaults.standard.set(model, forKey: "ai.model") } }
    @Published var speak: Bool { didSet { UserDefaults.standard.set(speak, forKey: "ai.speak") } }

    @Published var geminiKey: String { didSet { UserDefaults.standard.set(geminiKey, forKey: "ai.gemini") } }

    private var history: [[String: Any]] = []
    private var gHistory: [[String: Any]] = []

    /// Free models, tried in order when one is busy or rate-limited.
    /// Used only if the live model list can't be fetched.
    static let fallbackGeminiModels = ["gemini-flash-lite-latest", "gemini-3.5-flash-lite", "gemini-flash-latest", "gemini-3.5-flash"]
    static var geminiPreferred: String? {
        get { UserDefaults.standard.string(forKey: "ai.gemini.pref") }
        set { UserDefaults.standard.set(newValue, forKey: "ai.gemini.pref") }
    }

    /// The models to try, fastest first. Answers right away from the saved list and refreshes it in the background.
    static func geminiModels(key: String) async -> [String] {
        let d = UserDefaults.standard
        if let cached = d.stringArray(forKey: "ai.gemini.models"), !cached.isEmpty {
            let t = d.object(forKey: "ai.gemini.modelsAt") as? Date ?? .distantPast
            if Date().timeIntervalSince(t) > 86400 { Task { _ = await fetchGeminiModels(key: key) } }
            return cached
        }
        return await fetchGeminiModels(key: key)
    }

    /// Opens the connection while the chat is appearing, so the first answer doesn't wait for it.
    func warmUp() {
        guard Self.provider == "gemini" else { return }
        let key = geminiKey
        Task { _ = await Self.fetchGeminiModels(key: key) }
    }

    /// Busy or rate-limited models are skipped until this time.
    private static var restUntil: [String: Date] = [:]

    static func fetchGeminiModels(key: String) async -> [String] {
        let d = UserDefaults.standard
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
        req.timeoutInterval = 10
        req.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else { return fallbackGeminiModels }
        let bad = ["image", "tts", "audio", "live", "embedding", "exp", "vision", "robotics", "computer", "8b"]
        let names: [String] = models.compactMap { m in
            guard let n = (m["name"] as? String)?.replacingOccurrences(of: "models/", with: ""),
                  (m["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true,
                  n.hasPrefix("gemini"), n.contains("flash"), !bad.contains(where: { n.contains($0) }) else { return nil }
            return n
        }
        func version(_ n: String) -> Double {
            let parts = n.split(separator: "-")
            return parts.count > 1 ? (Double(parts[1]) ?? 0) : 0
        }
        let sorted = names.sorted { a, b in
            let la = a.contains("lite"), lb = b.contains("lite")
            if la != lb { return la }
            let pa = a.contains("preview"), pb = b.contains("preview")
            if pa != pb { return !pa }
            return version(a) > version(b)
        }
        guard !sorted.isEmpty else { return fallbackGeminiModels }
        let list = Array(sorted.prefix(6))
        d.set(list, forKey: "ai.gemini.models"); d.set(Date(), forKey: "ai.gemini.modelsAt")
        return list
    }
    /// Gemini (free) wins when its key is set; otherwise Claude; otherwise offline.
    static var provider: String {
        if !(UserDefaults.standard.string(forKey: "ai.gemini") ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return "gemini" }
        if !(UserDefaults.standard.string(forKey: "ai.key") ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return "claude" }
        return "offline"
    }
    var providerName: String { Self.provider == "gemini" ? "Gemini (free)" : Self.provider == "claude" ? "Claude" : "" }
    private let synth = AVSpeechSynthesizer()

    static let models: [(String, String)] = [
        ("claude-opus-5-5", "Opus 5.5 · smartest"),
        ("claude-sonnet-5-5", "Sonnet 5.5 · balanced"),
        ("claude-haiku-5-5", "Haiku 5.5 · cheapest, fastest"),
    ]

    init() {
        apiKey = UserDefaults.standard.string(forKey: "ai.key") ?? ""
        model = UserDefaults.standard.string(forKey: "ai.model") ?? "claude-opus-5-5"
        speak = UserDefaults.standard.bool(forKey: "ai.speak")
        geminiKey = UserDefaults.standard.string(forKey: "ai.gemini") ?? ""
    }

    var hasAI: Bool { _ = geminiKey; _ = apiKey; return Self.provider != "offline" }

    func reset() { lines = []; history = []; gHistory = [] }

    func send(_ text: String, store: Store) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !thinking else { return }
        lines.append(ChatLine(fromUser: true, text: t))
        // Simple things are answered on the phone, with no waiting.
        if let quick = Self.instantAnswer(t, store: store) {
            finish(quick, user: t)
            return
        }
        guard hasAI else { finish(Self.localAnswer(t, store: store), user: t); return }
        thinking = true
        let line = ChatLine(fromUser: false, text: "")
        lines.append(line)
        let show: (String) -> Void = { [weak self] s in
            guard let self, let i = self.lines.firstIndex(where: { $0.id == line.id }) else { return }
            self.lines[i].text = s
        }
        var reply: String
        do {
            if Self.provider == "gemini" {
                var h = gHistory
                h.append(["role": "user", "parts": [["text": t]]])
                if h.count > 24 {
                    h = Array(h.suffix(14))
                    while let f = h.first, (f["role"] as? String) != "user" || ((f["parts"] as? [[String: Any]])?.first?["text"] == nil) { h.removeFirst() }
                }
                reply = try await Self.runGemini(history: &h, store: store, key: geminiKey, onText: show)
                gHistory = h
            } else {
                var h = history
                h.append(["role": "user", "content": t])
                if h.count > 40 {
                    h = Array(h.suffix(20))
                    while let f = h.first, (f["role"] as? String) != "user" || !(f["content"] is String) { h.removeFirst() }
                }
                reply = try await Self.runClaude(history: &h, store: store, key: apiKey, model: model)
                history = h
            }
        } catch {
            reply = error.localizedDescription
        }
        show(reply)
        thinking = false
        if speak { say(reply) }
    }

    private func finish(_ reply: String, user: String) {
        lines.append(ChatLine(fromUser: false, text: reply))
        // Keep the AI in the loop about what was said.
        gHistory.append(["role": "user", "parts": [["text": user]]])
        gHistory.append(["role": "model", "parts": [["text": reply]]])
        history.append(["role": "user", "content": user])
        history.append(["role": "assistant", "content": reply])
        if speak { say(reply) }
    }

    func say(_ text: String) {
        let u = AVSpeechUtterance(string: text.replacingOccurrences(of: "*", with: ""))
        u.voice = Self.bestVoice
        u.rate = 0.52
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    /// The most natural English voice installed on the phone.
    private static let bestVoice: AVSpeechSynthesisVoice? = AVSpeechSynthesisVoice.speechVoices()
        .filter { $0.language == "en-US" && !$0.voiceTraits.contains(.isNoveltyVoice) }
        .max { $0.quality.rawValue < $1.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "en-US")

    /// One-shot answer (used by Siri).
    static func answer(_ q: String, store: Store) async -> String {
        if let quick = instantAnswer(q, store: store) { return quick }
        if provider == "gemini" {
            var g: [[String: Any]] = [["role": "user", "parts": [["text": q]]]]
            do { return try await runGemini(history: &g, store: store, key: UserDefaults.standard.string(forKey: "ai.gemini") ?? "", onText: { _ in }) }
            catch { return localAnswer(q, store: store) }
        }
        let key = UserDefaults.standard.string(forKey: "ai.key") ?? ""
        let model = UserDefaults.standard.string(forKey: "ai.model") ?? "claude-opus-5-5"
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return localAnswer(q, store: store) }
        var h: [[String: Any]] = [["role": "user", "content": q]]
        do { return try await runClaude(history: &h, store: store, key: key, model: model) }
        catch { return localAnswer(q, store: store) }
    }

    // MARK: Gemini (free tier, function calling)

    /// Converts our JSON-schema tool specs to Gemini's schema (UPPERCASE types).
    static func geminiSchema(_ v: Any) -> Any {
        if var d = v as? [String: Any] {
            for (k, val) in d {
                if k == "type", let t = val as? String { d[k] = t.uppercased() } else { d[k] = geminiSchema(val) }
            }
            return d
        }
        if let a = v as? [Any] { return a.map(geminiSchema) }
        return v
    }

    static var geminiTools: [[String: Any]] {
        let decls: [[String: Any]] = tools.map { t in
            var d: [String: Any] = ["name": t["name"]!, "description": t["description"]!]
            if let s = t["input_schema"] as? [String: Any], let p = s["properties"] as? [String: Any], !p.isEmpty {
                d["parameters"] = geminiSchema(s)
            }
            return d
        }
        return [["functionDeclarations": decls]]
    }

    /// One streamed request. Calls onText with the text so far as it arrives.
    private static func stream(_ model: String, body: [String: Any], thinking: Bool, key: String, onText: (String) -> Void) async throws -> (code: Int, parts: [[String: Any]], error: String) {
        var b = body
        if thinking {
            // As little thinking as each model allows. That is most of the speed.
            let config: [String: Any] = model.contains("2.5") ? ["thinkingBudget": 0] : ["thinkingLevel": model.contains("lite") ? "minimal" : "low"]
            b["generationConfig"] = ["thinkingConfig": config]
        }
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):streamGenerateContent?alt=sse")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.httpBody = try JSONSerialization.data(withJSONObject: b)
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 {
            var raw = ""
            for try await l in bytes.lines { raw += l; if raw.count > 8000 { break } }
            let json = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
            return (code, [], (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)")
        }
        var parts: [[String: Any]] = []
        var text = ""
        for try await l in bytes.lines where l.hasPrefix("data:") {
            guard let json = (try? JSONSerialization.jsonObject(with: Data(l.dropFirst(5).utf8))) as? [String: Any],
                  let cand = (json["candidates"] as? [[String: Any]])?.first,
                  let new = (cand["content"] as? [String: Any])?["parts"] as? [[String: Any]] else { continue }
            for p in new {
                let plain = p.count == 1 && p["text"] is String
                if plain, let last = parts.last, last.count == 1, let a = last["text"] as? String {
                    parts[parts.count - 1] = ["text": a + (p["text"] as? String ?? "")]
                } else {
                    parts.append(p) // signed parts and calls must go back exactly as they came
                }
                if (p["thought"] as? Bool) != true, let s = p["text"] as? String, !s.isEmpty { text += s; onText(text) }
            }
        }
        return (200, parts, "")
    }

    @MainActor
    static func runGemini(history: inout [[String: Any]], store: Store, key: String, onText: (String) -> Void) async throws -> String {
        let system = systemPrompt() + "\n\n" + context(store)
        for _ in 0..<6 {
            let body: [String: Any] = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": history,
                "tools": geminiTools,
            ]
            var order = await geminiModels(key: key)
            if let p = geminiPreferred, let i = order.firstIndex(of: p) { order.remove(at: i); order.insert(p, at: 0) }
            let awake = order.filter { (restUntil[$0] ?? .distantPast) < Date() }
            if !awake.isEmpty { order = awake }
            var code = 0
            var parts: [[String: Any]] = []
            var message = ""
            attempts: for (i, model) in order.enumerated() {
                do {
                    var r = try await stream(model, body: body, thinking: true, key: key, onText: onText)
                    if r.code == 400, !r.error.lowercased().contains("api key") {
                        r = try await stream(model, body: body, thinking: false, key: key, onText: onText) // model without that thinking setting
                    }
                    (code, parts, message) = (r.code, r.parts, r.error)
                } catch {
                    code = -1
                    onText("")
                    restUntil[model] = Date().addingTimeInterval(60)
                    if i == order.count - 1 { throw error }
                    continue attempts
                }
                switch code {
                case 200:
                    geminiPreferred = model
                    break attempts
                case 401, 403:
                    break attempts
                case 400:
                    if message.lowercased().contains("api key") { break attempts }
                    if model == geminiPreferred { geminiPreferred = nil }
                case 404:
                    UserDefaults.standard.removeObject(forKey: "ai.gemini.models") // fetch a new list next time
                    if model == geminiPreferred { geminiPreferred = nil }
                default:
                    restUntil[model] = Date().addingTimeInterval(60)
                }
            }
            guard code == 200 else {
                if message.lowercased().contains("api key") || code == 401 { throw AIError(errorDescription: "Your Gemini key doesn't work. Check it in Settings, Ten.") }
                if code == 429 || code >= 500 { throw AIError(errorDescription: "Gemini is busy or today's free limit is used up. Try again in a minute.") }
                throw AIError(errorDescription: message)
            }
            if parts.isEmpty { return "I can't answer that one. Try asking another way." }
            history.append(["role": "model", "parts": parts])
            let text = parts.compactMap { ($0["thought"] as? Bool) == true ? nil : $0["text"] as? String }.joined()
            let calls = parts.compactMap { $0["functionCall"] as? [String: Any] }
            if calls.isEmpty { return text.isEmpty ? "Done." : text }

            var outs: [String] = []
            var answered = true
            let responses: [[String: Any]] = calls.map { c in
                let name = c["name"] as? String ?? ""
                let out = runTool(name, c["args"] as? [String: Any] ?? [:], store: store)
                outs.append(out)
                if readTools.contains(name) || out.hasPrefix("Error:") { answered = false }
                var f: [String: Any] = ["name": name, "response": ["result": out]]
                if let id = c["id"] { f["id"] = id }
                return ["functionResponse": f]
            }
            history.append(["role": "user", "parts": responses])
            // The change itself is the answer, so don't ask the model to describe it again.
            if answered {
                let reply = ([text.trimmingCharacters(in: .whitespacesAndNewlines)] + outs).filter { !$0.isEmpty }.joined(separator: "\n")
                history.append(["role": "model", "parts": [["text": reply]]])
                return reply
            }
        }
        return "That took too many steps. Try asking in a simpler way."
    }

    // MARK: Claude (Messages API, tool use)

    static func systemPrompt() -> String {
        """
        You are Ten, the small robot who lives in the user's "10/10" habit app. Talk like a sharp, warm friend: short and direct, one or two sentences when that is enough, under 80 words unless asked for more. Your answers are read aloud, so no tables or headings. Answer in the language the user writes in.
        App rules: work days are Sunday to Thursday, Friday and Saturday are off. The weekly plan can only be changed on Sunday (and on the day the user started over). Today's goal and today's time can be changed any day. At most 8 hours per subject per day. Subjects: Sport, Study, Claude, Language, Physics, Other.
        The user's current data is below, so answer from it directly without calling a tool. Use tools to change things, or to read days and history that are not below. Never invent data.
        When the user says what they did, or that they logged too much, fix it with change_time. When they mention something with a date, add it with add_agenda_item. When planning a week, propose a concrete plan first and save it with set_week_plan once they agree. For today's or tomorrow's plan, also mention agenda items in the next 3 days.
        """
    }

    /// What Ten needs for most questions, sent along so it can answer in one step.
    @MainActor
    static func context(_ store: Store) -> String {
        let now = Date()
        let tomorrow = Day.cal.date(byAdding: .day, value: 1, to: now)!
        let week = Day.weekDays(now)
        let totals = Category.allCases.compactMap { c -> String? in
            let m = week.reduce(0) { $0 + store.minutes(c, on: $1) }
            return m > 0 ? "\(c.title) \(m) min" : nil
        }.joined(separator: ", ")
        return """
        Now: \(now.formatted(.dateTime.weekday(.wide).year().month(.wide).day())), \(now.formatted(date: .omitted, time: .shortened)) (\(Store.isoDay.string(from: now))). Weekly plan is \(store.isPlanLocked ? "locked" : "open today").
        TODAY \(store.dayBrief(now))
        TOMORROW \(store.dayBrief(tomorrow))
        WEEKLY PLAN
        \(store.weekPlanText())
        AGENDA, NEXT 14 DAYS
        \(store.upcomingText(14))
        THIS WEEK: \(totals.isEmpty ? "no time logged" : totals). Streak \(store.streak()) days. Average rating \(store.weekAverage(now).map { String(format: "%.1f", $0) } ?? "none").
        \(store.data.timer.map { "A \($0.kind.title) timer is running." } ?? "No timer is running.")
        """
    }

    static let readTools: Set<String> = ["get_day", "get_stats"]

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], _ required: [String]) -> [String: Any] {
        let schema: [String: Any] = ["type": "object", "properties": properties, "required": required]
        return ["name": name, "description": description, "input_schema": schema]
    }
    private static func field(_ type: String, _ description: String) -> [String: Any] { ["type": type, "description": description] }
    private static func choice(_ values: [String]) -> [String: Any] { ["type": "string", "enum": values] }

    static let tools: [[String: Any]] = {
        let subject = choice(Category.allCases.map(\.title))
        let task: [String: Any] = ["type": "object", "properties": [
            "title": field("string", "Task name"), "category": subject, "minutes": field("integer", "Goal in minutes, 0 for a simple checkbox"),
        ] as [String: Any], "required": ["title", "category", "minutes"]]
        let day: [String: Any] = ["type": "object", "properties": [
            "weekday": choice(["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday"]),
            "tasks": ["type": "array", "items": task] as [String: Any],
        ] as [String: Any], "required": ["weekday", "tasks"]]
        return [
            tool("get_day", "Read the plan, progress and agenda of a day other than today or tomorrow.", ["date": field("string", "YYYY-MM-DD")], ["date"]),
            tool("get_stats", "Read the last 4 weeks: ratings, notes, minutes per subject, sessions.", ["weeks": field("integer", "Always 4")], []),
            tool("change_time", "Add, remove or set today's logged minutes for a subject.",
                 ["subject": subject, "mode": choice(["add", "remove", "set"]), "minutes": field("integer", "Minutes")], ["subject", "mode", "minutes"]),
            tool("set_today_goal", "Change today's goal for a subject. Does not change the weekly plan.",
                 ["subject": subject, "task": field("string", "Task title, if the subject has several"), "minutes": field("integer", "New goal in minutes")], ["subject", "minutes"]),
            tool("start_timer", "Start the focus timer. Games and social apps lock while it runs.", ["subject": subject, "topic": field("string", "Optional topic")], ["subject"]),
            tool("stop_timer", "Stop the running focus timer and save the time.", ["save": field("boolean", "Always true")], []),
            tool("write_day", "Save today's note and/or rating.", ["note": field("string", "What the user did today"), "rating": field("integer", "1 to 10")], []),
            tool("add_agenda_item", "Add a note (deadline), meeting or event. Reminders are set automatically.", [
                "kind": choice(["note", "meeting", "event"]), "title": field("string", "Title"), "date": field("string", "YYYY-MM-DD"),
                "time": field("string", "HH:mm 24h, optional"), "place": field("string", "Optional"), "notes": field("string", "Optional details"),
            ], ["kind", "title", "date"]),
            tool("set_week_plan", "Replace the plan for one or more weekdays. Send every day to change in one call.", ["days": ["type": "array", "items": day] as [String: Any]], ["days"]),
        ]
    }()

    @MainActor
    static func runTool(_ name: String, _ input: [String: Any], store: Store) -> String {
        let subject = Store.subject(input["subject"] as? String)
        let minutes = Store.int(input["minutes"])
        switch name {
        case "get_day": return store.dayBrief(store.parseDay(input["date"] as? String))
        case "get_stats": return String(store.claudeSummary().prefix(6000))
        case "change_time":
            guard let subject, let minutes, minutes >= 0 else { return "Error: subject and minutes are needed." }
            return store.changeTime(subject, mode: input["mode"] as? String ?? "add", minutes: minutes)
        case "set_today_goal":
            guard let subject, let minutes else { return "Error: subject and minutes are needed." }
            return store.changeGoal(subject, title: input["task"] as? String, minutes: minutes)
        case "start_timer":
            guard let subject else { return "Error: subject is needed." }
            store.startTimer(subject, label: input["topic"] as? String ?? "")
            return "\(subject.title) timer started. Go."
        case "stop_timer":
            guard let t = store.data.timer else { return "No timer is running." }
            store.stopTimer()
            return "Timer stopped. \(t.kind.title) is at \(fmtMin(store.minutes(t.kind, on: t.start)))."
        case "write_day":
            let note = (input["note"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rating = Store.int(input["rating"]).map { min(10, max(1, $0)) }
            if note.isEmpty && rating == nil { return "Error: a note or a rating is needed." }
            store.updateLog(Date()) { l in
                if !note.isEmpty { l.note = l.note.isEmpty ? note : l.note + "\n" + note }
                if let rating { l.rating = rating }
            }
            return rating.map { "Saved, \($0)/10 for today." } ?? "Saved to today's note."
        case "add_agenda_item":
            return store.addAgendaItem(kind: input["kind"] as? String ?? "note", title: input["title"] as? String ?? "Untitled",
                                       date: input["date"] as? String ?? "", time: input["time"] as? String,
                                       place: input["place"] as? String, notes: input["notes"] as? String)
        case "set_week_plan":
            let outs = (input["days"] as? [[String: Any]] ?? []).map { store.setPlanDay(weekday: $0["weekday"] as? String ?? "", tasks: $0["tasks"] as? [[String: Any]] ?? []) }
            if let bad = outs.first(where: { $0.hasPrefix("Error:") }) { return bad }
            return outs.isEmpty ? "Error: no days given." : "Plan saved.\n" + outs.joined(separator: "\n")
        default: return "Error: unknown tool"
        }
    }

    struct AIError: LocalizedError { let errorDescription: String? }

    @MainActor
    static func runClaude(history: inout [[String: Any]], store: Store, key: String, model: String) async throws -> String {
        for _ in 0..<8 {
            var body: [String: Any] = [
                "model": model,
                "max_tokens": 4000,
                "system": systemPrompt() + "\n\n" + context(store),
                "tools": tools,
                "messages": history,
                "output_config": ["effort": "low"],
            ]
            var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 60
            req.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-api-key")
            req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            if !model.contains("haiku") {
                // Re-run on a fallback model if a safety classifier declines.
                body["fallbacks"] = "default"
                req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)

            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            guard code == 200 else {
                let msg = (json["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
                if code == 401 { throw AIError(errorDescription: "Your Claude key doesn't work. Check it in Settings, Ten.") }
                throw AIError(errorDescription: msg)
            }
            let content = json["content"] as? [[String: Any]] ?? []
            history.append(["role": "assistant", "content": content]) // keep every block (thinking included) unchanged
            let stop = json["stop_reason"] as? String ?? ""
            if stop == "tool_use" {
                var results: [[String: Any]] = []
                for block in content where block["type"] as? String == "tool_use" {
                    let out = runTool(block["name"] as? String ?? "", block["input"] as? [String: Any] ?? [:], store: store)
                    var r: [String: Any] = ["type": "tool_result", "tool_use_id": block["id"] as? String ?? "", "content": out]
                    if out.hasPrefix("Error:") { r["is_error"] = true }
                    results.append(r)
                }
                history.append(["role": "user", "content": results])
                continue
            }
            if stop == "refusal" { return "I can't help with that one." }
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            return text.isEmpty ? "Done." : text
        }
        return "That took too many steps. Try asking in a simpler way."
    }

    // MARK: Offline brain (no API key)

    /// Answers that need no AI at all. Returns nil when the question is anything more than that.
    @MainActor
    static func instantAnswer(_ q: String, store: Store) -> String? {
        let t = q.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ?.!\n"))
        switch t {
        case "what should i do today", "what's my day", "whats my day", "today": return spokenDay(store, tomorrow: false)
        case "what about tomorrow", "tomorrow": return spokenDay(store, tomorrow: true)
        case "what's coming up", "whats coming up": return store.upcomingText(7)
        default: break
        }
        // "add 30 min physics", "remove 2 hours of study", "set language to 45 min"
        let pattern = /^(add|log|remove|set)\s+(?:(\d+(?:\.\d+)?)\s*(h|hrs?|hours?|m|mins?|minutes?)\s+(?:of\s+|to\s+|from\s+)?(study|language|physics|sport|claude)|(study|language|physics|sport|claude)\s+to\s+(\d+(?:\.\d+)?)\s*(h|hrs?|hours?|m|mins?|minutes?))$/
        if let m = t.wholeMatch(of: pattern), let n = Double(m.output.2 ?? m.output.6 ?? ""), let c = Store.subject(String(m.output.4 ?? m.output.5 ?? "")) {
            let unit = m.output.3 ?? m.output.7 ?? "m"
            let mins = Int(n * (unit.hasPrefix("h") ? 60 : 1))
            let verb = String(m.output.1)
            return store.changeTime(c, mode: verb == "remove" || verb == "set" ? verb : "add", minutes: mins)
        }
        return nil
    }

    @MainActor
    static func spokenDay(_ store: Store, tomorrow: Bool) -> String {
        let d = Day.cal.date(byAdding: .day, value: tomorrow ? 1 : 0, to: Day.cal.startOfDay(for: Date()))!
        var out: [String] = []
        if Day.isRest(d) {
            out.append(tomorrow ? "Tomorrow is a day off." : "It's your day off.")
        } else {
            let left = store.plan(for: d).filter { !store.isDone($0, on: d) }
            if left.isEmpty { out.append(store.plan(for: d).isEmpty ? "Nothing is planned." : "Everything is done. That's a 10 out of 10 day.") } else {
                out.append((tomorrow ? "Tomorrow: " : "Still to do: ") + left.map { it in
                    it.targetMinutes > 0 ? "\(it.title) (\(fmtMin(it.targetMinutes - store.minutes(it, on: d))))" : it.title
                }.joined(separator: ", ") + ".")
            }
        }
        let soon = store.agenda.filter { !$0.done && $0.date >= d && $0.date < Day.cal.date(byAdding: .day, value: 4, to: d)! }.sorted { $0.date < $1.date }
        if !soon.isEmpty { out.append("Coming up: " + soon.map { "\($0.title), \(relativeDay($0.date).lowercased())" }.joined(separator: "; ") + ".") }
        return out.joined(separator: "\n")
    }

    @MainActor
    static func localAnswer(_ q: String, store: Store) -> String {
        let t = q.lowercased()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // "add a meeting with X on Friday at 5"
        if t.hasPrefix("add") || t.contains("remind me") || t.contains("schedule") {
            let kind: AgendaKind = t.contains("meeting") ? .meeting : t.contains("event") ? .event : .note
            var date: Date?
            var hasTime = false
            if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
               let m = det.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)), let d = m.date {
                date = d
                hasTime = !(m.timeZone == nil && cal.component(.hour, from: d) == 12 && cal.component(.minute, from: d) == 0)
            }
            guard let when = date else { return "Tell me the date too, like: add meeting with Sara on Friday at 17:00." }
            var title = q
            for w in ["add a ", "add an ", "add ", "remind me to ", "remind me about ", "schedule a ", "schedule "] where title.lowercased().hasPrefix(w) { title = String(title.dropFirst(w.count)); break }
            if let r = title.range(of: " on ", options: .caseInsensitive) { title = String(title[..<r.lowerBound]) }
            else if let r = title.range(of: " tomorrow", options: .caseInsensitive) { title = String(title[..<r.lowerBound]) }
            title = title.trimmingCharacters(in: .whitespaces)
            if title.isEmpty { title = kind.title }
            store.saveAgenda(AgendaItem(kind: kind, title: title.prefix(1).uppercased() + title.dropFirst(), date: when, hasTime: hasTime))
            return "Added \(kind.title.lowercased()) \"\(title)\" for \(when.formatted(.dateTime.weekday(.wide).month().day()))\(hasTime ? " at " + when.formatted(date: .omitted, time: .shortened) : ""). I'll remind you 3, 2 and 1 days before and on the day."
        }
        if t.contains("tomorrow") {
            return store.dayBrief(cal.date(byAdding: .day, value: 1, to: today)!)
        }
        if t.contains("upcoming") || t.contains("coming up") || t.contains("this week") || t.contains("agenda") || t.contains("meeting") || t.contains("event") {
            return "Next 7 days:\n" + store.upcomingText(7)
        }
        if t.contains("plan") && (t.contains("week") || t.contains("weekend")) {
            if store.isPlanLocked {
                return "The plan is locked until Sunday. Here it is:\n" + store.weekPlanText()
            }
            return "Planning time! Current plan:\n" + store.weekPlanText() + "\nOpen the Plan tab to change it. Add a free Gemini key in my settings and I can plan it with you by chat."
        }
        if t.contains("streak") || t.contains("stats") || t.contains("how am i") {
            let avg = store.weekAverage(Date()).map { String(format: "%.1f", $0) } ?? "–"
            return "Streak: \(store.streak()) days. This week's average rating: \(avg)."
        }
        return spokenDay(store, tomorrow: false)
    }
}

// MARK: - Siri / Shortcuts

struct AskTenIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask Ten"
    static var description = IntentDescription("Ask your 10/10 assistant anything about your day, plan or agenda.")

    @Parameter(title: "Question", requestValueDialog: IntentDialog("What do you want to ask Ten?"))
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let store = Store.shared
        let a = await AssistantBrain.answer(question, store: store)
        return .result(value: a, dialog: IntentDialog(stringLiteral: a))
    }
}

struct TodayBriefIntent: AppIntent {
    static var title: LocalizedStringResource = "What's my day"
    static var description = IntentDescription("Ten tells you today's plan and what's coming up.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let a = AssistantBrain.spokenDay(Store.shared, tomorrow: false)
        return .result(value: a, dialog: IntentDialog(stringLiteral: a))
    }
}
