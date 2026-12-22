import Foundation

struct Answer: Codable, Equatable {
    var label: String = ""      // "a", "time", empty when there is only one
    var text: String            // "5 m/s"
    var si: Double? = nil       // the same value in SI units, used to compare
    var choice: String? = nil   // letter, for multiple choice

    init(label: String = "", text: String, si: Double? = nil, choice: String? = nil) {
        self.label = label; self.text = text; self.si = si; self.choice = choice
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        text = clean(try c.decode(String.self, forKey: .text))
        si = try c.decodeIfPresent(Double.self, forKey: .si)
        choice = try c.decodeIfPresent(String.self, forKey: .choice)
    }
}

extension Array where Element == Answer {
    var line: String {
        map { a in
            let c = a.choice.map { $0.isEmpty ? "" : "\($0)) " } ?? ""
            let body = c.isEmpty || a.text.uppercased().hasPrefix(c.trimmingCharacters(in: .whitespaces).uppercased()) ? a.text : c + a.text
            return count > 1 && !a.label.isEmpty ? "\(a.label): \(body)" : body
        }.joined(separator: "\n")
    }
}

struct Step: Codable, Equatable {
    var title: String
    var text: String
    var math: String?
}

/// A formula, law or theorem in its general form.
struct Formula: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var formula: String
    var meaning: String
    var topic = Topics.other
    /// The problem it was first used in.
    var problem: UUID?
    var created: Date?
    /// The user chose the subject, so the app leaves it there.
    var pinned: Bool?

    init(name: String, formula: String, meaning: String, topic: String = Topics.other, problem: UUID? = nil) {
        self.name = name; self.formula = formula; self.meaning = meaning; self.topic = topic; self.problem = problem
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = clean(try c.decode(String.self, forKey: .name))
        formula = clean(try c.decodeIfPresent(String.self, forKey: .formula) ?? "")
        meaning = clean(try c.decodeIfPresent(String.self, forKey: .meaning) ?? "")
        topic = try c.decodeIfPresent(String.self, forKey: .topic) ?? Topics.other
        problem = try c.decodeIfPresent(UUID.self, forKey: .problem)
        created = try c.decodeIfPresent(Date.self, forKey: .created)
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned)
    }

    static func key(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace && !"·*×()'’.-".contains($0) } }
    func same(as f: Formula) -> Bool {
        Self.key(name) == Self.key(f.name) || (!formula.isEmpty && Self.key(formula) == Self.key(f.formula))
    }
}

/// One week's quiz: a new problem for each saved one, and every formula used.
struct WeeklyQuiz: Codable, Equatable, Identifiable {
    struct Item: Codable, Equatable, Identifiable {
        var id = UUID()
        var topic: String
        var text: String
        var answers: [Answer]
        var solution: Solution?
        var problem: UUID?
        /// The formula to remember. nil for a problem.
        var formula: Formula?
        var newNumbers = false
        var right: Bool?
    }
    var id = UUID()
    var made = Date()
    var items: [Item]
    var finished: Bool { items.allSatisfy { $0.right != nil } }
}

struct ChatLine: Codable, Equatable, Identifiable {
    var id = UUID()
    var mine: Bool
    var text: String
}

struct Solution: Codable, Equatable {
    var topic: String
    var idea: String
    var steps: [Step]
    var answers: [Answer]
    var trap: String?
    var formulas: [Formula]?
    /// Set when the problem can't really be solved as written.
    var problem: String?
}

/// How much the shown answer can be trusted.
enum Check: String, Codable {
    case agreed       // two separate solutions match
    case majority     // two of three match
    case disagreed    // they don't
    case once         // the second one couldn't run
    case book         // matches the book without having seen it
    case bookAfter    // got there only after seeing the book's answer
    case bookFailed   // can't get to the book's answer
}

struct Attempt: Codable, Equatable {
    var date: Date
    var right: Bool
    var newNumbers: Bool
}

struct Problem: Codable, Identifiable, Equatable {
    var id = UUID()
    var created = Date()
    var text: String
    var diagram = ""
    var photo: String?
    var topic = Topics.other
    var book = ""
    var solution: Solution?
    var check: Check?
    /// The other answer, when two solutions or the book disagree.
    var other: String?
    /// How long it took and which model, shown small under the solution.
    var timing: String?
    var stage = 0
    var due: Date
    var mastered = false
    var attempts: [Attempt] = []

    /// The book wins over Gemini.
    var answer: String {
        let b = book.trimmingCharacters(in: .whitespacesAndNewlines)
        return b.isEmpty ? (solution?.answers.line ?? "") : b
    }
    /// Never quiz on an answer that is in doubt.
    var quizzable: Bool {
        if !book.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return !answer.isEmpty && check != nil && check != .disagreed && (solution?.problem ?? "").isEmpty
    }
    var title: String {
        let t = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled problem" : t
    }
}

