import UIKit

/// Reading, solving and double-checking problems.
enum Trainer {
    struct Read: Decodable {
        struct Item: Decodable, Identifiable, Equatable {
            var number: String?
            var text: String
            var diagram: String?
            var unclear: [String]?
            var id: String { (number ?? "") + text }
        }
        var problems: [Item]
    }
    struct Verdict: Decodable { var same: Bool }
    struct Explained: Decodable { var reached: Bool; var doubt: String?; var solution: Solution }
    struct Fresh: Decodable { var text: String }

    struct Result {
        var solution: Solution
        var check: Check
        var other: String?
    }

    // MARK: JSON shapes

    private static func obj(_ p: [String: Any], optional: [String] = []) -> [String: Any] {
        ["type": "object", "properties": p, "required": p.keys.filter { !optional.contains($0) }.sorted()]
    }
    private static func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
    private static func arr(_ i: [String: Any]) -> [String: Any] { ["type": "array", "items": i] }

    private static var formulaShape: [String: Any] {
        obj(["topic": ["type": "string", "enum": Topics.all, "description": "The subject this formula itself belongs to, which can differ from the problem's. 'Other' if none fits well"],
             "name": str("The usual Turkish name, e.g. 'Newton'ın ikinci yasası', 'Kosinüs teoremi' or 'Ohm yasası'"), "formula": str("The general form with symbols only, no numbers, e.g. 'F = m·a'"),
             "meaning": str("In Turkish: what it says and what each symbol means, with units, in one or two short sentences")])
    }

    private static var answersShape: [String: Any] {
        arr(obj([
                "label": str("Which quantity or part this is, e.g. 'a' or 'time'"),
                "text": str("The final value with its unit, e.g. '5 m/s'. Only the value, no words"),
                "si": ["type": "number", "description": "The same value converted to SI units (angles in degrees). Leave out if the answer is not a number"],
                "choice": str("Letter of the correct option. Leave out if not multiple choice"),
            ], optional: ["si", "choice"]))
    }

    static var solutionShape: [String: Any] {
        obj([
            "topic": ["type": "string", "enum": Topics.all, "description": "The subject that fits best. 'Other' if none fits well"],
            "idea": str("The key idea in one or two simple sentences"),
            "steps": arr(obj(["title": str("Short name of the step"), "text": str("What we do and why, simple words"), "math": str("The equation with numbers and units, plain Unicode text")], optional: ["math"])),
            "answers": answersShape,
            "trap": str("The mistake students usually make here, one sentence"),
            "problem": str("Only if the problem can't be solved as written (missing or contradictory data): what is wrong. Otherwise leave out"),
            "formulas": arr(formulaShape),
        ], optional: ["trap", "problem"])
    }

    static var style: String {
        let language = UserDefaults.standard.string(forKey: "language") ?? "problem"
        let given = Area.now == .physics ? "If the problem doesn't give g, use g = \(g) m/s². If it does, use the given value."
            : "If the problem doesn't say otherwise, take silicon diodes and transistors with a 0.7 V drop and ideal op-amps, and name every such assumption in the steps."
        return """
        Write for a high school student, in \(language == "tr" ? "simple Turkish" : language == "en" ? "simple English" : "the same language as the problem"). Never use LaTeX, Markdown or $ signs. \
        Write math as plain Unicode text, like v² = u² + 2as or F = 5 × 10³ N.
        \(given)
        """
    }

    static func block(_ text: String, _ diagram: String, photo: Bool) -> String {
        """
        PROBLEM (checked by the student):
        \(text)
        \(diagram.isEmpty ? "" : "\nDIAGRAM (checked by the student):\n\(diagram)")
        \(photo ? "\nThe photo is attached to help with the diagram. It may show other problems and the student's own wrong work: ignore those. Where a number or word differs, the text above is right. But if the text is broken or misses a fraction, a formula or part of the figure, read that from the photo." : "")
        """
    }

    // MARK: Steps

