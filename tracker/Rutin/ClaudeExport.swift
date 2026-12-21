import AppIntents
import SwiftUI
import UniformTypeIdentifiers

extension Store {
    /// Readable summary (plan + last 4 weeks) for Claude.
    func claudeSummary() -> String {
        var s = "# 10/10 data\n\nGenerated: \(Date().formatted(date: .abbreviated, time: .shortened))\n"
        s += "Week runs Sunday to Thursday. Friday and Saturday are off.\n"
        if let st = data.startDate { s += "Started: \(Day.pretty(st)).\n" }
        s += "Current streak: \(streak()) days.\n\n## Weekly plan\n"
        for wd in Day.order {
            let items = (data.program[String(wd)] ?? []).map { "\($0.title) [\($0.category.title)] \($0.targetMinutes > 0 ? fmtMin($0.targetMinutes) : "check")" }
            s += "- \(Day.name(wd)): \(items.isEmpty ? "-" : items.joined(separator: "; "))\n"
        }
        let start = Day.weekStart(Date())
        for w in 0..<4 {
            let ws = Day.cal.date(byAdding: .day, value: -7 * w, to: start)!
            if let st = data.startDate, ws < Day.weekStart(st) { break }
            let k = weekKey(ws)
            s += "\n## Week of \(Day.pretty(ws))\n"
            s += "Week rating: \(data.weekRatings[k].map { "\($0)/10" } ?? "-")"
            if let a = weekAverage(ws) { s += ", daily average: \(String(format: "%.1f", a))" }
            if let n = data.weekNotes[k], !n.isEmpty { s += "\nWeek note: \(n)" }
            s += "\n"
            for d in Day.weekDays(ws) where !Day.isRest(d) && d <= Date() && !isBeforeStart(d) {
                let l = log(d)
                let cats = Category.allCases.compactMap { c -> String? in
                    let m = minutes(c, on: d); return m > 0 ? "\(c.title) \(m)min" : nil
                }
                let undone = plan(for: d).filter { !isDone($0, on: d) }.map(\.title)
                s += "- \(Day.pretty(d)): \(Int(progress(d) * 100))% done, rating \(l.rating.map { "\($0)/10" } ?? "-")"
                if !cats.isEmpty { s += ", " + cats.joined(separator: ", ") }
                if !undone.isEmpty { s += ", not done: " + undone.joined(separator: ", ") }
                if !l.note.isEmpty { s += ", note: \(l.note)" }
                s += "\n"
            }
        }
        let upcoming = agenda.filter { !$0.done && $0.date > Date().addingTimeInterval(-86400) }.sorted { $0.date < $1.date }
        if !upcoming.isEmpty {
            s += "\n## Upcoming agenda\n"
            for a in upcoming {
                s += "- \(Day.key(a.date))\(a.hasTime ? " " + a.date.formatted(date: .omitted, time: .shortened) : "") [\(a.kind.title)] \(a.title)"
                if !a.place.isEmpty { s += " @ \(a.place)" }
                if !a.notes.isEmpty { s += ": \(a.notes.replacingOccurrences(of: "\n", with: " "))" }
                s += "\n"
            }
        }
        let recent = data.sessions.filter { $0.date > Date().addingTimeInterval(-28 * 86400) && !$0.label.isEmpty }
        if !recent.isEmpty {
            s += "\n## Focus sessions (last 4 weeks)\n"
            for sess in recent.sorted(by: { $0.date > $1.date }) {
                s += "- \(Day.key(sess.date)) \(sess.kind.title) · \(sess.label) · \(sess.minutes) min\n"
            }
        }
        return s
    }
}

struct ExportForClaudeIntent: AppIntent {
    static var title: LocalizedStringResource = "Export 10/10 summary"
    static var description = IntentDescription("Returns the last 4 weeks as a file Claude can read.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let text = Store.shared.claudeSummary()
        return .result(value: IntentFile(data: Data(text.utf8), filename: "10of10-summary.md", type: .plainText))
    }
}

struct FocusRunningIntent: AppIntent {
    static var title: LocalizedStringResource = "Is focus timer running"
    static var description = IntentDescription("Opens 10/10 by itself while a focus timer is running. Does nothing otherwise.")
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let running = Store.shared.data.timer != nil
        if running { try await continueInForeground(alwaysConfirm: false) }
        return .result(value: running)
    }
}

struct TenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AskTenIntent(),
                    phrases: ["Ask \(.applicationName)", "Talk to \(.applicationName)"],
                    shortTitle: "Ask Ten",
                    systemImageName: "bubble.left.and.text.bubble.right.fill")
        AppShortcut(intent: TodayBriefIntent(),
                    phrases: ["What's my day in \(.applicationName)", "What should I do today in \(.applicationName)"],
                    shortTitle: "What's my day",
                    systemImageName: "sun.max.fill")
        AppShortcut(intent: FocusRunningIntent(),
                    phrases: ["Is \(.applicationName) focus running"],
                    shortTitle: "Focus running?",
                    systemImageName: "lock.fill")
        AppShortcut(intent: ExportForClaudeIntent(),
                    phrases: ["Export \(.applicationName) summary"],
                    shortTitle: "Export summary",
                    systemImageName: "square.and.arrow.up")
    }
}