/// Subjects belong to the user: the app sorts things into them but never makes a new one.
enum Topics {
    /// Things that fit no subject. Shown as "Unsorted".
    static let other = "Other"
    private static let lock = NSLock()
    private static var saved: [Area: [String]] = [:]
    /// Set by the store, read while solving in the background.
    static var mine: [String] {
        let a = Area.now
        return lock.withLock { saved[a] } ?? starter(a)
    }
    static func set(_ s: [String], in a: Area) { lock.withLock { saved[a] = s } }
    static func starter(_ a: Area) -> [String] { a == .physics ? starter : electronics }
    /// These were in the first half until 1.3.
    static let electricity = ["Elektrostatik", "Elektrik Devreleri", "Manyetizma", "Elektromanyetik İndüksiyon"]
    /// Also finds subjects the user named, like "Elektrik Alan".
    static func isElectric(_ t: String) -> Bool {
        let s = t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US")).replacingOccurrences(of: "ı", with: "i")
        return ["elektr", "electr", "manyet", "magnet", "miknat", "induks", "induct", "kondans"].contains { s.contains($0) }
    }
    static let electronics = electricity + ["Temel Kavramlar ve Ohm Yasası", "Kirchhoff Yasaları", "Seri ve Paralel Devreler", "Thevenin ve Norton", "Kondansatörler",
                              "Bobinler", "RC, RL ve RLC Devreleri", "Alternatif Akım", "Diyotlar", "Doğrultucular ve Güç Kaynakları", "Transistörler",
                              "MOSFET'ler", "Yükselteçler", "Op-Amp'lar", "Filtreler", "Osilatörler", "Mantık Kapıları", "Sayısal Elektronik", "Ölçme ve Ölçü Aletleri"]
    private static let electronicIcons = ["plus.forwardslash.minus", "powerplug", "scope", "bolt.circle", "bolt", "arrow.triangle.branch", "rectangle.split.2x1", "equal.circle", "battery.100percent",
                                          "tornado", "waveform.path", "alternatingcurrent", "arrowtriangle.right", "powerplug", "cpu",
                                          "memorychip", "speaker.wave.2", "plus.forwardslash.minus", "line.3.horizontal.decrease", "metronome", "switch.2", "number", "gauge.with.needle"]
    static var all: [String] { mine + [other] }

    static let starter = firstList.filter { !electricity.contains($0) }
    /// What the first half had until 1.3.
    static let firstList = ["Vektörler", "Bir Boyutta Hareket", "İki Boyutta Hareket", "Newton'ın Hareket Yasaları", "Sürtünme ve Eğik Düzlem",
                          "Çembersel Hareket", "Kütle Çekimi", "İş, Güç ve Enerji", "İtme ve Momentum", "Tork ve Denge", "Basınç ve Kaldırma Kuvveti",
                          "Isı ve Sıcaklık", "Basit Harmonik Hareket", "Dalgalar", "Optik", "Elektrostatik", "Elektrik Devreleri", "Manyetizma",
                          "Elektromanyetik İndüksiyon", "Modern Fizik"]
    /// Names from version 1.0, in the order of `firstList`.
    static let old = ["Units and vectors", "Motion in a line", "Projectile motion", "Newton's laws", "Friction and inclines",
                      "Circular motion", "Gravity", "Work and energy", "Momentum", "Rotation and torque", "Fluids and pressure",
                      "Heat and gases", "Oscillations", "Waves and sound", "Light and optics", "Electrostatics",
                      "Electric circuits", "Magnetism", "Induction", "Modern physics"]
    private static let icons = ["arrow.up.right", "figure.run", "basketball", "arrow.left.and.right", "triangle", "arrow.trianglehead.clockwise",
                                "globe.europe.africa", "bolt", "circle.circle", "gearshape", "drop", "flame", "metronome", "waveform", "lightbulb",
                                "plus.forwardslash.minus", "powerplug", "scope", "bolt.circle", "atom"]

    static func equal(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "tr_TR")) == .orderedSame
    }
    static func match(_ s: String) -> String {
        let m = mine
        return m.first { $0 == s } ?? m.first { equal($0, s) } ?? other
    }
    static func show(_ t: String) -> String { t == other ? "Unsorted" : t }
    static func icon(_ t: String) -> String {
        if t == other { return "tray" }
        return firstList.firstIndex(of: t).map { icons[$0] } ?? electronics.firstIndex(of: t).map { electronicIcons[$0] } ?? "book"
    }
}

/// Turns leftover LaTeX into plain text, because the app shows plain text.
func clean(_ s: String) -> String {
    guard s.contains("\\") || s.contains("$") else { return s }
    var t = s
    let words: [(String, String)] = [
        ("\\times", "×"), ("\\cdot", "·"), ("\\Delta", "Δ"), ("\\theta", "θ"), ("\\mu", "μ"), ("\\alpha", "α"), ("\\beta", "β"),
        ("\\omega", "ω"), ("\\Omega", "Ω"), ("\\lambda", "λ"), ("\\pi", "π"), ("\\rho", "ρ"), ("\\approx", "≈"), ("\\circ", "°"),
        ("\\leq", "≤"), ("\\geq", "≥"), ("\\pm", "±"), ("\\Rightarrow", "→"), ("\\rightarrow", "→"), ("\\left", ""), ("\\right", ""),
        ("\\,", " "), ("$", ""),
    ]
    for (p, r) in [(#"\\d?frac\{([^{}]*)\}\{([^{}]*)\}"#, "($1)/($2)"), (#"\\sqrt\{([^{}]*)\}"#, "√($1)"), (#"\\(?:text|mathrm|vec)\{([^{}]*)\}"#, "$1")] {
        t = t.replacingOccurrences(of: p, with: r, options: .regularExpression)
    }
    for (a, b) in words { t = t.replacingOccurrences(of: a, with: b) }
    return t.replacingOccurrences(of: "^°", with: "°")
}