    private static var g: String { UserDefaults.standard.string(forKey: "g") ?? "9.8" }
    static func read(_ jpeg: Data) async throws -> [Read.Item] {
        let rules = """
        - Keep every number, unit, sign, subscript and answer option. Put each option on its own line.
        - Ignore handwriting that is the student's own work, and any marked or circled answer.
        - "diagram": describe any figure so well that someone could solve the problem without seeing it: every label, value, angle, direction and connection, for a circuit every part with its value, polarity and the points it connects, and for a graph every readable point. Leave it out if there is no figure. If two problems share a figure or an intro text, repeat it in both.
        - "unclear": list everything you could not read with certainty, such as "the mass could be 3 kg or 8 kg". Never guess silently.
        - If part of a problem is cut off, copy what you can see and say in "unclear" what is missing. If there is no \(Area.now.rawValue) problem at all, return an empty list.
        Write math as plain Unicode text, never LaTeX.
        """
        let exact = "Copy the \(Area.now.rawValue) problem or problems in this photo exactly, in their original language. Do not solve anything.\n" + rules
        // Gemini sometimes refuses to copy a printed book word for word.
        let reworded = "Read the \(Area.now.rawValue) problem or problems in this photo and restate each one in your own words, in its original language. Change the wording of the sentences, but never a number, unit, symbol, condition or answer option, and leave nothing out. Do not solve anything.\n" + rules
        let shape = obj(["problems": arr(obj([
            "number": str("Problem number as printed"), "text": str("The full problem text"),
            "diagram": str("Description of the figure"), "unclear": arr(["type": "string"]),
        ], optional: ["number", "diagram", "unclear"]))])
        let r = try await Gemini.ask(Read.self, task: "read", prompt: exact, reworded: reworded, image: jpeg, schema: shape, thinking: "minimal").0
        return r.problems.map { i in var j = i; j.text = clean(i.text); j.diagram = i.diagram.map(clean); return j }
    }

    static func solveOnce(_ text: String, _ diagram: String, photo: Data?, thinking: String = "medium", second: Bool = false) async throws -> (Solution, String) {
        guard let photo else { return try await solveOnce(text, diagram, picture: nil, thinking: thinking, second: second) }
        do { return try await solveOnce(text, diagram, picture: photo, thinking: thinking, second: second) } catch let e as AIError where !e.details.isEmpty {
            // Sending the photo failed. The words alone are often enough, and Gemini has to say when they are not.
            return try await solveOnce(text, diagram + "\n(There is a figure, but it couldn't be sent. If the answer depends on something that only the figure shows, say so in \"problem\".)", picture: nil, thinking: thinking, second: second)
        }
    }

    private static func solveOnce(_ text: String, _ diagram: String, picture photo: Data?, thinking: String, second: Bool) async throws -> (Solution, String) {
        let prompt = """
        Solve this \(Area.now.rawValue) problem.
        First list what is given and what is asked. Work it out carefully, then check it: units, signs, size of the result, and a second method if there is one. Fix any mistake before you answer.
        Give one entry in "answers" for each thing asked, in the order asked, with the unit the problem asks for. Keep full precision while calculating and round only at the end.
        Explain in 2 to 5 short steps. In "formulas", list every formula, law or theorem you used, in its general form.
        If data is missing or contradictory, say so in "problem" instead of inventing values.
        \(style)

        \(block(text, diagram, photo: photo != nil))
        """
        let (s, m) = try await Gemini.ask(Solution.self, task: "solve", prompt: prompt, image: photo, schema: solutionShape, thinking: thinking, second: second)
        guard !s.answers.isEmpty || !(s.problem ?? "").isEmpty else { throw AIError("Gemini found no answer. Check the problem text and try again.") }
        return (tidy(s), m)
    }

    private static func tidy(_ s: Solution) -> Solution {
        var t = s
        t.topic = Topics.match(s.topic); t.idea = clean(s.idea); t.trap = s.trap.map(clean); t.problem = s.problem.map(clean)
        t.steps = s.steps.map { Step(title: clean($0.title), text: clean($0.text), math: $0.math.map(clean)) }
        return t
    }

    /// Asks Gemini only when the numbers alone can't settle it.
    static func same(_ local: Bool?, _ a: String, _ b: String, text: String) async throws -> Bool {
        if let local { return local }
        let prompt = """
        Are these two final answers to the same \(Area.now.rawValue) problem equal? Do not solve the problem.
        Equal means the same value for every part asked, after converting units, within 1.5% for rounding. Equivalent expressions count as equal. \
        A different sign, direction, power of ten or option letter is not equal. If a part is missing in one of them, they are not equal. If you are not sure, say false.

        PROBLEM:
        \(text)

        ANSWER 1:
        \(a)

        ANSWER 2:
        \(b)
        """
        return try await Gemini.ask(Verdict.self, task: "same", prompt: prompt, schema: obj(["same": ["type": "boolean"]]), thinking: "low").0.same
    }

