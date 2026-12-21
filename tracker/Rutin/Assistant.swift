import SwiftUI
import AVFoundation
import AppIntents

// MARK: - Robot avatar

struct RobotFace: View {
    var size: CGFloat = 46
    var thinking = false
    @State private var blink = false
    @State private var glow = false

    var body: some View {
        ZStack {
            // antenna
            VStack(spacing: 0) {
                Circle().fill(Theme.pink).frame(width: size * 0.13, height: size * 0.13)
                    .shadow(color: Theme.pink, radius: glow ? 6 : 2)
                Rectangle().fill(Color(hex: 0x5A0016)).frame(width: max(1.5, size * 0.04), height: size * 0.14)
            }
            .offset(y: -size * 0.47)
            // head
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x9B1030), Theme.maroon, Color(hex: 0x2A0009)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).stroke(Theme.pink.opacity(0.55), lineWidth: max(1, size * 0.025)))
                .frame(width: size, height: size * 0.8)
            // ears
            HStack { Capsule().fill(Color(hex: 0x5A0016)).frame(width: size * 0.07, height: size * 0.26); Spacer(); Capsule().fill(Color(hex: 0x5A0016)).frame(width: size * 0.07, height: size * 0.26) }
                .frame(width: size * 1.12)
            // visor + eyes
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(Color.black)
                .frame(width: size * 0.74, height: size * 0.38)
                .overlay(
                    HStack(spacing: size * 0.16) {
                        eye
                        eye
                    }
                )
                .offset(y: -size * 0.02)
        }
        .frame(width: size * 1.15, height: size * 1.1)
        .offset(y: size * 0.06)
        .shadow(color: Theme.maroon.opacity(0.9), radius: size * 0.2)
        .task {
            withAnimation(.easeInOut(duration: 1.4).repeatForever()) { glow = true }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64.random(in: 2_200_000_000...4_200_000_000))
                withAnimation(.easeInOut(duration: 0.08)) { blink = true }
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.easeInOut(duration: 0.08)) { blink = false }
            }
        }
    }

    var eye: some View {
        Capsule()
            .fill(Theme.pink)
            .frame(width: size * 0.13, height: blink ? max(1.5, size * 0.03) : (thinking ? size * 0.07 : size * 0.17))
            .shadow(color: Theme.pink, radius: size * 0.08)
    }
}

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
            s += "Weekend, no plan. "
            s += "Plan for next week can be edited today.\n"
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
        return "Added \(k.title.lowercased()) '\(title)' on \(date)\(hasTime ? " at \(time!)" : ""). Reminders set for 3, 2, 1 days before and on the day."
    }

    func setPlanDay(weekday: String, tasks: [[String: Any]]) -> String {
        if isPlanLocked { return "Error: the plan is locked from Sunday to Thursday. It can only be changed on Friday or Saturday." }
        guard let wd = (1...7).first(where: { Day.name($0).lowercased() == weekday.lowercased() }), Day.order.contains(wd) else {
            return "Error: weekday must be Sunday, Monday, Tuesday, Wednesday or Thursday."
        }
        let items: [PlanItem] = tasks.compactMap { t in
            guard let title = t["title"] as? String else { return nil }
            let cat = Category.allCases.first { $0.title.lowercased() == (t["category"] as? String ?? "").lowercased() } ?? .other
            let mins = (t["minutes"] as? Int) ?? Int((t["minutes"] as? Double) ?? 0)
            return PlanItem(title: title, category: cat, targetMinutes: max(0, min(420, mins)))
        }
        data.program[String(wd)] = items
        return "Saved \(Day.name(wd)): \(items.map(\.title).joined(separator: ", "))."
    }
}

// MARK: - Brain

