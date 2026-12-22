import Foundation

/// Compares answers without AI where that is safe. nil means "can't tell".
enum Compare {
    static let tolerance = 0.015

    static func near(_ a: Double, _ b: Double) -> Bool {
        if a == b { return true }
        let m = max(abs(a), abs(b))
        return m < 1e-30 || abs(a - b) / m <= tolerance
    }

    /// Reads "5 m/s", "1,5 N", "3 x 10^8 m/s", "-1/2". Returns nil when it isn't one clear number.
    static func number(_ raw: String) -> (value: Double, unit: String)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let sup: [Character: String] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-"]
        s = s.replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "≈", with: "")
        // "v = 5 m/s" → "5 m/s"
        if let eq = s.lastIndex(of: "=") { s = String(s[s.index(after: eq)...]) }
        s = s.trimmingCharacters(in: .whitespaces)
        // superscript powers of ten only
        if let r = s.range(of: #"10[⁻⁰¹²³⁴⁵⁶⁷⁸⁹]+"#, options: .regularExpression) {
            let exp = s[r].dropFirst(2).map { sup[$0] ?? "" }.joined()
            s.replaceSubrange(r, with: "10^" + exp)
        }
        let pattern = #"^([+-]?\d+(?:[.,]\d+)?)(?:\s*/\s*(\d+(?:[.,]\d+)?))?(?:\s*[x×*·]\s*10\s*\^\s*[({]?([+-]?\d+)[)}]?|[eE]([+-]?\d+))?\s*(.*)$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func g(_ i: Int) -> String? { Range(m.range(at: i), in: s).map { String(s[$0]) } }
        guard let head = g(1) else { return nil }
        // "1,500" could be 1500 or 1.5
        func plain(_ t: String) -> Double? {
            if t.range(of: #"^[+-]?[1-9]\d{0,2},\d{3}$"#, options: .regularExpression) != nil { return nil }
            return Double(t.replacingOccurrences(of: ",", with: "."))
        }
        guard var v = plain(head) else { return nil }
        if let d = g(2) { guard let x = plain(d), x != 0 else { return nil }; v /= x }
        if let e = g(3) ?? g(4), let n = Double(e) { v *= pow(10, n) }
        let unit = g(5) ?? ""
        // More digits left over: a list, a range, a root or an expression. A power inside a unit is fine.
        let rest = unit.replacingOccurrences(of: #"\^?-?[23]"#, with: "", options: .regularExpression)
        if rest.contains(where: { $0.isNumber && sup[$0] == nil }) || unit.contains("√") || unit.contains("π") || unit.contains(";") || unit.contains("±") { return nil }
        return (v, normalUnit(unit))
    }

    static func normalUnit(_ u: String) -> String {
        var s = u.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .,"))
        for (a, b) in [("²", "2"), ("³", "3"), ("^", ""), (" ", ""), ("·", ""), ("*", ""), ("newtons", "n"), ("newton", "n"), ("joules", "j"), ("joule", "j"),
                       ("meters", "m"), ("meter", "m"), ("seconds", "s"), ("second", "s"), ("sec", "s"), ("degrees", "°"), ("ohms", "ω"), ("ohm", "ω"), ("μ", "µ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        // m and M, or mW and MW, must not become the same unit
        return s + (u.contains("M") ? "|M" : "")
    }

    static func letter(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: " .()\n")).uppercased()
        return t.count == 1 && "ABCDE".contains(t) ? t : nil
    }

    /// Something a person typed (from the book or in a quiz) against an answer.
    static func typed(_ t: String, matches answers: [Answer]) -> Bool? {
        guard answers.count == 1, let a = answers.first else { return nil }
        if let c = a.choice.flatMap(letter), let l = letter(t) { return c == l }
        return texts(t, a.text)
    }

    static func texts(_ x: String, _ y: String) -> Bool? {
        func flat(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }
        if !flat(x).isEmpty, flat(x) == flat(y) { return true }
        guard let a = number(x), let b = number(y) else { return nil }
        if a.unit == b.unit { return near(a.value, b.value) }
        // A missing unit is fine when the number fits; otherwise it might just be another unit.
        if (a.unit.isEmpty || b.unit.isEmpty) && near(a.value, b.value) { return true }
        return nil
    }

    /// Two separate solutions.
    static func solutions(_ x: [Answer], _ y: [Answer]) -> Bool? {
        guard !x.isEmpty, x.count == y.count else { return nil }
        if x.count == 1 {
            let cx = x[0].choice.flatMap(letter), cy = y[0].choice.flatMap(letter)
            if let cx, let cy { return cx == cy }
            if let t = texts(x[0].text, y[0].text) { return t }
            if let a = x[0].si, let b = y[0].si { return near(a, b) ? true : nil }
            return nil
        }
        // Several parts: only a full match in the same order is certain.
        return zip(x, y).allSatisfy { solutions([$0], [$1]) == true } ? true : nil
    }
}
