import SwiftUI

@MainActor
final class ChatBrain: ObservableObject {
    private static let all = Dictionary(uniqueKeysWithValues: Area.allCases.map { ($0, ChatBrain(store: .of($0))) })
    static func of(_ a: Area) -> ChatBrain { all[a]! }
    let store: Store
    /// What Ten is writing now, by chat.
    @Published private(set) var writing: [String: String] = [:]
    @Published var errors: [String: String] = [:]
    init(store: Store) { self.store = store }

    func send(_ text: String, key: String, problem: UUID?) async {
        guard writing[key] == nil else { return }
        store.setChat(key, store.chat(key) + [ChatLine(mine: true, text: text)])
        await answer(key: key, problem: problem)
    }

    /// Also used by "Try again", when the question is saved but has no answer.
    func answer(key: String, problem: UUID?) async {
        guard writing[key] == nil, store.chat(key).last?.mine == true else { return }
        writing[key] = ""; errors[key] = nil
        defer { writing[key] = nil }
        var recent = Array(store.chat(key).suffix(16))
        while recent.first?.mine == false { recent.removeFirst() }
        do {
            let t = try await Gemini.talk(recent, system: system(problem)) { self.writing[key] = $0 }
            store.setChat(key, store.chat(key) + [ChatLine(mine: false, text: t)])
        } catch {
            let d = (error as? AIError)?.details ?? ""
            errors[key] = error.localizedDescription + (d.isEmpty ? "" : "\n\n" + d)
        }
    }

    private func system(_ id: UUID?) -> String {
        var s = """
        You are Ten, a friendly \(store.area.rawValue) tutor in an app where a high school student saves problems they got wrong.
        Answer in the language the student writes in. Keep it short: a few sentences, or a few short lines for a calculation. Use simple words.
        Work out every calculation carefully and check units before you answer. If you are not sure, say so. Never invent a formula.
        If the student is stuck on a problem, help them see the next step first, but give the full solution when they ask for it.
        \(Trainer.style)
        """
        func full(_ p: Problem) -> String {
            var t = "PROBLEM: \(p.text)\n"
            if !p.diagram.isEmpty { t += "FIGURE: \(p.diagram)\n" }
            if !p.book.isEmpty { t += "ANSWER FROM THE BOOK (correct): \(p.book)\n" }
            if let sol = p.solution {
                t += "SOLUTION IN THE APP" + (p.quizzable && p.check != .bookFailed ? "" : " (not sure, may be wrong)") + ": \(sol.idea) "
                t += sol.steps.map { "\($0.title): \($0.text) \($0.math ?? "")" }.joined(separator: " ") + " Answer: \(sol.answers.line)\n"
            }
            return t
        }
        if let id, let p = store.problem(id) { return s + "\n\nThe student is asking about this problem:\n" + full(p) }
        if !store.problems.isEmpty {
            s += "\n\nWeakest topics first: " + store.topicStats().prefix(5).map { "\($0.topic) (\($0.misses) misses)" }.joined(separator: ", ")
            s += "\nSaved problems, newest first:\n" + store.problems.prefix(25).map { "- [\($0.topic)] \($0.title.prefix(220)) Answer: \($0.quizzable ? $0.answer : "not sure yet")" }.joined(separator: "\n")
        }
        if !store.formulas.isEmpty { s += "\nFormulas they have used: " + store.formulas.suffix(60).map { "\($0.name): \($0.formula)" }.joined(separator: "; ") }
        return s
    }
}

struct ChatView: View {
    var problem: UUID?
    @EnvironmentObject var store: Store
    @ObservedObject private var brain = ChatBrain.of(.selected)
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var typing: Bool

    private var key: String { problem?.uuidString ?? "main" }
    private var ideas: [String] {
        if problem != nil { return ["Explain it more simply", "Why do we use this formula?", "Give me a hint, not the answer"] }
        guard let t = store.topicStats().first?.topic else { return [store.area == .physics ? "What is Newton's second law?" : "What is Ohm's law?", "How do I start a hard problem?"] }
        return ["Explain \(t) simply", "Ask me a question about \(t)", "What should I study first?"]
    }

    var body: some View {
        let lines = store.chat(key), now = brain.writing[key]
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if lines.isEmpty {
                            VStack(spacing: 12) {
                                TenFace(size: 110)
                                Text(problem == nil ? "Ask me anything about \(store.area.title.lowercased())" : "What's unclear?").font(.display(24)).foregroundStyle(Theme.ivory)
                                Text(problem == nil ? "I know the problems you saved." : "I have this problem and its solution.").foregroundStyle(.secondary)
                                ForEach(ideas, id: \.self) { i in
                                    Button { send(i) } label: {
                                        Text(i).padding(.horizontal, 18).frame(minHeight: 44).background(Capsule().fill(Theme.raised)).foregroundStyle(Theme.ivory)
                                    }.buttonStyle(.plain)
                                }
                            }
                            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 30)
                        }
                        ForEach(lines) { bubble($0.text, mine: $0.mine) }
                        if let now {
                            if now.isEmpty { TenFace(size: 44, mood: .thinking).accessibilityHidden(false).accessibilityLabel("Ten is thinking") } else { bubble(now, mine: false) }
                        } else if let e = brain.errors[key] {
                            Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "No answer", text: e)
                        }
                        if now == nil, lines.last?.mine == true {
                            BigButton(title: "Try again", fill: Theme.raised) { Task { await brain.answer(key: key, problem: problem) } }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 18).padding(.vertical, 10)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(lines.isEmpty ? .top : .bottom)
                .onChange(of: lines.count) { withAnimation { scroll.scrollTo("end", anchor: .bottom) } }
                .onChange(of: now) { scroll.scrollTo("end", anchor: .bottom) }
            }
            .background(Backdrop())
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 8) {
                        TextField("Ask Ten", text: $draft, axis: .vertical).lineLimit(1...5).focused($typing)
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.raised))
                        Button("Send", systemImage: "arrow.up") { send(draft) }.labelStyle(.iconOnly).font(.headline).foregroundStyle(Theme.ivory)
                            .frame(width: 46, height: 46).background(Circle().fill(Theme.crimson))
                            .disabled(now != nil || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("Ten can be wrong. Check important answers.").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
            }
            .navigationTitle(problem == nil ? "Ten" : "Ask about this problem").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if problem == nil { AreaMenu() }
                if problem != nil { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
                if !lines.isEmpty, now == nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu("More", systemImage: "ellipsis") {
                            Button("Clear chat", systemImage: "trash", role: .destructive) { brain.errors[key] = nil; store.setChat(key, []) }
                        }
                    }
                }
            }
        }
    }

    private func bubble(_ t: String, mine: Bool) -> some View {
        Text(t).textSelection(.enabled).foregroundStyle(Theme.ivory)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(mine ? Theme.wine : Theme.card))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .padding(mine ? .leading : .trailing, 36)
    }

    private func send(_ t: String) {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, brain.writing[key] == nil else { return }
        draft = ""
        Task { await brain.send(t, key: key, problem: problem) }
    }
}
