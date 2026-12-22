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
    private static var restUntil: [String: Date] = [:]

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

    /// `avoid` puts that model last, so a second solution comes from a different one if possible.
    static func ask<T: Decodable>(_ type: T.Type, task: String, prompt: String, image: Data? = nil, schema: [String: Any],
                                  thinking: String, avoid: String? = nil) async throws -> (T, String) {
        if let mock { return (try JSONDecoder().decode(T.self, from: Data(mock(task, prompt).utf8)), "mock") }
        guard !key.isEmpty else { throw AIError("Add your free Gemini key in Settings first.") }
        var order = try await models()
        if let avoid, let i = order.firstIndex(of: avoid) {
            // Another strong model goes first. A lite model only helps when nothing else is left.
            order.remove(at: i)
            order.insert(avoid, at: order.firstIndex { $0.contains("lite") } ?? order.count)
        }
        let awake = order.filter { (restUntil[$0] ?? .distantPast) < Date() }
        if !awake.isEmpty { order = awake }

        var parts: [[String: Any]] = [["text": prompt]]
        if let image { parts.insert(["inlineData": ["mimeType": "image/jpeg", "data": image.base64EncodedString()]], at: 0) }
        var last = "Gemini didn't answer. Try again in a minute."
        for model in order {
            for withThinking in [true, false] {
                try Task.checkCancellation()
                var config: [String: Any] = ["responseMimeType": "application/json", "responseJsonSchema": schema]
                if withThinking { config["thinkingConfig"] = ["thinkingLevel": thinking] }
                var req = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!)
                req.httpMethod = "POST"
                req.timeoutInterval = 150
                req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
                req.setValue("application/json", forHTTPHeaderField: "content-type")
                req.httpBody = try JSONSerialization.data(withJSONObject: ["contents": [["role": "user", "parts": parts]], "generationConfig": config])
                let data: Data, resp: URLResponse
                do { (data, resp) = try await URLSession.shared.data(for: req) } catch let e as URLError {
                    if e.code == .cancelled { throw CancellationError() }
                    if e.code == .timedOut { last = "Gemini took too long. Try again."; restUntil[model] = Date().addingTimeInterval(60); break }
                    throw AIError(e.code == .notConnectedToInternet ? "You're offline. The problem is saved, so you can solve it later." : "The connection dropped. Try again.")
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                if code == 200 {
                    if let v: T = parse(json) { return (v, model) }
                    last = "Gemini gave an answer the app couldn't read. Try again."
                    break
                }
                let msg = (json?["error"] as? [String: Any])?["message"] as? String ?? "HTTP \(code)"
                if code == 401 || msg.lowercased().contains("api key") { throw badKey }
                if code == 400 { last = "Gemini refused the request: \(msg)"; continue } // maybe no such thinking level
                if code == 404 { UserDefaults.standard.removeObject(forKey: "gemini.models") }
                if code == 429 {
                    last = "Today's free Gemini limit may be used up. Try again in a minute, or tomorrow."
                    restUntil[model] = Date().addingTimeInterval(String(decoding: data, as: UTF8.self).contains("PerDay") ? 1800 : 60)
                } else if code >= 500 {
                    last = "Gemini is busy. Try again in a minute."
                    restUntil[model] = Date().addingTimeInterval(30)
                } else { last = msg }
                break
            }
        }
        throw AIError(last)
    }

    static func parse<T: Decodable>(_ json: [String: Any]?) -> T? {
        guard let c = (json?["candidates"] as? [[String: Any]])?.first,
              let parts = (c["content"] as? [String: Any])?["parts"] as? [[String: Any]] else { return nil }
        var s = parts.filter { ($0["thought"] as? Bool) != true }.compactMap { $0["text"] as? String }.joined()
        if let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b { s = String(s[a...b]) }
        return try? JSONDecoder().decode(T.self, from: Data(s.utf8))
    }
}
