#if targetEnvironment(simulator)
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// CI runs this in the simulator with -selftest YES.
@MainActor
enum SelfTest {
    static func run() async -> String {
        var bad: [String] = []
        func check(_ ok: Bool, _ name: String) { if !ok { bad.append(name) } }

        check(Gemini.stop(["candidates": [["finishReason": "RECITATION"]]]) == "RECITATION" && Gemini.stop([:]) == "no answer inside", "stop reason")
        check(PhoneReader.joinLines(["2. Ağırlığı önemsiz çu-", "buk üzerindeki K", "cismi", "A) 2", "B) 4"]) == "2. Ağırlığı önemsiz çubuk üzerindeki K cismi\nA) 2\nB) 4", "joined lines")
        #if canImport(UIKit)
        print("PHONE READER: \(await PhoneReader.text(testPage()))")
        #endif
        let ranked = Gemini.rank(["gemini-flash-latest", "gemini-3.6-flash", "gemini-3.8-flash", "gemini-3.5-flash-lite", "gemini-flash-lite-latest", "gemini-3.1-flash-image", "gemini-omni-flash", "gemma-3-27b-it", "gemma-4-26b-a4b-it", "gemma-4-31b-it", "gemini-3-flash-preview", "gemini-3.1-pro-preview"])
        check(ranked == ["gemini-3.8-flash", "gemini-3.6-flash", "gemini-3-flash-preview", "gemini-3.5-flash-lite", "gemma-4-31b-it", "gemma-4-26b-a4b-it"], "ranked \(ranked)")
        check(Gemini.order(ranked, solving: false).first == "gemini-3.5-flash-lite" && Gemini.order(ranked, solving: false).last == "gemini-3-flash-preview", "chat keeps the big models free")
        func limit(_ id: String, _ d: String) -> [String: Any] { ["error": ["details": [["violations": [["quotaId": id, "quotaValue": "20"]]], ["retryDelay": d]]]] }
        let perMinute = Gemini.readLimit(limit("GenerateRequestsPerMinutePerProjectPerModel-FreeTier", "22.5s")), perDay = Gemini.readLimit(limit("GenerateRequestsPerDayPerProjectPerModel-FreeTier", "7s"))
        check(perMinute.seconds == 22.5 && perDay.seconds > 60 && perDay.seconds <= 90000 && perDay.note.hasSuffix("20"), "limits \(perMinute) \(perDay)")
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
        s.learn([n2, Formula(name: "Newton’s Second Law", formula: "ΣF = m a", meaning: ""), Formula(name: "Force", formula: "F=ma", meaning: "")], topic: "Newton'ın Hareket Yasaları", problem: p.id)
        check(s.formulas.count == 1 && s.formulas[0].topic == "Newton'ın Hareket Yasaları", "formulas once")
        s.learn([Formula(name: "Weight", formula: "W = m·g", meaning: "")]); check(s.formulas.count == 2, "new formula added")
        check(s.formulas[0].topic == "Newton'ın Hareket Yasaları", "formula subject")
        // Subjects are the user's
        check(s.addSubject("Trigonometri") && !s.addSubject("trigonometri ") && !s.addSubject("vektörler") && Topics.match("Trigonometri") == "Trigonometri" && Topics.match("Something new") == Topics.other, "add subject")
        Gemini.mock = { _, _ in "{\"items\":[{\"number\":1,\"topic\":\"Trigonometri\"},{\"number\":0,\"topic\":\"Made up\"},{\"number\":99,\"topic\":\"Optik\"}]}" }
        try? await Trainer.sort(s)
        check(s.formulas.map(\.topic) == [Topics.other, "Trigonometri"] && s.subjects.count == Topics.starter.count + 1, "sorting adds no subject")
        s.setTopic("Vektörler", formula: s.formulas[1].id); try? await Trainer.sort(s)
        check(s.formulas[1].topic == "Vektörler", "moved by hand stays")
        check(s.renameSubject("Vektörler", to: "Vektör") && s.formulas[1].topic == "Vektör" && !s.renameSubject("Vektör", to: "Optik"), "rename subject")
        s.deleteSubject("Vektör"); check(s.formulas[1].topic == Topics.other && !s.subjects.contains("Vektör"), "delete subject")

        // Two halves that never mix
        let el = Store(dir: s.dir.appendingPathComponent("e"), area: .electronics)
        check(el.subjects == Topics.electronics && Area.$bound.withValue(.electronics) { Topics.match("diyotlar") == "Diyotlar" && Topics.match("Optik") == Topics.other } && Topics.match("Diyotlar") == Topics.other, "own subjects")
        el.addSubject("Sensörler"); check(!s.subjects.contains("Sensörler"), "subjects stay apart")
        var wrongPlace = Problem(text: "Diode", topic: "Optik", due: Date()); wrongPlace.solution = sol("2 V"); wrongPlace.solution?.formulas = [Formula(name: "Ohm yasası", formula: "V = I·R", meaning: "")]
        s.add(wrongPlace); s.moveOver(wrongPlace.id, to: el)
        check(s.problem(wrongPlace.id) == nil && el.problem(wrongPlace.id)?.topic == Topics.other && el.formulas.map(\.name) == ["Ohm yasası"] && !s.formulas.contains { $0.name == "Ohm yasası" }, "moved over")
        var asked = ""
        Gemini.mock = { _, p in asked = p; return "{\"items\":[{\"number\":0,\"topic\":\"Temel Kavramlar ve Ohm Yasası\"}]}" }
        try? await Trainer.sort(el)
        check(asked.contains("electronics") && asked.contains("Sensörler") && !asked.contains("Optik") && el.formulas[0].topic == "Temel Kavramlar ve Ohm Yasası", "sorted in its own half")

        // Updating from 1.3 moves electricity over, once and with everything that belongs to it
        let m = Store(dir: s.dir.appendingPathComponent("m")), e2 = Store(dir: s.dir.appendingPathComponent("e2"), area: .electronics)
        m.addSubject("Elektrostatik"); m.addSubject("MIKNATISLAR"); e2.addSubject("Sensörler")
        var charge = Problem(text: "Two charges", topic: "Elektrostatik", due: Date()); charge.photo = m.savePhoto(Data([1, 2, 3])); charge.attempts = [Attempt(date: Date(), right: false, newNumbers: false)]
        let lens = Problem(text: "Lens", topic: "Optik", due: Date())
        m.add(charge); m.add(lens); m.setChat(charge.id.uuidString, [ChatLine(mine: true, text: "Why?")])
        m.learn([Formula(name: "Coulomb yasası", formula: "F = k·q₁·q₂/r²", meaning: "", topic: "Elektrostatik"), Formula(name: "Mercek", formula: "1/f = 1/a + 1/b", meaning: "", topic: "Optik")])
        m.addWeekly(WeeklyQuiz(items: [.init(topic: "Elektrostatik", text: "a", answers: [], problem: charge.id), .init(topic: "Optik", text: "b", answers: [], problem: lens.id)]))
        m.moveElectricity(to: e2)
        for (a, b) in [(m, e2), (Store(dir: m.dir), Store(dir: e2.dir, area: .electronics))] { // now, and after a restart
            let c = b.problem(charge.id)
            check(a.problems.map(\.id) == [lens.id] && c?.topic == "Elektrostatik" && c?.attempts.count == 1 && c.flatMap(b.photoData) == Data([1, 2, 3]) && b.chat(charge.id.uuidString).count == 1, "electric problem moved")
            check(a.formulas.map(\.name) == ["Mercek"] && b.formulas.map(\.name) == ["Coulomb yasası"] && b.formulas[0].topic == "Elektrostatik", "electric formula moved")
            check(!a.subjects.contains(where: Topics.isElectric) && a.subjects.contains("Optik") && b.subjects.contains("MIKNATISLAR") && b.subjects.contains("Sensörler") && b.subjects.filter { $0 == "Elektrostatik" }.count == 1, "electric subjects moved")
            check(a.weekly?.items.map(\.topic) == ["Optik"] && a.chat(charge.id.uuidString).isEmpty, "weekly quiz without them")
        }
        m.addSubject("Elektrostatik"); m.moveElectricity(to: e2); check(m.subjects.contains("Elektrostatik"), "moves only once")
        check(Topics.starter.count == 16 && Topics.electronics.count == 23 && !Topics.starter.contains(where: Topics.isElectric), "starter lists")

        // One formula, there and back
        let lensF = m.formulas[0]
        m.moveFormula(lensF.id, to: e2, topic: "Sensörler")
        check(m.formulas.isEmpty && e2.formulas.last?.topic == "Sensörler" && e2.formulas.last?.formula == lensF.formula && Store(dir: e2.dir, area: .electronics).formulas.count == 2, "formula moved to electronics")
        m.learn([lensF]); e2.moveFormula(lensF.id, to: m, topic: "Optik")
        check(m.formulas.map(\.topic) == ["Optik"] && e2.formulas.map(\.name) == ["Coulomb yasası"], "formula moved back, no double")
        Topics.set(s.subjects, in: .physics); Topics.set(el.subjects, in: .electronics)

        // Weekly quiz
        s.update(p.id) { $0.solution?.formulas = [n2]; $0.book = ""; $0.check = .agreed; $0.created = Date() }
        let later = Date().addingTimeInterval(1)
        check(s.weekMaterial(later).problems.count == 1 && s.weekMaterial(later).formulas.count == 2, "week material")
        let q1 = Self.day(later, weekday: s.quizDay)
        check(s.weeklyReady(q1.addingTimeInterval(3600 * 20)) && s.lastQuizDay(q1.addingTimeInterval(3600)) == q1, "ready on the quiz day")
        Gemini.mock = { t, _ in
            switch t {
            case "weeklytexts": return "{\"problems\":[{\"number\":0,\"text\":\"New one\"}]}"
            case "weeklysolve": return "{\"solutions\":[{\"number\":0,\"solution\":\(json("8 N"))}]}"
            default: return "{\"solutions\":[{\"number\":0,\"answers\":[{\"text\":\"8 N\"}]}]}"
            }
        }
        var w = await Trainer.weekly([q()], s.formulas)
        check(w.items.count == 3 && w.items[2].text == "New one" && w.items[2].newNumbers && w.items[2].answers.line == "8 N", "weekly quiz")
        s.addWeekly(w)
        let before = q().attempts.count
        for i in w.items { s.answerWeekly(i.id, right: false) }
        check(s.weekly?.finished == true && q().attempts.count == before + 1 && s.weekMaterial(Date()).problems.isEmpty, "weekly answers")
        Gemini.mock = { _, _ in throw AIError("limit") }
        w = await Trainer.weekly([q()], [])
        check(w.items.count == 1 && w.items[0].text == "x" && !w.items[0].newNumbers, "original kept when offline")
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

    #if canImport(UIKit)
    static func testPage() -> Data {
        let r = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 400))
        return r.jpegData(withCompressionQuality: 0.8) { c in
            UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: 900, height: 400))
            ("Ağırlığı önemsiz çubuğun ucuna 5 kg'lık cisim asılıyor.\nÇubuk dengede olduğuna göre, gerilme kuvveti kaç N'dir?" as NSString)
                .draw(in: CGRect(x: 40, y: 40, width: 820, height: 320), withAttributes: [.font: UIFont.systemFont(ofSize: 40), .foregroundColor: UIColor.black])
        }
    }
    #endif
    /// The next such weekday, at midnight.
    static func day(_ d: Date, weekday: Int) -> Date {
        Store.day(d, plus: (weekday - Calendar.current.component(.weekday, from: d) + 7) % 7)
    }
    static func json(_ a: String) -> String {
        "{\"topic\":\"Momentum\",\"idea\":\"i\",\"steps\":[],\"answers\":[{\"label\":\"v\",\"text\":\"\(a)\"}]}"
    }
    static func sol(_ a: String) -> Solution { Solution(topic: "Momentum", idea: "i", steps: [], answers: [Answer(text: a)]) }

    // MARK: Screens for CI

    static let demoRead = Trainer.Read.Item(number: "12", text: "A 2.0 kg block is released from rest on a smooth incline of 30°. Find its acceleration. (g = 9.8 m/s²)",
                                            diagram: "A block on an incline. The angle at the bottom is 30°.", unclear: ["The mass could be 2.0 kg or 20 kg"])

    static func fillElectronics() {
        let s = Store.electronics
        for f in s.formulas { s.forget(f.id) }
        s.learn([Formula(name: "Ohm yasası", formula: "V = I·R", meaning: "Gerilim V (V), akım I (A) ile direncin R (Ω) çarpımıdır.", topic: "Temel Kavramlar ve Ohm Yasası"),
                 Formula(name: "RC zaman sabiti", formula: "τ = R·C", meaning: "Kondansatörün %63 dolması için geçen süre τ (s).", topic: "RC, RL ve RLC Devreleri")])
    }
    static func fillDemo(_ store: Store) {
        for f in store.formulas { store.forget(f.id) }
        store.learn([Formula(name: "Newton'ın ikinci yasası", formula: "F = m·a", meaning: "Net kuvvet F (N), kütle m (kg) ile ivmenin a (m/s²) çarpımıdır.", topic: "Newton'ın Hareket Yasaları"),
                     Formula(name: "Eğik düzlemde ağırlığın bileşeni", formula: "F = m·g·sin θ", meaning: "Ağırlığın, eğimi θ olan düzlem boyunca aşağı çeken kısmı.", topic: "Sürtünme ve Eğik Düzlem"),
                     Formula(name: "Momentumun korunumu", formula: "m₁v₁ + m₂v₂ = m₁v₁′ + m₂v₂′", meaning: "Dış kuvvet yoksa çarpışmadan önceki ve sonraki toplam momentum eşittir.", topic: "İtme ve Momentum")])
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
        add("İtme ve Momentum", "A 1200 kg car moving at 15 m/s hits a parked 800 kg car and they stick together. Find their speed.", "9 m/s", .book, due: 3, wrong: 1, right: 1)
        add("Newton'ın Hareket Yasaları", "Two blocks of 3 kg and 5 kg hang over a light pulley. Find the acceleration.", "2.45 m/s²", .agreed, due: 7, right: 2)
        add("Sürtünme ve Eğik Düzlem", "A 4 kg crate slides on a floor with μ = 0.3. What force keeps it at constant speed?", "11.8 N", .disagreed, due: 1, wrong: 2)
        add("Sürtünme ve Eğik Düzlem", demoRead.text, "4.9 m/s²", .agreed, due: 0, wrong: 1)
        store.addWeekly(WeeklyQuiz(items: [WeeklyQuiz.Item(topic: "Newton'ın Hareket Yasaları", text: "Newton'ın ikinci yasası", answers: [Answer(text: "F = m·a")], formula: store.formulas[0]),
                                           WeeklyQuiz.Item(topic: "Sürtünme ve Eğik Düzlem", text: demoRead.text, answers: [Answer(text: "4.9 m/s²")])]))
    }
}
#endif
