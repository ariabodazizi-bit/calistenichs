import SwiftUI

/// Every formula, law and theorem from solved problems, plus the ones you add.
struct FormulasView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var adding = false
    @State private var collecting = false
    @State private var subjects = false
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
                if search.isEmpty, store.formulas.contains(where: { $0.topic == Topics.other }) { SortButton(title: "Sort the unsorted formulas") }
                if store.formulas.isEmpty {
                    Text("Every formula and theorem from your solved problems is saved here by itself.").foregroundStyle(.secondary)
                } else if found.isEmpty {
                    Text("Nothing found for \"\(search)\".").foregroundStyle(.secondary)
                }
                ForEach(Topics.all, id: \.self) { t in
                    let fs = found.filter { $0.topic == t }
                    if !fs.isEmpty {
                        SectionTitle(Topics.show(t))
                        ForEach(fs) { card($0) }
                    }
                }
            }
            .navigationTitle("Formulas")
            .searchable(text: $search, prompt: "Search formulas")
            .toolbar {
                AreaMenu()
                ToolbarItem(placement: .primaryAction) {
                    Menu("Add", systemImage: "plus") {
                        Button("New formula", systemImage: "function") { adding = true }
                        Button("New subject", systemImage: "folder.badge.plus") { subjects = true }
                    }
                }
            }
            .navigationDestination(for: UUID.self) { ProblemView(id: $0) }
        }
        .sheet(isPresented: $adding) { AddFormulaView() }
        .sheet(isPresented: $subjects) { NavigationStack { SubjectsView(sheet: true) } }
    }

    private func card(_ f: Formula) -> some View {
        Card {
            HStack(alignment: .top) {
                Text(f.name).font(.headline).foregroundStyle(Theme.ivory)
                Spacer()
                Menu {
                    Picker("Change subject", selection: Binding(get: { f.topic }, set: { store.setTopic($0, formula: f.id) })) {
                        ForEach(Topics.all, id: \.self) { Text(Topics.show($0)) }
                    }.pickerStyle(.menu)
                    let other: Area = store.area == .physics ? .electronics : .physics, to = Store.of(other)
                    Menu("Move to \(other.title)", systemImage: other.icon) {
                        ForEach(to.subjects + [Topics.other], id: \.self) { t in
                            Button(Topics.show(t)) { store.moveFormula(f.id, to: to, topic: t) }
                        }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { store.forget(f.id) }
                } label: { Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 44, height: 28).contentShape(Rectangle()) }
                .accessibilityLabel("Move or delete \(f.name)")
            }
            if !f.formula.isEmpty { Text(f.formula).font(.system(.title3, design: .serif).weight(.medium)).foregroundStyle(Theme.rose).textSelection(.enabled) }
            if !f.meaning.isEmpty { Text(f.meaning).font(.subheadline).foregroundStyle(.secondary) }
            if let p = f.problem, store.problem(p) != nil {
                NavigationLink("See the problem", value: p).font(.subheadline.weight(.semibold)).frame(minHeight: 32)
            }
        }
    }

    private func collect(_ ps: [Problem]) {
        collecting = true; error = nil
        Task {
            defer { collecting = false }
            do {
                let batch = Array(ps.prefix(15))
                store.learn(try await Area.$bound.withValue(store.area) { try await Trainer.formulas(for: batch) })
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
                    Text("Subject")
                    Spacer()
                    Picker("Subject", selection: $f.topic) { ForEach(Topics.all, id: \.self) { Text(Topics.show($0)) } }
                }
                if exists { Notice(icon: "checkmark.circle.fill", color: Theme.warn, title: "You already have this one") }
            }
            .navigationTitle("New formula").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if store.formulas.contains(where: { $0.same(as: f) }) { exists = true } else { f.pinned = f.topic == Topics.other ? nil : true; store.learn([f]); dismiss() }
                    }.disabled(f.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// Asks Gemini where things belong. Subjects are never added here.
struct SortButton: View {
    let title: String
    @EnvironmentObject var store: Store
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        if busy {
            HStack(spacing: 12) { ProgressView(); Text("Sorting").foregroundStyle(.secondary) }
        } else {
            BigButton(title: title, icon: "wand.and.stars", fill: Theme.raised) {
                busy = true; error = nil
                Task {
                    defer { busy = false }
                    do { try await Trainer.sort(store) } catch { self.error = error.localizedDescription }
                }
            }
        }
        if let error { Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Couldn't sort them", text: error) }
    }
}

/// Only the user adds, renames or deletes subjects.
struct SubjectsView: View {
    var sheet = false
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var new = ""
    @State private var message: String?
    @State private var renaming: String?
    @State private var name = ""
    @State private var sorting = false

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("New subject, like \(Topics.starter(store.area)[store.area == .physics ? 0 : 12])", text: $new).onSubmit(add)
                    Button("Add", action: add).fontWeight(.semibold).disabled(new.trimmingCharacters(in: .whitespaces).isEmpty || sorting)
                }
                if sorting { HStack(spacing: 12) { ProgressView(); Text("Moving formulas that fit it").foregroundStyle(.secondary) } }
                if let message { Text(message).font(.footnote).foregroundStyle(Theme.warn) }
            } footer: { Text("After you add one, formulas that belong there move into it. Formulas you moved yourself stay.") }
                .listRowBackground(Theme.card)
            Section {
                ForEach(store.subjects, id: \.self) { s in
                    Button { name = s; renaming = s } label: {
                        HStack {
                            Label(s, systemImage: Topics.icon(s)).foregroundStyle(Theme.ivory)
                            Spacer()
                            Text("\(store.formulas.filter { $0.topic == s }.count + store.problems.filter { $0.topic == s }.count)").foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { i in for s in i.map({ store.subjects[$0] }) { store.deleteSubject(s) } }
            } footer: { Text("Tap to rename, swipe left to delete. What was inside goes to Unsorted.") }
                .listRowBackground(Theme.card)
        }
        .scrollContentBackground(.hidden).background(Backdrop())
        .navigationTitle("Subjects").navigationBarTitleDisplayMode(.inline)
        .toolbar { if sheet { Button("Done") { dismiss() } } }
        .alert("Rename subject", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Save") { if let r = renaming, !store.renameSubject(r, to: name) { message = "You already have a subject with that name." }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func add() {
        guard !sorting, !new.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard store.addSubject(new) else { message = "You already have that subject."; return }
        new = ""; message = nil; sorting = true
        Task {
            defer { sorting = false }
            do { try await Trainer.sort(store) } catch { message = "Added, but the formulas couldn't be sorted: \(error.localizedDescription)" }
        }
    }
}
