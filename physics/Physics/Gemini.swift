import Foundation

struct AIError: LocalizedError {
    let errorDescription: String?
    /// What really happened with each model, to show under the message.
    var details = ""
    init(_ s: String, details: String = "") { errorDescription = s; self.details = details }
}

/// Watches how much of a photo has been sent, to tell a slow connection from a slow Gemini.
final class Upload: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private static let lock = NSLock()
    private static var last: [String: String] = [:]
    let model: String
    private let began = Date()
    init(_ model: String) { self.model = model; super.init(); set("nothing sent yet") }
    private func set(_ s: String) { Self.lock.withLock { Self.last[model] = s } }
    var state: String { Self.lock.withLock { Self.last[model] ?? "" } }
    static func report() -> String { lock.withLock { last.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "\n") } }
    static func clear() { lock.withLock { last = [:] } }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        let s = Int(Date().timeIntervalSince(began))
        set(totalBytesSent >= totalBytesExpectedToSend ? "all sent after \(s) s" : "\(totalBytesSent / 1000) of \(totalBytesExpectedToSend / 1000) KB sent after \(s) s")
    }
}

/// Free Gemini API. Every call returns JSON in a given shape.
enum Gemini {
    static var key: String {
        get { UserDefaults.standard.string(forKey: "gemini.key") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "gemini.key"); forgetLimits() }
    }
    /// Tests put canned answers here. Gets the task name and the prompt.
    static var mock: ((String, String) throws -> String)?

    // Two solutions run at the same time, so shared state is locked.
    private static let lock = NSLock()
    /// Busy or slow models, skipped for a moment.
    private static var restUntil: [String: Date] = [:]
    /// Models whose free limit is used up, until the time Google gave. Kept when the app closes.
    private static var limited: [String: Date] = (UserDefaults.standard.dictionary(forKey: "gemini.limited") as? [String: Date]) ?? [:]
    private static func rest(_ m: String, _ seconds: Double) { lock.withLock { restUntil[m] = Date().addingTimeInterval(seconds) } }
    private static func isResting(_ m: String) -> Bool { lock.withLock { (restUntil[m] ?? .distantPast) > Date() } }
    private static func limit(_ m: String, _ seconds: Double) { lock.withLock { limited[m] = Date().addingTimeInterval(seconds); UserDefaults.standard.set(limited, forKey: "gemini.limited") } }
    private static func limitEnd(_ m: String) -> Date? { lock.withLock { limited[m].flatMap { $0 > Date() ? $0 : nil } } }
    static func forgetLimits() { lock.withLock { limited = [:]; restUntil = [:]; UserDefaults.standard.removeObject(forKey: "gemini.limited") } }

    /// Free limits are per model: about 20 requests a day for the big ones, 500 for lite and far more for Gemma (late 2026).
    enum Kind { case big, lite, gemma }
    static func kind(_ m: String) -> Kind { m.hasPrefix("gemma") ? .gemma : m.contains("lite") ? .lite : .big }

    static let fallback = ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemma-4-31b-it", "gemma-4-26b-a4b-it"]

    /// Free models: the big ones, then lite, then Gemma, each newest first.
    static func rank(_ names: [String]) -> [String] {
        let bad = ["image", "tts", "audio", "live", "embedding", "exp", "vision", "robotics", "computer", "8b", "native", "omni", "cyber", "2.0", "2.5", "1.5"]
        func version(_ n: String) -> Double { let p = n.split(separator: "-"); return p.count > 1 ? Double(p[1]) ?? 0 : 0 }
        let good = names.filter { n in !bad.contains { n.contains($0) } && (n.hasPrefix("gemini") && n.contains("flash") || n.hasPrefix("gemma") && version(n) >= 4 && n.hasSuffix("-it")) }
            .sorted { a, b in
                if a.contains("preview") != b.contains("preview") { return b.contains("preview") }
                return version(a) != version(b) ? version(a) > version(b) : a.contains("31b") && !b.contains("31b")
            }
        return [(Kind.big, 4), (.lite, 3), (.gemma, 2)].flatMap { k, n -> [String] in
            let all = good.filter { kind($0) == k }
            let named = all.filter { version($0) > 0 } // "-latest" is another name for one of these and shares its limit
            return Array((named.isEmpty ? all : named).prefix(n))
        }
    }

    /// The scarce big models are for solving only. Everything else uses the ones with room.
    static func order(_ all: [String], solving: Bool) -> [String] {
        func of(_ k: Kind) -> [String] { all.filter { kind($0) == k } }
        return solving ? of(.big) + of(.lite) + of(.gemma) : of(.lite) + of(.gemma) + of(.big)
    }
    private static func usable(solving: Bool) async throws -> [String] {
        let all = order(try await models(), solving: solving), open = all.filter { limitEnd($0) == nil }
        if open.isEmpty { throw limitError(all) }
        let awake = open.filter { !isResting($0) }
        return awake.isEmpty ? open : awake
    }
    private static func level(_ thinking: String, _ m: String) -> String {
        switch kind(m) {
        case .big: thinking == "minimal" ? "low" : thinking
        case .lite: thinking
        case .gemma: ["minimal", "low"].contains(thinking) ? "minimal" : "high" // it knows only these two
        }
    }

    /// Says when it works again, from what Google sent.
    static func limitError(_ ms: [String], details: String = "") -> AIError {
        let ends = ms.compactMap(limitEnd)
        guard ends.count == ms.count, let first = ends.min() else { return AIError("Gemini is busy. Try again in a minute.", details: details) }
        let s = first.timeIntervalSinceNow
        let lines = details.isEmpty ? ms.map { m in "\(m): limit used up, back at \((limitEnd(m) ?? first).formatted(date: .omitted, time: .shortened))" }.joined(separator: "\n") : details
        if s < 600 { return AIError("Too many questions in a short time. Try again in \(max(1, Int(s.rounded(.up)))) seconds.", details: lines) }
        return AIError("Today's free Gemini requests are used up. They come back at \(first.formatted(date: .omitted, time: .shortened)).", details: lines)
    }
    /// Reads Google's limit error: per minute or per day, how many, and how long to wait.
    static func readLimit(_ json: [String: Any]?) -> (seconds: Double, note: String) {
        let e = json?["error"] as? [String: Any], ds = e?["details"] as? [[String: Any]] ?? []
        let vs = ds.compactMap { $0["violations"] as? [[String: Any]] }.flatMap { $0 }
        let ids = vs.compactMap { $0["quotaId"] as? String }
        let day = ids.contains { $0.contains("PerDay") }
        let wait = ds.compactMap { ($0["retryDelay"] as? String).flatMap { Double($0.replacingOccurrences(of: "s", with: "")) } }.max()
        var pacific = Calendar(identifier: .gregorian); pacific.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        let midnight = pacific.startOfDay(for: Date().addingTimeInterval(86400)).timeIntervalSinceNow // daily limits start again then
        let seconds = day ? max(60, (wait ?? 0) > 600 ? wait! : midnight) : min(max(wait ?? 60, 5), 600)
        let what = vs.compactMap { v in (v["quotaId"] as? String).map { "\($0) \(v["quotaValue"] as? String ?? "")" } }.joined(separator: ", ")
        return (seconds, "429 " + (what.isEmpty ? String((e?["message"] as? String ?? "").prefix(200)) : what))
    }

    static func models(refresh: Bool = false, using other: String? = nil) async throws -> [String] {
        let d = UserDefaults.standard
        if !refresh, let c = d.stringArray(forKey: "gemini.models3"), !c.isEmpty,
           Date().timeIntervalSince(d.object(forKey: "gemini.models3At") as? Date ?? .distantPast) < 86400 { return c }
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
        let list = rank(names)
        guard !list.isEmpty else { return fallback }
        d.set(list, forKey: "gemini.models3"); d.set(Date(), forKey: "gemini.models3At")
        return list
    }

    static let badKey = AIError("Your Gemini key doesn't work. Check it in Settings.")

    private enum Outcome<T> { case value(T, String), failed(String, String), fatal(Error), slow, over }

    /// Why a 200 answer has nothing usable in it, such as RECITATION when it won't copy a printed book.
    static func stop(_ json: [String: Any]?) -> String {
        if let b = (json?["promptFeedback"] as? [String: Any])?["blockReason"] as? String { return "blocked: \(b)" }
        guard let c = (json?["candidates"] as? [[String: Any]])?.first else { return "no answer inside" }
        return c["finishReason"] as? String ?? "no reason given"
    }

    /// Asks the strongest free model. When it is busy the next one takes over, and when it is slow the next one starts
    /// next to it and the first good answer wins. `second` starts with another model, to get an independent solution.
    /// `reworded` is sent instead when Gemini refuses to copy printed text word for word.
    static func ask<T: Decodable>(_ type: T.Type, task: String, prompt: String, reworded: String? = nil, image: Data? = nil, schema: [String: Any],
                                  thinking: String, second: Bool = false) async throws -> (T, String) {
        if let mock { return (try JSONDecoder().decode(T.self, from: Data(lock.withLock { try mock(task, prompt) }.utf8)), "mock") }
        guard !key.isEmpty else { throw AIError("Add your free Gemini key in Settings first.") }
        // `second` is the independent check, so it uses another family of models than the first solution.
        let solving = !second && ["solve", "explain", "weeklysolve"].contains(task)
        let order = try await usable(solving: solving)
        if image != nil { Upload.clear() }
        let quick = thinking == "minimal"

        let picture = image.map { ["inlineData": ["mimeType": "image/jpeg", "data": $0.base64EncodedString()]] as [String: Any] }
        func ask(_ text: String) -> [[String: Any]] { [["role": "user", "parts": (picture.map { [$0] } ?? []) + [["text": text]]]] }
        let form: [String: Any] = ["responseMimeType": "application/json", "responseJsonSchema": schema]
        let contents = ask(prompt)
        let plain = try JSONSerialization.data(withJSONObject: ["contents": contents, "generationConfig": form])
        let bodies = try ["minimal", "low", "medium", "high"].reduce(into: [String: Data]()) { d, l in
            d[l] = try JSONSerialization.data(withJSONObject: ["contents": contents, "generationConfig": form.merging(["thinkingConfig": ["thinkingLevel": l]]) { $1 }])
        }
        let other = try reworded.map { try JSONSerialization.data(withJSONObject: ["contents": ask($0), "generationConfig": ["responseMimeType": "application/json", "responseJsonSchema": schema]]) }
        // Last resort when it refuses the form itself: describe the shape in words.
        let shape = String(decoding: try JSONSerialization.data(withJSONObject: schema, options: .sortedKeys), as: UTF8.self)
        let bare = try JSONSerialization.data(withJSONObject: ["contents": ask(prompt + "\n\nAnswer only with JSON that fits this JSON schema:\n" + shape)])
        let patience: Double = thinking == "high" ? 40 : thinking == "medium" ? 25 : 10

        return try await withThrowingTaskGroup(of: Outcome<T>.self) { group in
            defer { group.cancelAll() }
            var next = 0, running = 0
            if image != nil { group.addTask { try? await Task.sleep(for: .seconds(quick ? 45 : 80)); return .over } }
            func start() {
                guard next < order.count else { return }
                let model = order[next]
                next += 1; running += 1
                group.addTask { await attempt(T.self, model, bodies: [bodies[level(thinking, model)] ?? plain, plain, bare], reworded: other, photo: image != nil, timeout: image != nil ? (quick ? 25 : 60) : 100) }
                group.addTask { try? await Task.sleep(for: .seconds(patience)); return .slow }
            }
            start()
            var last = "Gemini didn't answer. Try again in a minute."
            var notes = image.map { ["photo: \($0.count / 1000) KB"] } ?? []
            while let o = try await group.next() {
                try Task.checkCancellation()
                switch o {
                case .value(let v, let m): return (v, m)
                case .fatal(let e): throw e
                case .slow: if running < 2 { start() } // every extra request counts against the free limit
                case .over:
                    let sent = Upload.report()
                    throw AIError("Gemini took too long. Your connection may be slow.", details: (notes + (sent.isEmpty ? [] : [sent])).joined(separator: "\n"))
                case .failed(let why, let note):
                    last = why; running -= 1; notes.append(note)
                    if next < order.count { start() } else if running == 0 {
                        let d = notes.joined(separator: "\n")
                        throw order.allSatisfy { limitEnd($0) != nil } ? limitError(order, details: d) : AIError(last, details: d)
                    }
                }
            }
            throw AIError(last, details: notes.joined(separator: "\n"))
        }
    }

    private static func attempt<T: Decodable>(_ type: T.Type, _ model: String, bodies: [Data], reworded: Data?, photo: Bool, timeout: Double) async -> Outcome<T> {
        var why = "", queue = bodies, spare = reworded, log: [String] = []
        let began = Date()
        func note(_ s: String) -> String {
            log.append(s)
            return "\(model): \(log.joined(separator: ", then ")) (\(Int(Date().timeIntervalSince(began))) s)"
        }
        // A new session for a photo starts on plain HTTP/2. Some networks slow down big uploads over HTTP/3.
        let session = photo ? URLSession(configuration: .ephemeral) : URLSession.shared
        defer { if photo { session.finishTasksAndInvalidate() } }
        let upload = photo ? Upload(model) : nil
        while !queue.isEmpty {
            let data = queue.removeFirst()
            var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
            req.httpMethod = "POST"
            req.timeoutInterval = timeout
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = data
            let raw: Data, resp: URLResponse
            do { (raw, resp) = try await session.data(for: req, delegate: upload) } catch {
                switch (error as? URLError)?.code {
                case .cancelled?: return .fatal(CancellationError())
                case .timedOut?: rest(model, 120); return .failed("Gemini took too long. Try again.", note("no answer in time, \(upload?.state ?? "text only")"))
                case .notConnectedToInternet?: return .fatal(AIError("You're offline. The problem is saved, so you can solve it later."))
                default: return .failed("The connection dropped. Try again.", note("connection error \((error as? URLError)?.code.rawValue ?? 0), \(upload?.state ?? "text only")"))
                }
            }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
            if code == 200 {
                if let v: T = parse(json) { return .value(v, model) }
                let reason = stop(json)
                why = reason == "STOP" ? "Gemini's answer was damaged. Try again." : "Gemini stopped before it finished (\(reason))."
                if let s = spare { spare = nil; queue = [s]; log.append(reason); continue }
                return .failed(why, note(reason == "STOP" ? "damaged answer" : reason))
            }
            let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
            if code == 401 || msg.lowercased().contains("api key") { return .fatal(badKey) }
            if code == 400 { why = "Gemini refused the request."; log.append("400 \(msg.prefix(160))"); continue } // maybe no such thinking level
            if code == 404 { UserDefaults.standard.removeObject(forKey: "gemini.models3") }
            if code == 429 {
                let l = readLimit(json)
                limit(model, l.seconds)
                return .failed("Gemini is busy. Try again in a minute.", note(l.note))
            }
            if code >= 500 { rest(model, 60); return .failed("Gemini is busy. Try again in a minute.", note("\(code)")) }
            return .failed("Gemini couldn't answer.", note("\(code) \(msg.prefix(160))"))
        }
        return .failed(why, note("no more ways to ask"))
    }

    /// Chat: plain text that appears while it is written.
    static func talk(_ lines: [ChatLine], system: String, onText: @MainActor (String) -> Void) async throws -> String {
        if let mock { let t = try mock("chat", system + "\n" + (lines.last?.text ?? "")); await onText(t); return t }
        guard !key.isEmpty else { throw AIError("Add your free Gemini key in Settings first.") }
        let order = try await usable(solving: false)
        let contents = lines.map { ["role": $0.mine ? "user" : "model", "parts": [["text": $0.text]]] as [String: Any] }
        var last = "Ten didn't answer. Try again in a minute.", notes: [String] = []
        for model in order {
            for thinking in [kind(model) == .lite ? "medium" : kind(model) == .gemma ? "minimal" : "low", nil] {
                var body: [String: Any] = ["systemInstruction": ["parts": [["text": system]]], "contents": contents]
                if let thinking { body["generationConfig"] = ["thinkingConfig": ["thinkingLevel": thinking]] }
                var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):streamGenerateContent?alt=sse")!)
                req.httpMethod = "POST"
                req.timeoutInterval = 20 // without any new text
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
                        notes.append("\(model): empty answer")
                        break
                    }
                    var raw = ""
                    for try await l in bytes.lines { raw += l; if raw.count > 8000 { break } }
                    if code == 401 || raw.lowercased().contains("api key") { throw badKey }
                    if code == 400 { notes.append("\(model): 400 \(raw.prefix(160))"); continue }
                    if code == 404 { UserDefaults.standard.removeObject(forKey: "gemini.models3") }
                    if code == 429 {
                        let l = readLimit((try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any])
                        limit(model, l.seconds); notes.append("\(model): \(l.note)")
                    } else { rest(model, 60); notes.append("\(model): \(code)") }
                    last = "Gemini is busy. Try again in a minute."
                } catch let e as URLError {
                    if e.code == .cancelled { throw CancellationError() }
                    if e.code == .notConnectedToInternet { throw AIError("You're offline.") }
                    if e.code == .timedOut { rest(model, 60) }
                    last = "The connection dropped. Try again."; notes.append("\(model): connection error \(e.code.rawValue)")
                }
                break
            }
        }
        let d = notes.joined(separator: "\n")
        throw order.allSatisfy { limitEnd($0) != nil } ? limitError(order, details: d) : AIError(last, details: d)
    }

    private static func tidy(_ s: String) -> String { clean((s.range(of: "<channel|>", options: .backwards).map { String(s[$0.upperBound...]) } ?? s).replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "```", with: "")) }

    static func parse<T: Decodable>(_ json: [String: Any]?) -> T? {
        guard let c = (json?["candidates"] as? [[String: Any]])?.first,
              let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] else { return nil }
        var s = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        if let t = s.range(of: "<channel|>", options: .backwards) { s = String(s[t.upperBound...]) } // Gemma's own notes
        if let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b { s = String(s[a...b]) }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }
}