    /// The whole check. `progress` gets a short line for the screen, `early` the first solution before it is checked.
    static func solve(text: String, diagram: String, photo: Data?, book: String, tieBreak: Bool = true,
                      progress: @MainActor (String) -> Void = { _ in }, early: @MainActor (Solution, String) -> Void = { _, _ in }) async throws -> Result {
        let book = book.trimmingCharacters(in: .whitespacesAndNewlines)
        await progress("Solving it")

        if !book.isEmpty {
            let (first, model) = try await solveOnce(text, diagram, photo: photo)
            await early(first, model)
            // Solved without seeing the book's answer, so a match really means something.
            await progress("Comparing with your book")
            let mine = first.answers.line
            if !mine.isEmpty, try await same(Compare.typed(book, matches: first.answers), mine, book, text: text) {
                return Result(solution: first, check: .book, other: nil)
            }
            await progress("Your book says something else. Looking for the reason")
            let prompt = """
            A textbook gives this answer: \(book)
            An earlier attempt got: \(mine.isEmpty ? "no answer" : mine)
            Find the correct way to reach the textbook's answer. Look for a misread quantity, a wrong assumption, another value of g or a unit change.
            Set "reached" to true only if correct theory, using the problem's own data, really gives the textbook's answer. Never bend a step or change a number to make it fit.
            If you can't reach it, set "reached" to false, give your best correct solution, and say in "doubt" in one or two simple sentences what doesn't fit. Textbooks can have misprints.
            \(style)

            \(block(text, diagram, photo: photo != nil))
            """
            let shape = obj(["reached": ["type": "boolean"], "doubt": str("What doesn't fit"), "solution": solutionShape], optional: ["doubt"])
            let e = try await Gemini.ask(Explained.self, task: "explain", prompt: prompt, image: photo, schema: shape, thinking: "high").0
            let s = tidy(e.solution)
            // Don't take its word for it: compare what it ended up with.
            if e.reached, !s.answers.isEmpty, try await same(Compare.typed(book, matches: s.answers), s.answers.line, book, text: text) {
                return Result(solution: s, check: .bookAfter, other: mine)
            }
            return Result(solution: s, check: .bookFailed, other: e.doubt.map(clean))
        }

        // Two separate solutions at the same time. The faster one is shown while the other one checks it.
        var done: [Solution] = []
        var failure: Error?
        try await withThrowingTaskGroup(of: Swift.Result<(Solution, String), Error>.self) { group in
            for second in [false, true] {
                group.addTask {
                    do { return .success(try await solveOnce(text, diagram, photo: photo, second: second)) } catch { return .failure(error) }
                }
            }
            for try await r in group {
                switch r {
                case .success(let (s, m)):
                    done.append(s)
                    if done.count == 1 { await early(s, m); await progress("Checking it with a second solution") }
                case .failure(let e): failure = e
                }
            }
        }
        try Task.checkCancellation()
        guard let first = done.first else { throw failure ?? AIError("Gemini didn't answer. Try again in a minute.") }
        guard done.count == 2 else { return Result(solution: first, check: .once, other: nil) }
        let second = done[1]
        let a = first.answers.line, b = second.answers.line
        if a.isEmpty || b.isEmpty { return Result(solution: a.isEmpty ? second : first, check: .disagreed, other: "No answer") }
        do {
            if try await same(Compare.solutions(first.answers, second.answers), a, b, text: text) { return Result(solution: first, check: .agreed, other: nil) }
        } catch is CancellationError { throw CancellationError() } catch { return Result(solution: first, check: .once, other: nil) }

        // They differ: a third, slower and more careful solution decides.
        let unsure = Result(solution: first, check: .disagreed, other: b)
        guard tieBreak else { return unsure }
        await progress("The answers differ. Solving once more, carefully")
        do {
            let third = try await solveOnce(text, diagram, photo: photo, thinking: "high").0
            let c = third.answers.line
            if c.isEmpty { return unsure }
            if try await same(Compare.solutions(third.answers, first.answers), c, a, text: text) { return Result(solution: third, check: .majority, other: b) }
            if try await same(Compare.solutions(third.answers, second.answers), c, b, text: text) { return Result(solution: third, check: .majority, other: a) }
            return unsure
        } catch is CancellationError { throw CancellationError() } catch { return unsure }
    }

    /// Formulas for problems that were solved before the app collected them.
    static func formulas(for ps: [Problem]) async throws -> [Formula] {
        struct List: Decodable { var formulas: [Formula] }
        let list = ps.map { p in "PROBLEM: \(p.text)\nSTEPS: " + (p.solution?.steps.map { "\($0.text) \($0.math ?? "")" }.joined(separator: " ") ?? "") }.joined(separator: "\n\n")
        let prompt = """
        List every \(Area.now.rawValue) formula, law or theorem used in these solved problems, each one once, in its general form without numbers.
        \(style)

        \(list)
        """
        return try await Gemini.ask(List.self, task: "formulas", prompt: prompt, schema: obj(["formulas": arr(formulaShape)]), thinking: "minimal").0.formulas
    }

