import SwiftUI

/// Every formula, law and theorem from solved problems, plus the ones you add.
struct FormulasView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var adding = false
    @State private var collecting = false
    @State private var error: String?

    private var found: [Formula] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? store.formulas : store.formulas.filter { "\($0.name) \($0.formula) \($0.meaning) \($0.topic)".localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let old = store.withoutFormulas
        NavigationStack {
            Page {
                if !old.isEmpty, search.isEmpty {
                    if collecting {
                        HStack(spacing: 12) { ProgressView(); Text("Collecting formulas").foregroundStyle(.secondary) }
                    } else {
                        BigButton(title: old.count == 1 ? "Get formulas from 1 older problem" : "Get formulas from \(old.count) older problems", fill: Theme.raised) { collect(old) }
                    }
                    if let error { Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Couldn't collect them", text: error) }
                }
                if store.formulas.isEmpty {
                    Text("Every formula and theorem from your solved problems is saved here by itself.").foregroundStyle(.secondary)
                } else if found.isEmpty {
                    Text("Nothing found for \"\(search)\".").foregroundStyle(.secondary)
                }
                ForEach(Topics.all, id: \.self) { t in
                    let fs = found.filter { $0.topic == t }
                    if !fs.isEmpty {
                        SectionTitle(t)
                        ForEach(fs) { card($0) }
                    }
                }
            }
            .navigationTitle("Formulas")
            .searchable(text: $search, prompt: "Search formulas")
            .toolbar { Button("Add formula", systemImage: "plus") { adding = true } }
            .navigationDestination(for: UUID.self) { ProblemView(id: $0) }
        }
        .sheet(isPresented: $adding) { AddFormulaView() }
    }

    private func card(_ f: Formula) -> some View {
        Card {
            Text(f.name).font(.headline).foregroundStyle(Theme.ivory)
            if !f.formula.isEmpty { Text(f.formula).font(.system(.title3, design: .serif).weight(.medium)).foregroundStyle(Theme.rose).textSelection(.enabled) }
            if !f.meaning.isEmpty { Text(f.meaning).font(.subheadline).foregroundStyle(.secondary) }
            if let p = f.problem, store.problem(p) != nil {
                NavigationLink("See the problem", value: p).font(.subheadline.weight(.semibold)).frame(minHeight: 32)
            }
        }
        .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { store.forget(f.id) } }
    }

    private func collect(_ ps: [Problem]) {
        collecting = true; error = nil
        Task {
            defer { collecting = false }
            do {
                let batch = Array(ps.prefix(15))
                store.learn(try await Trainer.formulas(for: batch))
                for p in batch { store.update(p.id) { $0.solution?.formulas = [] } } // done, don't ask again
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct AddFormulaView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var f = Formula(name: "", formula: "", meaning: "")
    @State private var exists = false
    var body: some View {
        NavigationStack {
            Page {
                Field(placeholder: "Name, like Ohm's law", text: $f.name)
                Field(placeholder: "Formula, like V = I·R", text: $f.formula)
                Field(placeholder: "What it means", text: $f.meaning, lines: 2...8)
                HStack {
                    Text("Topic")
                    Spacer()
                    Picker("Topic", selection: $f.topic) { ForEach(Topics.all, id: \.self) { Text($0) } }
                }
                if exists { Notice(icon: "checkmark.circle.fill", color: Theme.warn, title: "You already have this one") }
            }
            .navigationTitle("New formula").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.formulas.contains(where: { $0.same(as: f) }) { exists = true } else { store.learn([f]); dismiss() }
                    }.disabled(f.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
