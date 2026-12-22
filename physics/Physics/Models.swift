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

    init(name: String, formula: String, meaning: String, topic: String = Topics.other, problem: UUID? = nil) {
        self.name = name; self.formula = formula; self.meaning = meaning; self.topic = topic; self.problem = problem
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = clean(try c.decode(String.self, forKey: .name))
        formula = clean(try c.decodeIfPresent(String.self, forKey: .formula) ?? "")
        meaning = clean(try c.decodeIfPresent(String.self, forKey: .meaning) ?? "")
        topic = try c.decodeIfPresent(String.self, forKey: .topic).map(Topics.match) ?? Topics.other
        problem = try c.decodeIfPresent(UUID.self, forKey: .problem)
    }

    static func key(_ s: String) -> String { s.lowercased().filter { !$0.isWhitespace && !"·*×()'’.-".contains($0) } }
    func same(as f: Formula) -> Bool {
        Self.key(name) == Self.key(f.name) || (!formula.isEmpty && Self.key(formula) == Self.key(f.formula))
    }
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

enum Topics {
    static let other = "Other"
    static let all = ["Units and vectors", "Motion in a line", "Projectile motion", "Newton's laws", "Friction and inclines",
                      "Circular motion", "Gravity", "Work and energy", "Momentum", "Rotation and torque", "Fluids and pressure",
                      "Heat and gases", "Oscillations", "Waves and sound", "Light and optics", "Electrostatics",
                      "Electric circuits", "Magnetism", "Induction", "Modern physics", other]
    static func match(_ s: String) -> String { all.first { $0.lowercased() == s.lowercased() } ?? other }
    static func icon(_ t: String) -> String {
        switch t {
        case "Units and vectors": "ruler"
        case "Motion in a line": "figure.run"
        case "Projectile motion": "basketball"
        case "Newton's laws": "arrow.left.and.right"
        case "Friction and inclines": "triangle"
        case "Circular motion": "arrow.trianglehead.clockwise"
        case "Gravity": "globe.europe.africa"
        case "Work and energy": "bolt"
        case "Momentum": "circle.circle"
        case "Rotation and torque": "gearshape"
        case "Fluids and pressure": "drop"
        case "Heat and gases": "flame"
        case "Oscillations": "metronome"
        case "Waves and sound": "waveform"
        case "Light and optics": "lightbulb"
        case "Electrostatics": "plus.forwardslash.minus"
        case "Electric circuits": "powerplug"
        case "Magnetism": "scope"
        case "Induction": "bolt.circle"
        case "Modern physics": "atom"
        default: "questionmark"
        }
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