    /// Finds the best subject for formulas and unsorted problems.
    @MainActor static func sort(_ store: Store) async throws { try await Area.$bound.withValue(store.area) { try await sortBound(store) } }
    @MainActor private static func sortBound(_ store: Store) async throws {
        struct Sorted: Decodable { struct One: Decodable { var number: Int; var topic: String }; var items: [One] }
        let fs = store.formulas.filter { $0.pinned != true }, ps = store.problems.filter { $0.topic == Topics.other }
        guard !fs.isEmpty || !ps.isEmpty else { return }
        let lines = fs.map { "\($0.name): \($0.formula)" } + ps.map { String($0.title.prefix(300)) }
        let prompt = """
        Put each of these \(Area.now.rawValue) formulas and problems into the one subject it belongs to best. The subjects were chosen by a high school student. \
        \(Area.now == .physics ? "For example, the cosine theorem belongs to vectors." : "") Use 'Other' only if none fits.

        SUBJECTS: \(Topics.all.joined(separator: "; "))

        ITEMS:
        \(lines.enumerated().map { "\($0.offset). \($0.element)" }.joined(separator: "\n"))
        """
        let shape = obj(["items": arr(obj(["number": ["type": "integer"], "topic": ["type": "string", "enum": Topics.all]]))])
        let r = try await Gemini.ask(Sorted.self, task: "sort", prompt: prompt, schema: shape, thinking: "low").0
        var f: [UUID: String] = [:], p: [UUID: String] = [:]
        for o in r.items where o.number >= 0 && o.number < lines.count {
            if o.number < fs.count { f[fs[o.number].id] = o.topic } else { p[ps[o.number - fs.count].id] = o.topic }
        }
        store.sort(formulas: f, problems: p)
    }

    /// One question for every problem and formula of the week. New problems are only used when two separate solutions agree;
    /// otherwise the original one is asked again, so nothing is left out.
    static func weekly(_ ps: [Problem], _ fs: [Formula], progress: @MainActor (String) -> Void = { _ in }) async -> WeeklyQuiz {
        struct Texts: Decodable { struct One: Decodable { var number: Int; var text: String }; var problems: [One] }
        struct Solved: Decodable { struct One: Decodable { var number: Int; var solution: Solution }; var solutions: [One] }
        struct Answered: Decodable { struct One: Decodable { var number: Int; var answers: [Answer] }; var solutions: [One] }

        var items = ps.map { p in
            WeeklyQuiz.Item(topic: p.topic, text: p.text + (p.diagram.isEmpty ? "" : "\n\n" + p.diagram),
                            answers: p.book.isEmpty ? p.solution?.answers ?? [] : [Answer(text: p.book, choice: Compare.letter(p.book))],
                            solution: p.check == .bookFailed ? nil : p.solution, problem: p.id)
        }
        // A few at a time keeps each answer short enough to be careful and quick.
        for start in stride(from: 0, to: min(ps.count, 12), by: 4) {
            let group = Array(ps[start..<min(start + 4, ps.count)])
            await progress("Writing new problems (\(start + 1) to \(start + group.count) of \(min(ps.count, 12)))")
            do {
                let prompt = """
                For each numbered \(Area.now.rawValue) problem, write one new problem of the same type: same method and difficulty, new numbers, a slightly different situation.
                Each must be complete without a figure, realistic, and have exactly one numeric answer. State g if it is needed. No answer options, no hints, no solutions.
                Write each in the language of its original, as plain text without LaTeX.

                \(group.enumerated().map { "PROBLEM \($0.offset):\n\($0.element.text)\n\($0.element.diagram)" }.joined(separator: "\n\n"))
                """
                let shape = obj(["problems": arr(obj(["number": ["type": "integer"], "text": str("The new problem")]))])
                let new = try await Gemini.ask(Texts.self, task: "weeklytexts", prompt: prompt, schema: shape, thinking: "low").0.problems.filter { group.indices.contains($0.number) }
                guard !new.isEmpty else { continue }
                await progress("Checking the answers twice")
                let solve = """
                Solve each numbered \(Area.now.rawValue) problem. Work each one out carefully and check units, signs and size before you answer. \
                Give the final value with its unit. Explain in 2 to 4 short steps.
                \(style)

                \(new.map { "PROBLEM \($0.number):\n\($0.text)" }.joined(separator: "\n\n"))
                """
                let full = obj(["solutions": arr(obj(["number": ["type": "integer"], "solution": solutionShape]))])
                async let one = Gemini.ask(Solved.self, task: "weeklysolve", prompt: solve, schema: full, thinking: "medium").0.solutions
                async let two = Gemini.ask(Answered.self, task: "weeklycheck", prompt: solve, schema: obj(["solutions": arr(obj(["number": ["type": "integer"], "answers": answersShape]))]), thinking: "medium", second: true).0.solutions
                let (a, b) = try await (one, two)
                for n in new {
                    guard let s = a.first(where: { $0.number == n.number })?.solution, let c = b.first(where: { $0.number == n.number })?.answers,
                          !s.answers.isEmpty, (s.problem ?? "").isEmpty,
                          (try? await same(Compare.solutions(s.answers, c), s.answers.line, c.line, text: n.text)) == true else { continue }
                    let i = start + n.number
                    items[i].text = clean(n.text); items[i].answers = s.answers; items[i].solution = tidy(s); items[i].newNumbers = true
                }
            } catch { continue } // the originals stay
        }
        let cards = fs.map { f in
            WeeklyQuiz.Item(topic: f.topic, text: f.name, answers: [Answer(text: f.formula.isEmpty ? f.meaning : f.formula)], problem: f.problem, formula: f)
        }
        return WeeklyQuiz(items: cards + items)
    }