struct ChatLine: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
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

    /// Asks Google which Flash models this key can use (cached for a day). Lite (fastest) first, newest first.
    static func geminiModels(key: String) async -> [String] {
        let d = UserDefaults.standard
        if let cached = d.stringArray(forKey: "ai.gemini.models"), !cached.isEmpty,
           let t = d.object(forKey: "ai.gemini.modelsAt") as? Date, Date().timeIntervalSince(t) < 86400 {
            return cached
        }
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
        thinking = true
        let reply: String
        if Self.provider == "gemini" {
            var h = gHistory
            h.append(["role": "user", "parts": [["text": t]]])
            if h.count > 40 {
                h = Array(h.suffix(20))
                while let f = h.first, (f["role"] as? String) != "user" || ((f["parts"] as? [[String: Any]])?.first?["text"] == nil) { h.removeFirst() }
            }
            do {
                reply = try await Self.runGemini(history: &h, store: store, key: geminiKey)
                gHistory = h
            } catch {
                reply = "⚠️ \(error.localizedDescription)"
            }
        } else if hasAI {
            var h = history
            h.append(["role": "user", "content": t])
            if h.count > 40 {
                h = Array(h.suffix(20))
                while let f = h.first, (f["role"] as? String) != "user" || !(f["content"] is String) { h.removeFirst() }
            }
            do {
                reply = try await Self.runClaude(history: &h, store: store, key: apiKey, model: model)
                history = h
            } catch {
                reply = "⚠️ \(error.localizedDescription)"
            }
        } else {
            reply = Self.localAnswer(t, store: store)
        }
        thinking = false
        lines.append(ChatLine(fromUser: false, text: reply))
        if speak { say(reply) }
    }

    func say(_ text: String) {
        let u = AVSpeechUtterance(string: text.replacingOccurrences(of: "*", with: ""))
        u.voice = AVSpeechSynthesisVoice(language: "en-US")
        u.rate = 0.52
        synth.stopSpeaking(at: .immediate)
        synth.speak(u)
    }

    /// One-shot answer (used by Siri).
    static func answer(_ q: String, store: Store) async -> String {
        if provider == "gemini" {
            var g: [[String: Any]] = [["role": "user", "parts": [["text": q]]]]
            do { return try await runGemini(history: &g, store: store, key: UserDefaults.standard.string(forKey: "ai.gemini") ?? "") }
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

    @MainActor
    static func runGemini(history: inout [[String: Any]], store: Store, key: String) async throws -> String {
        for _ in 0..<8 {
            let body: [String: Any] = [
                "systemInstruction": ["parts": [["text": systemPrompt()]]],
                "contents": history,
                "tools": geminiTools,
            ]
            var code = 0
            var json: [String: Any] = [:]
            // Try each free model; retry busy (503/500) and rate-limited (429) answers on the next one.
            var order = await geminiModels(key: key)
            if let p = geminiPreferred, let i = order.firstIndex(of: p) { order.remove(at: i); order.insert(p, at: 0) }
            attempts: for (i, model) in order.enumerated() {
                var b = body
                if model == "gemini-2.5-flash" { b["generationConfig"] = ["thinkingConfig": ["thinkingBudget": 0]] } // no slow thinking
                let payload = try JSONSerialization.data(withJSONObject: b)
                var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
                req.httpMethod = "POST"
                req.timeoutInterval = 20
                req.setValue(key.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "x-goog-api-key")
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                req.httpBody = payload
                do {
                    let (data, resp) = try await URLSession.shared.data(for: req)
                    code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                } catch {
                    code = -1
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
                    let m = ((json["error"] as? [String: Any])?["message"] as? String ?? "").lowercased()
                    if m.contains("api key") { break attempts }
                    if model == geminiPreferred { geminiPreferred = nil }
                    UserDefaults.standard.removeObject(forKey: "ai.gemini.modelsAt") // refresh list next time
                    continue attempts
                default:
                    if code == 404 { UserDefaults.standard.removeObject(forKey: "ai.gemini.modelsAt") }
                    try? await Task.sleep(nanoseconds: 300_000_000)
                    continue attempts
                }
            }
            guard code == 200 else {
                let msg = (json["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
                if code == 400 && msg.lowercased().contains("api key") { throw AIError(errorDescription: "Gemini key is wrong. Check it in Ten's settings.") }
                if code == 429 || code == 503 || code == 500 { throw AIError(errorDescription: "Gemini is busy or the free limit is reached. Try again in a minute.") }
                throw AIError(errorDescription: msg)
            }
            guard let cand = (json["candidates"] as? [[String: Any]])?.first,
                  let content = cand["content"] as? [String: Any] else {
                return "Beep. I can't answer that one."
            }
            let parts = content["parts"] as? [[String: Any]] ?? []
            history.append(["role": "model", "parts": parts]) // keep parts unchanged (thought signatures)
            let calls = parts.compactMap { $0["functionCall"] as? [String: Any] }
            if !calls.isEmpty {
                let responses: [[String: Any]] = calls.map { c in
                    let name = c["name"] as? String ?? ""
                    let out = runTool(name, c["args"] as? [String: Any] ?? [:], store: store)
                    return ["functionResponse": ["name": name, "response": ["result": out]]]
                }
                history.append(["role": "user", "parts": responses])
                continue
            }
            let text = parts.compactMap { ($0["thought"] as? Bool) == true ? nil : $0["text"] as? String }.joined(separator: "\n")
            return text.isEmpty ? "Done." : text
        }
        return "That took too many steps. Try asking in a simpler way."
    }

    // MARK: Claude (Messages API, tool use)

    static func systemPrompt() -> String {
        let now = Date()
        return """
        You are Ten, the small maroon robot assistant inside the user's "10/10" habit app. Talk like a friendly, slightly robotic coach: short, warm, direct. Answers are often read aloud, so keep them under about 80 words unless asked for more, and avoid tables.
        Today is \(now.formatted(.dateTime.weekday(.wide).year().month(.wide).day())), local time \(now.formatted(date: .omitted, time: .shortened)), date \(Store.isoDay.string(from: now)).
        App rules: work days are Sunday to Thursday; Friday and Saturday are the weekend (no plan). The weekly plan can only be changed on Friday or Saturday and is locked Sunday to Thursday. Agenda items (notes, meetings, events) can be added any day. Study, Language and Physics have focus timers; max 7 hours per subject per day.
        When asked what to do today (or tomorrow), also mention notes, meetings and events in the next 3 days so the user can get ready for them.
        Use the tools to read the user's real data before answering questions about their day, plan or agenda. When the user wants to plan the week on a weekend, ask what they want to focus on, propose a concrete Sunday to Thursday plan, and save it with set_plan_day once they agree. When they mention a meeting, event, deadline or note with a date, add it with add_agenda_item. Never invent data.
        """
    }

    static let tools: [[String: Any]] = [
        ["name": "get_day", "description": "Get the plan tasks with progress, agenda items, and upcoming items for one day.",
         "input_schema": ["type": "object", "properties": ["date": ["type": "string", "description": "YYYY-MM-DD, or 'today' / 'tomorrow'"]], "required": ["date"]]],
        ["name": "get_week_plan", "description": "Get the weekly plan (Sunday to Thursday tasks with target minutes).",
         "input_schema": ["type": "object", "properties": [String: Any]()]],
        ["name": "get_upcoming", "description": "List undone notes, meetings and events in the next N days.",
         "input_schema": ["type": "object", "properties": ["days": ["type": "integer", "description": "How many days ahead, e.g. 7"]], "required": ["days"]]],
        ["name": "get_stats", "description": "Get a summary of the last 4 weeks: ratings, minutes per category, streak, sessions.",
         "input_schema": ["type": "object", "properties": [String: Any]()]],
        ["name": "add_agenda_item", "description": "Add a note (deadline), meeting or event. Reminders are scheduled automatically.",
         "input_schema": ["type": "object", "properties": [
            "kind": ["type": "string", "enum": ["note", "meeting", "event"]],
            "title": ["type": "string"],
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "time": ["type": "string", "description": "HH:mm 24h, optional"],
            "place": ["type": "string", "description": "optional"],
            "notes": ["type": "string", "description": "optional details"],
         ], "required": ["kind", "title", "date"]]],
        ["name": "set_plan_day", "description": "Replace the plan for one weekday (Sunday to Thursday). Only works on Friday or Saturday.",
         "input_schema": ["type": "object", "properties": [
            "weekday": ["type": "string", "enum": ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday"]],
            "tasks": ["type": "array", "items": ["type": "object", "properties": [
                "title": ["type": "string"],
                "category": ["type": "string", "enum": ["Sport", "Study", "Claude", "Language", "Physics", "Other"]],
                "minutes": ["type": "integer", "description": "Target minutes, 0 for a simple checkbox"],
            ], "required": ["title", "category", "minutes"]]],
         ], "required": ["weekday", "tasks"]]],
    ]

    @MainActor
    static func runTool(_ name: String, _ input: [String: Any], store: Store) -> String {
        switch name {
        case "get_day": return store.dayBrief(store.parseDay(input["date"] as? String))
        case "get_week_plan": return store.weekPlanText()
        case "get_upcoming": return store.upcomingText((input["days"] as? Int) ?? 7)
        case "get_stats": return String(store.claudeSummary().prefix(6000))
        case "add_agenda_item":
            return store.addAgendaItem(kind: input["kind"] as? String ?? "note", title: input["title"] as? String ?? "Untitled",
                                       date: input["date"] as? String ?? "", time: input["time"] as? String,
                                       place: input["place"] as? String, notes: input["notes"] as? String)
        case "set_plan_day":
            return store.setPlanDay(weekday: input["weekday"] as? String ?? "", tasks: input["tasks"] as? [[String: Any]] ?? [])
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
                "system": systemPrompt(),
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
                if code == 401 { throw AIError(errorDescription: "API key is wrong. Check it in assistant settings.") }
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
            if stop == "refusal" { return "Beep. I can't help with that one." }
            let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
            return text.isEmpty ? "Done." : text
        }
        return "That took too many steps. Try asking in a simpler way."
    }

    // MARK: Offline brain (no API key)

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
            guard let when = date else { return "Beep. Tell me the date too, like: add meeting with Sara on Friday at 17:00." }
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
                return "The plan is locked until Friday. Here it is:\n" + store.weekPlanText()
            }
            return "Planning time! Current plan:\n" + store.weekPlanText() + "\nOpen the Plan tab to change it. Add a Claude API key in my settings and I can plan it with you by chat."
        }
        if t.contains("streak") || t.contains("stats") || t.contains("how am i") {
            let avg = store.weekAverage(Date()).map { String(format: "%.1f", $0) } ?? "–"
            return "Streak: \(store.streak()) days. This week's average rating: \(avg)."
        }
        // default: today
        var s = store.dayBrief(today)
        let undone = store.plan(for: today).filter { !store.isDone($0, on: today) }
        if let next = undone.first { s += "Next up: \(next.title). You got this." }
        else if !Day.isRest(today) { s += "Everything's done. 10/10 day! 🔥" }
        return s
    }
}

// MARK: - Chat UI

struct AssistantView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var brain = AssistantBrain.shared
    @Environment(\.dismiss) var dismiss
    @State private var input = ""
    @State private var showSettings = false
    @FocusState private var focused: Bool

    var suggestions: [String] {
        var s = ["What should I do today?", "What's coming up?", "What about tomorrow?"]
        if !store.isPlanLocked { s.insert("Plan my week with me", at: 0) }
        s.append("Add a meeting…")
        return s
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(spacing: 12) {
                                VStack(spacing: 8) {
                                    RobotFace(size: 70, thinking: brain.thinking).padding(.top, 20)
                                    Text("TEN").font(.system(size: 20, weight: .heavy, design: .monospaced)).tracking(4).foregroundStyle(Theme.accent)
                                    Text(brain.hasAI ? "Online · \(brain.providerName)" : "Offline mode · add a free key for full AI")
                                        .font(.caption.monospaced()).foregroundStyle(.secondary)
                                }.padding(.bottom, 8)

                                if brain.lines.isEmpty {
                                    bubble(ChatLine(fromUser: false, text: "Beep boop. I'm Ten. Ask me what to do today, what's coming up, or tell me about a meeting and I'll remember it."))
                                }
                                ForEach(brain.lines) { bubble($0).id($0.id) }
                                if brain.thinking {
                                    HStack { TypingDots(); Spacer() }.id("typing")
                                }
                            }
                            .padding(16)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: brain.lines) { _, l in withAnimation { proxy.scrollTo(l.last?.id, anchor: .bottom) } }
                        .onChange(of: brain.thinking) { _, t in if t { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } } }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(suggestions, id: \.self) { s in
                                Button {
                                    if s.hasSuffix("…") { input = "Add meeting with  on "; focused = true }
                                    else { go(s) }
                                } label: { Chip(text: s) }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 16)
                    }.padding(.vertical, 8)

                    HStack(spacing: 10) {
                        TextField("Talk to Ten…", text: $input, axis: .vertical)
                            .lineLimit(1...4)
                            .focused($focused)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                            .overlay(Capsule().stroke(Theme.maroon, lineWidth: 1))
                            .onSubmit { go(input) }
                        Button { go(input) } label: {
                            Image(systemName: "arrow.up").font(.headline.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 42, height: 42).background(Circle().fill(Theme.accent))
                        }
                        .buttonStyle(.plain)
                        .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || brain.thinking)
                    }
                    .padding(.horizontal, 16).padding(.bottom, 10)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New chat", systemImage: "arrow.counterclockwise") { brain.reset() }
                        Toggle("Speak replies", isOn: $brain.speak)
                        Button("Settings", systemImage: "gearshape") { showSettings = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showSettings) { AssistantSettings() }
        }
        .preferredColorScheme(.dark)
    }

    func go(_ text: String) {
        let t = text
        input = ""
        Task { await brain.send(t, store: store) }
    }

    func bubble(_ l: ChatLine) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if l.fromUser { Spacer(minLength: 40) } else { RobotFace(size: 22) }
            Text(LocalizedStringKey(l.text))
                .font(.subheadline)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(l.fromUser ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.07)))
                )
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(l.fromUser ? Color.clear : Theme.maroon.opacity(0.8), lineWidth: 1))
                .textSelection(.enabled)
            if !l.fromUser { Spacer(minLength: 30) }
        }
    }
}

