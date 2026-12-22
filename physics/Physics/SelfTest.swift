#if targetEnvironment(simulator)
import Foundation

/// CI runs this in the simulator with -selftest YES.
@MainActor
enum SelfTest {
    static func run() async -> String {
        var bad: [String] = []
        func check(_ ok: Bool, _ name: String) { if !ok { bad.append(name) } }

        // Reading numbers
        func num(_ s: String, _ v: Double?) { let n = Compare.number(s)?.value; check(v == nil ? n == nil : n.map { abs($0 - v!) <= abs(v!) * 1e-9 } ?? false, "number \(s) = \(String(describing: n))") }
        num("5 m/s", 5); num("1,5 N", 1.5); num("1,500 J", nil); num("0,125 J", 0.125); num("3 x 10^8 m/s", 3e8); num("3×10⁸ m/s", 3e8); num("2.5·10⁻³ C", 0.0025)
        num("v = −4 m/s", -4); num("1/2 s", 0.5); num("5√2 N", nil); num("4 or 6 s", nil); num("9.8 m/s²", 9.8); num("about 5", nil); num("1.6e-19 C", 1.6e-19)
        func eq(_ a: String, _ b: String, _ r: Bool?) { check(Compare.texts(a, b) == r, "\(a) vs \(b)") }
        eq("5 m/s", "5.0 m/s", true); eq("5", "5 m/s", true); eq("5 m/s", "-5 m/s", false); eq("18 km/h", "5 m/s", nil); eq("4.9 m/s^2", "4.9 m/s²", true)
        eq("5 mJ", "5 MJ", nil); eq("10 N", "9.8 N", false); eq("2√3 m", "2√3 m", true); eq("50 cm", "50 m", nil); eq("10 Ω", "10 ohm", true)
        check(Compare.typed("b", matches: [Answer(text: "5 m/s", choice: "B")]) == true, "letter right")
        check(Compare.typed("C", matches: [Answer(text: "5 m/s", choice: "B")]) == false, "letter wrong")
        check(Compare.solutions([Answer(text: "18 km/h", si: 5)], [Answer(text: "5 m/s", si: 5)]) == true, "si match")
        check(Compare.solutions([Answer(text: "5 m"), Answer(text: "2 s")], [Answer(text: "2 s"), Answer(text: "5 m")]) == nil, "order needs a look")
        check(clean("$v = \\frac{a}{b} \\times 2$") == "v = (a)/(b) × 2", "latex")
        check(Gemini.rank(["gemini-3.5-flash-lite", "gemini-3.6-flash", "gemini-3.8-flash", "gemini-3-flash-preview", "gemini-3.1-flash-image", "gemini-3.1-pro-preview", "gemma-4"])
              == ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3-flash-preview", "gemini-3.5-flash-lite"], "model order")
        check((Gemini.parse(["candidates": [["content": ["parts": [["text": "hmm {", "thought": true], ["text": "```json\n{\"same\":true}\n```"]]]]]]) as Trainer.Verdict?)?.same == true, "parse reply")

        // Schedule: 1 day, 3 days, a week, a month, then learned
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let s = Store(dir: tmp)
        let t0 = Date()
        var p = Problem(text: "x", due: Store.day(t0, plus: 1)); p.solution = sol("5 m/s"); p.check = .agreed
        s.add(p)
        func q() -> Problem { s.problem(p.id)! }
        check(s.due(t0).isEmpty, "not due today")
        s.record(p.id, right: true, newNumbers: false, now: t0)
        check(q().stage == 0 && q().due == Store.day(t0, plus: 1), "early practice keeps the date")
        var now = q().due
        for gap in [3, 7, 30] {
            check(s.due(now).count == 1, "due")
            s.record(p.id, right: true, newNumbers: false, now: now)
            check(q().due == Store.day(now, plus: gap), "gap \(gap)"); now = q().due
        }
        s.record(p.id, right: false, newNumbers: true, now: now)
        check(q().stage == 0 && q().due == Store.day(now, plus: 1), "wrong starts over")
        for _ in 0..<4 { now = q().due; s.record(p.id, right: true, newNumbers: false, now: now) }
        check(q().mastered && s.due(now.addingTimeInterval(1e9)).isEmpty, "learned")
        s.update(p.id) { $0.check = .disagreed; $0.mastered = false }
        check(s.due(now.addingTimeInterval(1e9)).isEmpty, "unsure answers aren't quizzed")
        s.update(p.id) { $0.book = "6 m/s" }
        check(s.due(now.addingTimeInterval(1e9)).count == 1 && q().answer == "6 m/s", "book wins")
        check(Store(dir: tmp).problems == s.problems.map { var a = $0; a.created = Date(timeIntervalSince1970: floor(a.created.timeIntervalSince1970)); a.attempts = a.attempts.map { Attempt(date: Date(timeIntervalSince1970: floor($0.date.timeIntervalSince1970)), right: $0.right, newNumbers: $0.newNumbers) }; return a }, "saved and loaded")
        check(s.topicStats().first.map { $0.saved == 1 && $0.wrong == 1 && $0.quizzes == 9 } == true, "topic counts")
        try? Data("broken".utf8).write(to: tmp.appendingPathComponent("physics.json"))
        check(Store(dir: tmp).loadProblem != nil && (try? FileManager.default.contentsOfDirectory(atPath: tmp.path))?.contains { $0.hasPrefix("physics-unreadable") } == true, "broken file kept")

        // Formulas: each one once, kept after the problem is gone
        let n2 = Formula(name: "Newton's second law", formula: "F = m·a", meaning: "")
        s.learn([n2, Formula(name: "Newton’s Second Law", formula: "ΣF = m a", meaning: ""), Formula(name: "Force", formula: "F=ma", meaning: "")], topic: "Newton's laws", problem: p.id)
        check(s.formulas.count == 1 && s.formulas[0].topic == "Newton's laws", "formulas once")
        s.learn([Formula(name: "Weight", formula: "W = m·g", meaning: "")]); check(s.formulas.count == 2, "new formula added")
        s.delete(p.id); check(s.formulas.count == 2 && s.problems.isEmpty, "formulas stay")
        check((try? Store.decoder.decode(AppData.self, from: Data("{\"problems\":[]}".utf8)))?.formulas == nil, "old file opens")
        Gemini.mock = { t, q in t == "chat" && q.contains("hello") ? "**Hi**" : "" }
        let brain = ChatBrain(store: s)
        await brain.send("hello", key: "main", problem: nil)
        check(s.chat("main").map(\.mine) == [true, false], "chat saved")

        // Double check, with canned answers in place of Gemini
        func pipeline(_ solves: [String], book: String = "", explain: String? = nil, same: Bool = false) async -> Trainer.Result? {
            var left = solves
            Gemini.mock = { task, prompt in
                switch task {
                case "solve":
                    if !book.isEmpty, prompt.contains(book) { throw AIError("book leaked") }
                    guard !left.isEmpty else { throw AIError("limit") }
                    return json(left.removeFirst())
                case "explain": return explain ?? "{}"
                case "same": return "{\"same\":\(same)}"
                default: return "{\"text\":\"New problem\"}"
                }
            }
            return try? await Trainer.solve(text: "A car", diagram: "", photo: nil, book: book)
        }
        var r = await pipeline(["5 m/s", "5.02 m/s"]); check(r?.check == .agreed, "two agree")
        r = await pipeline(["5 m/s", "7 m/s"], same: true); check(r?.check == .disagreed && Set([r?.other, r?.solution.answers.line]) == ["5 m/s", "7 m/s"], "two disagree")
        r = await pipeline(["5 m/s", "7 m/s", "7.01 m/s"]); check(r?.check == .majority && r?.other == "5 m/s" && r?.solution.answers.line == "7.01 m/s", "third decides")
        r = await pipeline(["5 m/s", "7 m/s", "9 m/s"]); check(r?.check == .disagreed, "three different")
        r = await pipeline(["5 m/s"]); check(r?.check == .once, "second failed")
        r = await pipeline(["5 m/s"], book: "5,0 m/s"); check(r?.check == .book, "book match")
        r = await pipeline(["5 m/s"], book: "3 m/s", explain: "{\"reached\":true,\"solution\":\(json("3 m/s"))}"); check(r?.check == .bookAfter && r?.other == "5 m/s", "book explained")
        r = await pipeline(["5 m/s"], book: "3 m/s", explain: "{\"reached\":true,\"solution\":\(json("5 m/s"))}"); check(r?.check == .bookFailed, "false claim caught")
        r = await pipeline(["5 m/s"], book: "3 m/s", explain: "{\"reached\":false,\"doubt\":\"Misprint\",\"solution\":\(json("5 m/s"))}"); check(r?.check == .bookFailed && r?.other == "Misprint", "book not reached")
        _ = await pipeline([])
        var n = 0
        Gemini.mock = { task, _ in if task == "solve" { n += 1; return json(["5 m/s", "7 m/s", "3 N", "3 N"][n - 1]) }; return task == "fresh" ? "{\"text\":\"T\"}" : "{\"same\":false}" }
        let f = try? await Trainer.fresh(from: p)
        check(f?.solution.answers.line == "3 N" && n == 4, "unsure new problem thrown away")
        Gemini.mock = nil
        return bad.isEmpty ? "SELFTEST OK" : "SELFTEST FAILED: " + bad.joined(separator: "; ")
    }

    static func json(_ a: String) -> String {
        "{\"topic\":\"Momentum\",\"idea\":\"i\",\"steps\":[],\"answers\":[{\"label\":\"v\",\"text\":\"\(a)\"}]}"
    }
    static func sol(_ a: String) -> Solution { Solution(topic: "Momentum", idea: "i", steps: [], answers: [Answer(text: a)]) }

    // MARK: Screens for CI

    static let demoRead = Trainer.Read.Item(number: "12", text: "A 2.0 kg block is released from rest on a smooth incline of 30°. Find its acceleration. (g = 9.8 m/s²)",
                                            diagram: "A block on an incline. The angle at the bottom is 30°.", unclear: ["The mass could be 2.0 kg or 20 kg"])

    static func fillDemo(_ store: Store) {
        for f in store.formulas { store.forget(f.id) }
        store.learn([Formula(name: "Newton's second law", formula: "F = m·a", meaning: "The net force F (N) equals mass m (kg) times acceleration a (m/s²).", topic: "Newton's laws"),
                     Formula(name: "Force along a slope", formula: "F = m·g·sin θ", meaning: "The part of the weight that pulls down a slope with angle θ.", topic: "Friction and inclines"),
                     Formula(name: "Conservation of momentum", formula: "m₁v₁ + m₂v₂ = m₁v₁′ + m₂v₂′", meaning: "Without outside forces, total momentum before and after a collision is the same.", topic: "Momentum")])
        store.setChat("main", [ChatLine(mine: true, text: "Why does the mass cancel on a slope?"),
                               ChatLine(mine: false, text: "Because a heavier block is pulled harder, but it is also harder to speed up.\n\nm·g·sin θ = m·a, so a = g·sin θ")])
        for p in store.problems { store.delete(p.id) }
        let now = Date()
        func add(_ topic: String, _ text: String, _ a: String, _ c: Check, due: Int, wrong: Int = 0, right: Int = 0) {
            var p = Problem(text: text, topic: topic, due: Store.day(now, plus: due))
            p.solution = Solution(topic: topic, idea: "Only the part of gravity that points down the slope speeds the block up. The mass cancels out.",
                                  steps: [Step(title: "Split gravity", text: "The slope is 30°, so take the part of the weight along it.", math: "F = m·g·sin 30° = 2.0 × 9.8 × 0.5 = 9.8 N"),
                                          Step(title: "Use Newton's second law", text: "There is no friction, so this is the only force along the slope.", math: "a = F / m = 9.8 / 2.0 = 4.9 m/s²")],
                                  answers: [Answer(text: a)], trap: "Using cos 30° instead of sin 30°.")
            p.check = c
            p.attempts = (0..<wrong).map { _ in Attempt(date: now, right: false, newNumbers: false) } + (0..<right).map { _ in Attempt(date: now, right: true, newNumbers: false) }
            if c == .disagreed { p.other = "20 N" }
            store.add(p)
        }
        add("Momentum", "A 1200 kg car moving at 15 m/s hits a parked 800 kg car and they stick together. Find their speed.", "9 m/s", .book, due: 3, wrong: 1, right: 1)
        add("Newton's laws", "Two blocks of 3 kg and 5 kg hang over a light pulley. Find the acceleration.", "2.45 m/s²", .agreed, due: 7, right: 2)
        add("Friction and inclines", "A 4 kg crate slides on a floor with μ = 0.3. What force keeps it at constant speed?", "11.8 N", .disagreed, due: 1, wrong: 2)
        add("Friction and inclines", demoRead.text, "4.9 m/s²", .agreed, due: 0, wrong: 1)
    }
}
#endif
