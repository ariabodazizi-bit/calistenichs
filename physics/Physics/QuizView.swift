import SwiftUI

struct QuizView: View {
    /// Kept from the start: the due list gets shorter while you answer.
    @State private var ids: [UUID]
    private let demoTyped: String?
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var at = 0
    @State private var typed = ""
    @State private var shown = false
    @State private var fresh: (text: String, solution: Solution)?
    @State private var making: String?
    @State private var makingTask: Task<Void, Never>?
    @State private var error: String?
    @State private var right = 0
    @State private var answered = 0

    init(ids: [UUID], demoTyped: String? = nil) {
        _ids = State(initialValue: ids)
        self.demoTyped = demoTyped
    }

    var body: some View {
        NavigationStack {
            Group {
                if at < ids.count, let p = store.problem(ids[at]) { question(p) } else { finish }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { makingTask?.cancel(); dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { if let demoTyped { typed = demoTyped; shown = true } }
    }

    private func question(_ p: Problem) -> some View {
        Page {
            Text(fresh == nil ? "Try it again" : "Same idea, new numbers").font(.display(28)).foregroundStyle(Theme.ivory)
            Card {
                Text(fresh?.text ?? p.text)
                if fresh == nil, !p.diagram.isEmpty { Text(p.diagram).font(.subheadline).foregroundStyle(.secondary) }
            }
            if fresh == nil, !shown, let d = store.photoData(p), let i = UIImage(data: d) {
                DisclosureGroup("Show my photo") { ZoomPhoto(image: i).padding(.top, 8) }.foregroundStyle(.secondary)
            }
            if let making {
                Card {
                    HStack(spacing: 12) { ProgressView(); Text(making) }
                    Text("It gets solved twice first, so you only see it if the answer is sure.").font(.footnote).foregroundStyle(.secondary)
                    Button("Use the original instead") { makingTask?.cancel(); self.making = nil }
                }
            } else if !shown {
                Text("Solve it on paper first.").foregroundStyle(.secondary)
                Field(placeholder: "Your answer, with the unit", text: $typed)
                BigButton(title: "Check my answer") { withAnimation(.snappy) { shown = true } }
                if fresh == nil {
                    BigButton(title: "Give me new numbers", icon: "shuffle", fill: Theme.raised) { make(p) }
                }
                if let error { Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "No new problem", text: error) }
            } else {
                result(p)
            }
        }
        .navigationTitle("\(at + 1) of \(ids.count)")
        .id("\(at)\(fresh == nil)")
    }

    @ViewBuilder private func result(_ p: Problem) -> some View {
        let answers = fresh?.solution.answers ?? (p.book.isEmpty ? p.solution?.answers ?? [] : [Answer(text: p.book, choice: Compare.letter(p.book))])
        let verdict = typed.trimmingCharacters(in: .whitespaces).isEmpty ? nil : Compare.typed(typed, matches: answers)
        Card(fill: Theme.wine) {
            Text("Correct answer").font(.subheadline).foregroundStyle(Theme.ivory.opacity(0.75))
            Text(fresh?.solution.answers.line ?? p.answer).font(.display(26)).foregroundStyle(Theme.ivory)
            if !typed.isEmpty { Text("You wrote \(typed)").foregroundStyle(Theme.ivory.opacity(0.85)) }
        }
        Text(verdict == true ? "That matches. Nice." : verdict == false ? "That doesn't match." : "Compare it with yours. Did you get it?").font(.headline)
        // The app suggests, you decide: it can't read every way of writing an answer.
        HStack(spacing: 10) {
            BigButton(title: "I got it wrong", fill: verdict == false ? Theme.crimson : Theme.raised) { next(p, false) }
            BigButton(title: "I got it right", fill: verdict == true ? Theme.good : Theme.raised, ink: verdict == true ? Theme.ink : Theme.ivory) { next(p, true) }
        }
        if fresh == nil, p.check == .bookFailed {
            Notice(icon: "xmark.octagon.fill", color: Theme.warn, title: "No good solution for this one", text: "Gemini couldn't get to your book's answer.")
        } else if let s = fresh?.solution ?? p.solution { SolutionView(s: s) }
    }

    private var finish: some View {
        Page {
            Text("Done").font(.display(36)).foregroundStyle(Theme.ivory).padding(.top, 40)
            Text("\(right) of \(answered) right.").font(.title3)
            Text(right == answered ? "They come back later, after a longer break." : "The ones you missed come back tomorrow.").foregroundStyle(.secondary)
            BigButton(title: "Close") { dismiss() }.padding(.top, 10)
        }
    }

    private func next(_ p: Problem, _ ok: Bool) {
        store.record(p.id, right: ok, newNumbers: fresh != nil)
        answered += 1; if ok { right += 1 }
        withAnimation(.snappy) { at += 1; typed = ""; shown = false; fresh = nil; error = nil }
    }

    private func make(_ p: Problem) {
        error = nil; making = "Writing a similar problem"
        makingTask = Task {
            let awake = Awake()
            defer { awake.end() }
            do {
                let f = try await Trainer.fresh(from: p) { if !Task.isCancelled { making = $0 } }
                if !Task.isCancelled { fresh = f; typed = ""; making = nil }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription; making = nil } }
        }
    }
}