struct TypingDots: View {
    @State private var on = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle().fill(Theme.pink).frame(width: 7, height: 7)
                    .opacity(on ? 1 : 0.3)
                    .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.15), value: on)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .onAppear { on = true }
    }
}

struct AssistantSettings: View {
    @ObservedObject var brain = AssistantBrain.shared
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Without a key, Ten works offline: today's plan, what's coming up, and adding meetings or events. With a free Gemini key, Ten becomes a real AI agent that can chat and plan your week with you.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        SectionTitle(text: "Gemini API key (free)")
                        SecureField("AIza…", text: $brain.geminiKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        Text("Free at aistudio.google.com → Get API key. Used first when set.").font(.caption).foregroundStyle(.secondary)
                        SectionTitle(text: "Claude API key (paid, optional)")
                        SecureField("sk-ant-…", text: $brain.apiKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(12).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
                        Text("Get one at console.anthropic.com → API keys. Usage is billed by Anthropic.").font(.caption).foregroundStyle(.secondary)
                        SectionTitle(text: "Model")
                        ForEach(AssistantBrain.models, id: \.0) { m in
                            Button { brain.model = m.0 } label: {
                                HStack {
                                    Text(m.1).foregroundStyle(.white)
                                    Spacer()
                                    if brain.model == m.0 { Image(systemName: "checkmark").foregroundStyle(Theme.pink) }
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(brain.model == m.0 ? 0.12 : 0.05)))
                            }.buttonStyle(.plain)
                        }
                        Toggle("Speak replies out loud", isOn: $brain.speak).padding(.top, 6)
                        SectionTitle(text: "Talk without opening the app")
                        Text("Say \"Hey Siri, ask 10/10\" and then your question, or \"Hey Siri, what's my day in 10/10\".").font(.subheadline).foregroundStyle(.secondary)
                    }.padding(18)
                }
            }
            .navigationTitle("Ten settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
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
        let store = Store()
        let a = await AssistantBrain.answer(question, store: store)
        return .result(value: a, dialog: IntentDialog(stringLiteral: a))
    }
}

struct TodayBriefIntent: AppIntent {
    static var title: LocalizedStringResource = "What's my day"
    static var description = IntentDescription("Ten tells you today's plan and what's coming up.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let a = AssistantBrain.localAnswer("today", store: Store())
        return .result(value: a, dialog: IntentDialog(stringLiteral: a))
    }
}
