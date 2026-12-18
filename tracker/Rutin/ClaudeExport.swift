import AppIntents
import SwiftUI
import UniformTypeIdentifiers

extension Store {
    /// Claude'un okuyacağı, insan tarafından da okunabilir özet (son 4 hafta + program).
    func claudeSummary() -> String {
        var s = "# Rutin verisi\n\nOluşturulma: \(Date().formatted(date: .abbreviated, time: .shortened))\n"
        s += "Hafta Cumartesi başlar, Perşembe biter. Cuma dinlenme günü.\n"
        s += "Hedefler: Dil \(data.languageGoal) dk/gün, Fizik \(data.physicsGoal) dk/gün.\n\n## Haftalık program\n"
        for wd in Day.order {
            let items = (data.program[String(wd)] ?? []).map { "\($0.title) [\($0.category.title)] \($0.targetMinutes > 0 ? fmtMin($0.targetMinutes) : "tik")" }
            s += "- \(Day.name(wd)): \(items.isEmpty ? "-" : items.joined(separator: "; "))\n"
        }
        let start = Day.weekStart(Date())
        for w in 0..<4 {
            let ws = Day.cal.date(byAdding: .day, value: -7 * w, to: start)!
            let k = weekKey(ws)
            s += "\n## \(Day.pretty(ws)) haftası\n"
            s += "Hafta puanı: \(data.weekRatings[k].map { "\($0)/10" } ?? "-")"
            if let a = weekAverage(ws) { s += ", gün ortalaması: \(String(format: "%.1f", a))" }
            if let n = data.weekNotes[k], !n.isEmpty { s += "\nHafta notu: \(n)" }
            s += "\n"
            for d in Day.weekDays(ws) where !Day.isRest(d) && d <= Date() {
                let l = log(d)
                let cats = Category.allCases.compactMap { c -> String? in
                    let m = categoryMinutes(c, on: d); return m > 0 ? "\(c.title) \(m)dk" : nil
                }
                let undone = plan(for: d).filter { !isDone($0, on: d) }.map(\.title)
                s += "- \(Day.pretty(d)): %\(Int(progress(d) * 100)) tamam, puan \(l.rating.map { "\($0)/10" } ?? "-")"
                if !cats.isEmpty { s += ", " + cats.joined(separator: ", ") }
                if !undone.isEmpty { s += ", yapılmayan: " + undone.joined(separator: ", ") }
                if !l.note.isEmpty { s += ", not: \(l.note)" }
                s += "\n"
            }
        }
        let recent = data.sessions.filter { $0.date > Date().addingTimeInterval(-28 * 86400) && !$0.label.isEmpty }
        if !recent.isEmpty {
            s += "\n## Dil / Fizik oturumları (son 4 hafta)\n"
            for sess in recent.sorted(by: { $0.date > $1.date }) {
                s += "- \(Day.key(sess.date)) \(sess.kind.title) · \(sess.label) · \(sess.minutes) dk\n"
            }
        }
        return s
    }
}

struct ExportForClaudeIntent: AppIntent {
    static var title: LocalizedStringResource = "Rutin özetini dışa aktar"
    static var description = IntentDescription("Son 4 haftanın özetini Claude'un okuyabileceği bir dosya olarak verir.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let text = Store().claudeSummary()
        return .result(value: IntentFile(data: Data(text.utf8), filename: "rutin-ozet.md", type: .plainText))
    }
}

struct RutinShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ExportForClaudeIntent(),
                    phrases: ["\(.applicationName) özetini dışa aktar"],
                    shortTitle: "Rutin özeti",
                    systemImageName: "square.and.arrow.up")
    }
}