    /// The same problem with new numbers. Only returned when two separate solutions agree.
    static func fresh(from p: Problem, progress: @MainActor (String) -> Void = { _ in }) async throws -> (text: String, solution: Solution) {
        for _ in 0..<2 {
            await progress("Writing a similar problem")
            let prompt = """
            Write one new \(Area.now.rawValue) problem that trains the same idea as the one below: same method and difficulty, new numbers, a slightly different situation.
            It must be complete without a figure, realistic, and have exactly one numeric answer. State g if it is needed. No answer options, no hints, no solution.
            Write it in the same language as the original, as plain text without LaTeX.

            \(block(p.text, p.diagram, photo: false))
            """
            let t = clean(try await Gemini.ask(Fresh.self, task: "fresh", prompt: prompt, schema: obj(["text": str("The new problem")]), thinking: "medium").0.text)
            let r = try await solve(text: t, diagram: "", photo: nil, book: "", tieBreak: false, progress: progress)
            if r.check == .agreed, (r.solution.problem ?? "").isEmpty { return (t, r.solution) }
        }
        throw AIError("Couldn't make a new problem with a sure answer. Use the original one this time.")
    }
}

/// Keeps solving while you look at other screens.
@MainActor
final class Solver: ObservableObject {
    static let shared = Solver()
    @Published private(set) var working: [UUID: String] = [:]
    @Published var errors: [UUID: String] = [:]

    func solve(_ id: UUID, store: Store) {
        guard working[id] == nil, let p = store.problem(id) else { return }
        working[id] = "Solving it"; errors[id] = nil
        let keepAwake = Awake()
        let began = Date()
        func seconds() -> Int { Int(Date().timeIntervalSince(began).rounded()) }
        Task {
            defer { working[id] = nil; keepAwake.end() }
            do {
                // The text or book answer may be edited meanwhile.
                @MainActor func put(_ change: (inout Problem) -> Void) {
                    store.update(id) { q in if q.text == p.text, q.diagram == p.diagram, q.book == p.book { change(&q) } }
                }
                func show(_ q: inout Problem, _ s: Solution) {
                    if q.solution == nil || q.topic == Topics.other { q.topic = s.topic }
                    q.solution = s
                }
                var timing = ""
                // The text was read from the full photo already. A smaller one is enough for the figure and sends faster.
                let small = store.photoData(p).flatMap(UIImage.init(data:))?.forReading(max: 1400, quality: 0.7)
                let r = try await Area.$bound.withValue(store.area) { try await Trainer.solve(text: p.text, diagram: p.diagram, photo: small, book: p.book,
                                                progress: { self.working[id] = $0 },
                                                early: { s, model in
                    timing = "First answer after \(seconds()) s (\(model))"
                    put { show(&$0, s); $0.check = nil; $0.other = nil; $0.timing = timing }
                }) }
                if ![.disagreed, .bookFailed].contains(r.check) { store.learn(r.solution.formulas ?? [], problem: id) }
                put { show(&$0, r.solution); $0.check = r.check; $0.other = r.other; $0.timing = timing + ", checked after \(seconds()) s" }
            } catch {
                let d = (error as? AIError)?.details ?? ""
                errors[id] = error.localizedDescription + (d.isEmpty ? "" : "\n\n" + d)
            }
        }
    }
}
