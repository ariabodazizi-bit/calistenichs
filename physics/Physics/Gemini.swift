import Foundation

struct AIError: LocalizedError {
    let errorDescription: String?
    init(_ s: String) { errorDescription = s }
}

/// Free Gemini API. Every call returns JSON in a given shape.
enum Gemini {
    static var key: String {
        get { UserDefaults.standard.string(forKey: "gemini.key") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "gemini.key") }
    }
    /// Tests put canned answers here. Gets the task name and the prompt.
    static var mock: ((String, String) throws -> String)?

    static let fallback = ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-flash-latest", "gemini-3.5-flash-lite"]
    // Two solutions run at the same time, so shared state is locked.
    private static let lock = NSLock()
    private static var restUntil: [String: Date] = [:]
    private static func rest(_ m: String, _ seconds: Double) { lock.withLock { restUntil[m] = Date().addingTimeInterval(seconds) } }
    private static func isResting(_ m: String) -> Bool { lock.withLock { (restUntil[m] ?? .distantPast) > Date() } }

    /// Free models, strongest first: solving right matters more than speed.
    static func rank(_ names: [String]) -> [String] {
        let bad = ["image", "tts", "audio", "live", "embedding", "exp", "vision", "robotics", "computer", "8b", "native", "2.0", "2.5", "1.5"]
        func version(_ n: String) -> Double { let p = n.split(separator: "-"); return p.count > 1 ? Double(p[1]) ?? 0 : 0 }
        return names.filter { n in n.hasPrefix("gemini") && n.contains("flash") && !bad.contains { n.contains($0) } }
            .sorted { a, b in
                if a.contains("lite") != b.contains("lite") { return b.contains("lite") }
                if a.contains("preview") != b.contains("preview") { return b.contains("preview") }
                return version(a) > version(b)
            }
    }

    static func models(refresh: Bool = false, using other: String? = nil) async throws -> [String] {
        let d = UserDefaults.standard
        if !refresh, let c = d.stringArray(forKey: "gemini.models"), !c.isEmpty,
           Date().timeIntervalSince(d.object(forKey: "gemini.modelsAt") as? Date ?? .distantPast) < 86400 { return c }
        var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
        req.timeoutInterval = 12
        req.setValue(other?.trimmingCharacters(in: .whitespacesAndNewlines) ?? key, forHTTPHeaderField: "x-goog-api-key")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if [400, 401, 403].contains(code) { throw badKey }
        let names = (json?["models"] as? [[String: Any]] ?? []).compactMap { m -> String? in
            guard (m["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true else { return nil }
            return (m["name"] as? String)?.replacingOccurrences(of: "models/", with: "")
        }
        let list = Array(rank(names).prefix(7))
        guard !list.isEmpty else { return fallback }
        d.set(list, forKey: "gemini.models"); d.set(Date(), forKey: "gemini.modelsAt")
        return list
    }

    static let badKey = AIError("Your Gemini key doesn't work. Check it in Settings.")

    private enum Outcome<T> { case value(T, String), failed(String), fatal(Error), slow }

    /// Asks the strongest free model. When it is busy the next one takes over, and when it is slow the next one starts
    /// next to it and the first good answer wins. `second` starts with another model, to get an independent solution.
    static func ask<T: Decodable>(_ type: T.Type, task: String, prompt: String, image: Data? = nil, schema: [String: Any],
                                  thinking: String, second: Bool = false) async throws -> (T, String) {
        if let mock { return (try JSONDecoder().decode(T.self, from: Data(lock.withLock { try mock(task, prompt) }.utf8)), "mock") }
        guard !key.isEmpty else { throw AIError("Add your free Gemini key in Settings first.") }
        let all = try await models()
        var order = all.filter { !isResting($0) }
        if order.isEmpty { order = all }
        // Copying text needs no deep thinking: the small, quick models go first.
        let quick = thinking == "minimal"
        if quick { order = order.filter { $0.contains("lite") } + order.filter { !$0.contains("lite") } }
        if second, order.count > 1, !order[1].contains("lite") { order.swapAt(0, 1) }

        var parts: [[String: Any]] = [["text": prompt]]
        if let image { parts.insert(["inlineData": ["mimeType": "image/jpeg", "data": image.base64EncodedString()]], at: 0) }
        var config: [String: Any] = ["responseMimeType": "application/json", "responseJsonSchema": schema]
        let contents: [[String: Any]] = [["role": "user", "parts": parts]]
        let plain = try JSONSerialization.data(withJSONObject: ["contents": contents, "generationConfig": config])
        config["thinkingConfig"] = ["thinkingLevel": thinking]
        let body = try JSONSerialization.data(withJSONObject: ["contents": contents, "generationConfig": config])
        config["thinkingConfig"] = ["thinkingLevel": "low"]
        let bigBody = quick ? try JSONSerialization.data(withJSONObject: ["contents": contents, "generationConfig": config]) : body // the big ones can't think that little
        let patience: Double = thinking == "high" ? 30 : thinking == "medium" ? 18 : quick ? 5 : 8

        return try await withThrowingTaskGroup(of: Outcome<T>.self) { group in
            defer { group.cancelAll() }
            var next = 0, running = 0
            func start() {
                guard next < order.count else { return }
                let model = order[next]
                next += 1; running += 1
                group.addTask { await attempt(T.self, model, body: model.contains("lite") ? body : bigBody, plain: plain, timeout: quick ? 30 : 100) }
                group.addTask { try? await Task.sleep(for: .seconds(patience)); return .slow }
            }
            start()
            var last = "Gemini didn't answer. Try again in a minute."
            while let o = try await group.next() {
                try Task.checkCancellation()
                switch o {
                case .value(let v, let m): return (v, m)
                case .fatal(let e): throw e
                case .slow: if running < 3 { start() }
                case .failed(let why):
                    last = why; running -= 1
                    if next < order.count { start() } else if running == 0 { throw AIError(last) }
                }
            }
            throw AIError(last)
        }
    }

    private static func attempt<T: Decodable>(_ type: T.Type, _ model: String, body: Data, plain: Data, timeout: Double) async -> Outcome<T> {
        var why = ""
        for data in [body, plain] {
            var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
            req.httpMethod = "POST"
            req.timeoutInterval = timeout
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = data
            let raw: Data, resp: URLResponse
            do { (raw, resp) = try await URLSession.shared.data(for: req) } catch {
                switch (error as? URLError)?.code {
                case .cancelled?: return .fatal(CancellationError())
                case .timedOut?: rest(model, 120); return .failed("Gemini took too long. Try again.")
                case .notConnectedToInternet?: return .fatal(AIError("You're offline. The problem is saved, so you can solve it later."))
                default: return .fatal(AIError("The connection dropped. Try again."))
                }
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
            if code == 200 {
                if let v: T = parse(json) { return .value(v, model) }
                return .failed("Gemini gave an answer the app couldn't read. Try again.")
            }
            let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
            if code == 401 || msg.lowercased().contains("api key") { return .fatal(badKey) }
            if code == 400 { why = "Gemini refused the request: \(msg)"; continue } // maybe no such thinking level
            if code == 404 { UserDefaults.standard.removeObject(forKey: "gemini.models") }
            if code == 429 {
                rest(model, String(decoding: raw, as: UTF8.self).contains("PerDay") ? 1800 : 60)
                return .failed("Today's free Gemini limit may be used up. Try again in a minute, or tomorrow.")
            }
            if code >= 500 { rest(model, 60); return .failed("Gemini is busy. Try again in a minute.") }
            return .failed(msg)
        }
        return .failed(why)
    }

    /// Chat: plain text that appears while it is written.
    static func talk(_ lines: [ChatLine], system: String, onText: @MainActor (String) -> Void) async throws -> String {
        if let mock { let t = try mock("chat", system + "\n" + (lines.last?.text ?? "")); await onText(t); return t }
        guard !key.isEmpty else { throw AIError("Add your free Gemini key in Settings first.") }
        let all = try await models()
        var order = all.filter { !isResting($0) }
        if order.isEmpty { order = all }
        let contents = lines.map { ["role": $0.mine ? "user" : "model", "parts": [["text": $0.text]]] as [String: Any] }
        var last = "Ten didn't answer. Try again in a minute."
        for model in order {
            for thinking in [model.contains("lite") ? "medium" : "low", nil] {
                var body: [String: Any] = ["systemInstruction": ["parts": [["text": system]]], "contents": contents]
                if let thinking { body["generationConfig"] = ["thinkingConfig": ["thinkingLevel": thinking]] }
                var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):streamGenerateContent?alt=sse")!)
                req.httpMethod = "POST"
                req.timeoutInterval = 15 // without any new text
                req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                do {
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    if code == 200 {
                        var text = ""
                        for try await l in bytes.lines where l.hasPrefix("data:") {
                            guard let j = (try? JSONSerialization.jsonObject(with: Data(l.dropFirst(5).utf8))) as? [String: Any],
                                  let c = (j["candidates"] as? [[String: Any]])?.first,
                                  let ps = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] else { continue }
                            text += ps.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
                            if !text.isEmpty { await onText(tidy(text)) }
                        }
                        if !text.isEmpty { return tidy(text) }
                        break
                    }
                    var raw = ""
                    for try await l in bytes.lines { raw += l; if raw.count > 8000 { break } }
                    if code == 401 || raw.lowercased().contains("api key") { throw badKey }
                    if code == 400 { continue }
                    if code == 404 { UserDefaults.standard.removeObject(forKey: "gemini.models") }
                    rest(model, raw.contains("PerDay") ? 1800 : 60)
                    last = code == 429 ? "Today's free Gemini limit may be used up. Try again in a minute, or tomorrow." : "Gemini is busy. Try again in a minute."
                } catch let e as URLError {
                    if e.code == .cancelled { throw CancellationError() }
                    if e.code == .notConnectedToInternet { throw AIError("You're offline.") }
                    if e.code == .timedOut { rest(model, 60) }
                    last = "The connection dropped. Try again."
                }
                break
            }
        }
        throw AIError(last)
    }

    private static func tidy(_ s: String) -> String { clean(s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "```", with: "")) }

    static func parse<T: Decodable>(_ json: [String: Any]?) -> T? {
        guard let c = (json?["candidates"] as? [[String: Any]])?.first,
              let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] else { return nil }
        var s = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        if let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b { s = String(s[a...b]) }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }
}
