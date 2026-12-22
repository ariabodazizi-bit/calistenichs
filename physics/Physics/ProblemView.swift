import SwiftUI

struct ProblemView: View {
    let id: UUID
    @EnvironmentObject var store: Store
    @EnvironmentObject var solver: Solver
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deleting = false
    @State private var quiz = false
    @State private var chat = false

    var body: some View {
        Group {
            if let p = store.problem(id) { content(p) } else { Backdrop() }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ p: Problem) -> some View {
        Page {
            Text(Topics.show(p.topic)).font(.display(28)).foregroundStyle(Theme.ivory)
            Card {
                Text(p.text).textSelection(.enabled)
                if !p.diagram.isEmpty { Text(p.diagram).font(.subheadline).foregroundStyle(.secondary) }
            }
            if let d = store.photoData(p), let i = UIImage(data: d) { ZoomPhoto(image: i) }

            if let w = solver.working[id] {
                Card {
                    HStack(spacing: 12) { ProgressView(); Text(w) }
                    Text(p.solution == nil ? "Keep the app open." : "You can read the solution below, but the answer isn't checked yet.").font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                if let e = solver.errors[id] {
                    Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Couldn't solve it", text: e)
                }
                if p.solution == nil {
                    BigButton(title: "Solve it") { solver.solve(id, store: store) }
                } else {
                    trust(p)
                }
            }

            if let s = p.solution {
                if !p.answer.isEmpty {
                    Card(fill: p.quizzable ? Theme.wine : Theme.card) {
                        Text(!p.quizzable ? "Possible answer" : p.book.isEmpty ? "Answer" : "Answer from your book").font(.subheadline).foregroundStyle(Theme.ivory.opacity(0.75))
                        Text(p.answer).font(.display(26)).foregroundStyle(Theme.ivory).textSelection(.enabled)
                    }
                }
                SolutionView(s: s)
                BigButton(title: "Ask Ten about this", icon: "bubble.left.fill", fill: Theme.raised) { chat = true }
                if let t = p.timing { Text(t).font(.caption).foregroundStyle(.secondary) }
                if p.quizzable, solver.working[id] == nil { BigButton(title: "Practice it now", fill: Theme.raised) { quiz = true } }
            }
        }
        .toolbar {
            Menu("More", systemImage: "ellipsis") {
                Button("Edit", systemImage: "pencil") { editing = true }
                if p.solution != nil { Button("Solve again", systemImage: "arrow.clockwise") { solver.solve(id, store: store) } }
                let other: Area = store.area == .physics ? .electronics : .physics
                Button("Move to \(other.title)", systemImage: other.icon) {
                    let to = Store.of(other)
                    dismiss(); store.moveOver(id, to: to)
                    Task { try? await Trainer.sort(to) }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
            }.disabled(solver.working[id] != nil)
        }
        .confirmationDialog("Delete this problem?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { dismiss(); store.delete(id) }
        }
        .sheet(isPresented: $chat) { ChatView(problem: id) }
        .sheet(isPresented: $editing) { EditView(p: p) }
        .fullScreenCover(isPresented: $quiz) { QuizView(ids: [id]) }
    }

    /// Says plainly how sure the answer is.
    @ViewBuilder private func trust(_ p: Problem) -> some View {
        if let w = p.solution?.problem, !w.isEmpty {
            Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Something is missing in the problem", text: w)
            BigButton(title: "Fix the text", fill: Theme.raised) { editing = true }
        }
        switch p.check {
        case .book:
            Notice(icon: "checkmark.seal.fill", color: Theme.good, title: "Matches your book", text: "Gemini solved it without seeing your book's answer and got the same.")
        case .agreed:
            Notice(icon: "checkmark.circle.fill", color: Theme.good, title: "Solved twice, same answer", text: "Very likely right. Your book's answer would make it sure.")
        case .bookAfter:
            Notice(icon: "book.fill", color: Theme.warn, title: "Explained from your book's answer",
                   text: "Gemini first got \(p.other.map { $0.isEmpty ? "no answer" : $0 } ?? "something else"). After seeing your book it found this way, so read the steps carefully.")
        case .bookFailed:
            Notice(icon: "xmark.octagon.fill", color: Theme.warn, title: "Can't get to your book's answer",
                   text: "Don't trust these steps. They give \(p.solution?.answers.line ?? "no answer"). " + (p.other ?? "Check the numbers in the problem, or ask your teacher."))
            BigButton(title: "Check the text and answer", fill: Theme.raised) { editing = true }
        case .disagreed:
            Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Not sure about this one",
                   text: "It was solved twice with different answers: \(p.solution?.answers.line ?? "") and \(p.other ?? ""). It won't be in your quizzes until this is settled.")
            BigButton(title: "Add the correct answer", fill: Theme.raised) { editing = true }
        case .once:
            Notice(icon: "exclamationmark.circle.fill", color: Theme.warn, title: "Solved only once", text: "The second check couldn't run, so the answer may be wrong.")
            BigButton(title: "Check it again", fill: Theme.raised) { solver.solve(id, store: store) }
        case .majority:
            Notice(icon: "exclamationmark.circle.fill", color: Theme.warn, title: "2 of 3 solutions agree",
                   text: "One solution gave \(p.other ?? "something else") instead. Probably right, but check it with your book.")
        case nil:
            Notice(icon: "exclamationmark.circle.fill", color: Theme.warn, title: "Not checked yet", text: "The check was interrupted, so the answer may be wrong.")
            BigButton(title: "Check it now", fill: Theme.raised) { solver.solve(id, store: store) }
        }
    }
}

struct SolutionView: View {
    let s: Solution
    var body: some View {
        SectionTitle("The idea")
        Text(s.idea)
        SectionTitle("Step by step")
        ForEach(Array(s.steps.enumerated()), id: \.offset) { i, st in
            Card {
                Text("\(i + 1). \(st.title)").font(.headline).foregroundStyle(Theme.ivory)
                Text(st.text).foregroundStyle(.secondary)
                if let m = st.math, !m.isEmpty {
                    Text(m).font(.system(.body, design: .serif).weight(.medium)).foregroundStyle(Theme.rose).textSelection(.enabled)
                }
            }
        }
        if let t = s.trap, !t.isEmpty { Notice(icon: "lightbulb.fill", color: Theme.rose, title: "Common mistake", text: t) }
    }
}

struct EditView: View {
    @State var p: Problem
    @EnvironmentObject var store: Store
    @EnvironmentObject var solver: Solver
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Page {
                if let d = store.photoData(p), let i = UIImage(data: d) { ZoomPhoto(image: i) }
                SectionTitle("Problem")
                Field(placeholder: "Problem", text: $p.text, lines: 4...30)
                SectionTitle("Figure")
                Field(placeholder: "Describe the figure, if there is one", text: $p.diagram, lines: 2...20)
                SectionTitle("Correct answer from your book")
                Field(placeholder: "Example: 5 m/s", text: $p.book)
                HStack {
                    Text("Subject")
                    Spacer()
                    Picker("Subject", selection: $p.topic) { ForEach(Topics.all, id: \.self) { Text(Topics.show($0)) } }
                }
            }
            .navigationTitle("Edit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(p.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        .interactiveDismissDisabled()
    }

    private func save() {
        guard let old = store.problem(p.id) else { return dismiss() }
        let changed = old.text != p.text || old.diagram != p.diagram || old.book != p.book
        store.update(p.id) { q in
            q.text = p.text; q.diagram = p.diagram; q.book = p.book.trimmingCharacters(in: .whitespacesAndNewlines); q.topic = p.topic
            // An answer to the old version would be misleading.
            if changed { q.solution = nil; q.check = nil; q.other = nil }
        }
        if changed { solver.solve(p.id, store: store) }
        dismiss()
    }
}
