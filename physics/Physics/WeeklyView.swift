import SwiftUI

/// Makes the quiz in the background, so you can look at other screens meanwhile.
@MainActor
final class WeeklyMaker: ObservableObject {
    private static let all = Dictionary(uniqueKeysWithValues: Area.allCases.map { ($0, WeeklyMaker()) })
    static func of(_ a: Area) -> WeeklyMaker { all[a]! }
    @Published private(set) var step: String?
    func make(_ store: Store) {
        guard step == nil else { return }
        let m = store.weekMaterial()
        guard !m.problems.isEmpty || !m.formulas.isEmpty else { return }
        step = "Getting this week's problems"
        let awake = Awake()
        Task {
            defer { step = nil; awake.end() }
            let q = await Area.$bound.withValue(store.area) { await Trainer.weekly(m.problems, m.formulas) { self.step = $0 } }
            store.addWeekly(q)
        }
    }
}

struct WeeklyCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var maker = WeeklyMaker.of(.selected)
    @State private var open = false

    var body: some View {
        let m = store.weekMaterial()
        Group {
            if let s = maker.step {
                Card {
                    Text("Weekly quiz").font(.display(22)).foregroundStyle(Theme.ivory)
                    HStack(spacing: 12) { ProgressView(); Text(s).foregroundStyle(.secondary) }
                    Text("This can take a few minutes. Keep the app open.").font(.footnote).foregroundStyle(.secondary)
                }
            } else if let q = store.weekly, !q.finished {
                Card(fill: Theme.wine) {
                    Text("Weekly quiz").font(.display(22)).foregroundStyle(Theme.ivory)
                    Text("\(q.items.filter { $0.right != nil }.count) of \(q.items.count) done").foregroundStyle(Theme.ivory.opacity(0.8))
                    BigButton(title: q.items.contains { $0.right != nil } ? "Continue" : "Start weekly quiz", fill: Theme.ivory, ink: Theme.ink) { open = true }
                }
            } else if !m.problems.isEmpty || !m.formulas.isEmpty {
                let ready = store.weeklyReady()
                Card(fill: ready ? Theme.wine : Theme.card) {
                    Text("Weekly quiz").font(.display(22)).foregroundStyle(Theme.ivory)
                    Text((ready ? "Ready: " : "This week so far: ") + count(m.problems.count, "problem") + " and " + count(m.formulas.count, "formula")).foregroundStyle(ready ? Theme.ivory.opacity(0.8) : .secondary)
                    BigButton(title: ready ? "Make my quiz" : "Make it now", fill: ready ? Theme.ivory : Theme.raised, ink: ready ? Theme.ink : Theme.ivory) { maker.make(store) }
                    if !ready { Text("Or wait for \(Calendar.current.weekdaySymbols[store.quizDay - 1]).").font(.footnote).foregroundStyle(.secondary) }
                }
            }
        }
        .fullScreenCover(isPresented: $open) { WeeklyView() }
    }
    private func count(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
}

struct WeeklyView: View {
    var demo: (typed: String, shown: Bool)?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var shown = false

    var body: some View {
        NavigationStack {
            Group {
                if let q = store.weekly {
                    if let i = q.items.firstIndex(where: { $0.right == nil }) { question(q.items[i]).navigationTitle("\(i + 1) of \(q.items.count)").id(i) } else { results(q) }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { if let demo { typed = demo.typed; shown = demo.shown } }
    }

    private func question(_ q: WeeklyQuiz.Item) -> some View {
        Page {
            Text(Topics.show(q.topic)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.rose)
            Text(q.formula != nil ? "Do you remember this?" : q.newNumbers ? "Same idea, new numbers" : "Try it again").font(.display(28)).foregroundStyle(Theme.ivory)
            Card { Text(q.text).font(q.formula != nil ? .display(22) : .body) }
            if !shown {
                Text(q.formula != nil ? "Write the formula or the rule, on paper or here." : "Solve it on paper first.").foregroundStyle(.secondary)
                Field(placeholder: q.formula != nil ? "The formula" : "Your answer, with the unit", text: $typed)
                BigButton(title: "Show the answer") { withAnimation(.snappy) { shown = true } }
            } else {
                let empty = typed.trimmingCharacters(in: .whitespaces).isEmpty
                let same = check(q)
                let verdict: Bool? = empty ? nil : same
                Card(fill: Theme.wine) {
                    Text(q.answers.line).font(.display(26)).foregroundStyle(Theme.ivory)
                    if let f = q.formula, !f.formula.isEmpty, !f.meaning.isEmpty { Text(f.meaning).foregroundStyle(Theme.ivory.opacity(0.85)) }
                    if !empty { Text("You wrote \(typed)").foregroundStyle(Theme.ivory.opacity(0.85)) }
                }
                Text(verdict == true ? "That matches. Nice." : verdict == false ? "That doesn't match." : "Compare it with yours. Did you get it?").font(.headline)
                HStack(spacing: 10) {
                    BigButton(title: "I got it wrong", fill: verdict == false ? Theme.crimson : Theme.raised) { next(q, false) }
                    BigButton(title: "I got it right", fill: verdict == true ? Theme.good : Theme.raised, ink: verdict == true ? Theme.ink : Theme.ivory) { next(q, true) }
                }
                if q.formula == nil, let s = q.solution { SolutionView(s: s) }
            }
        }
    }

    /// nil when only you can tell, like a rule in your own words.
    private func check(_ q: WeeklyQuiz.Item) -> Bool? {
        guard let f = q.formula else { return Compare.typed(typed, matches: q.answers) }
        return Formula.key(typed) == Formula.key(f.formula) ? true : nil
    }

    private func results(_ q: WeeklyQuiz) -> some View {
        let wrong = q.items.filter { $0.right == false }
        return Page {
            Text("\(q.items.count - wrong.count) of \(q.items.count) right").font(.display(34)).foregroundStyle(Theme.ivory).padding(.top, 20)
            SectionTitle("By subject")
            ForEach(Topics.all.filter { t in q.items.contains { $0.topic == t } }, id: \.self) { t in
                let all = q.items.filter { $0.topic == t }
                Card { HStack { Label(Topics.show(t), systemImage: Topics.icon(t)); Spacer(); Text("\(all.filter { $0.right == true }.count) of \(all.count)").font(.headline) } }
            }
            if !wrong.isEmpty {
                SectionTitle("Look at these again")
                ForEach(wrong) { w in
                    Card {
                        Text(w.text).lineLimit(3).foregroundStyle(Theme.ivory)
                        Text(w.answers.line).font(.system(.body, design: .serif).weight(.medium)).foregroundStyle(Theme.rose)
                    }
                }
            }
            BigButton(title: "Close") { dismiss() }.padding(.top, 10)
        }
    }

    private func next(_ q: WeeklyQuiz.Item, _ right: Bool) {
        withAnimation(.snappy) { store.answerWeekly(q.id, right: right); typed = ""; shown = false }
    }
}
