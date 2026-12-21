import SwiftUI

struct PlanView: View {
    @EnvironmentObject var store: Store
    @State private var wd = Day.isRest(Date()) ? 1 : Day.weekday(Date())
    @State private var editing: PlanItem?
    @State private var adding = false
    @State private var copyAlert = false

    var items: Binding<[PlanItem]> {
        Binding(get: { store.data.program[String(wd)] ?? [] }, set: { store.data.program[String(wd)] = $0 })
    }

    var body: some View {
        let locked = store.isPlanLocked
        NavigationStack {
            ZStack {
                Backdrop()
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Weekly plan").font(.display(36)).foregroundStyle(Theme.ivory)
                                Spacer()
                                if !locked { EditButton().font(.subheadline.weight(.semibold)).foregroundStyle(Theme.rose) }
                            }
                            Label {
                                Text(locked ? "Opens on Sunday. To change one day's goal, tap the task in Today." : Day.weekday(Date()) == 1 ? "Open today. It locks at midnight." : "Open today because you just started. After this, it opens on Sundays.")
                            } icon: { Image(systemName: locked ? "lock.fill" : "lock.open.fill").foregroundStyle(Theme.rose) }
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 8) { ForEach(Day.order, id: \.self) { day($0) } }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2))
                    }
                    Section {
                        ForEach(items.wrappedValue) { it in
                            Button { if !locked { editing = it } } label: {
                                HStack(spacing: 14) {
                                    SubjectIcon(category: it.category)
                                    Text(it.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ivory)
                                    Spacer()
                                    Text(it.targetMinutes > 0 ? fmtMin(it.targetMinutes) : "Check off").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                                }.padding(.vertical, 4)
                            }
                        }
                        .onDelete(perform: locked ? nil : { items.wrappedValue.remove(atOffsets: $0) })
                        .onMove(perform: locked ? nil : { items.wrappedValue.move(fromOffsets: $0, toOffset: $1) })
                        .listRowBackground(Theme.card)
                        if items.wrappedValue.isEmpty {
                            Text("No tasks on \(Day.name(wd)).").foregroundStyle(.secondary).listRowBackground(Theme.card)
                        }
                        if !locked {
                            Button { adding = true } label: { Label("Add task", systemImage: "plus").font(.body.weight(.semibold)).foregroundStyle(Theme.rose) }
                                .listRowBackground(Theme.card)
                        }
                    } header: {
                        Text("\(Day.name(wd)), \(fmtMin(items.wrappedValue.reduce(0) { $0 + $1.targetMinutes }))").font(.display(20)).foregroundStyle(Theme.ivory).textCase(nil)
                    }
                    if !locked {
                        Section {
                            Button("Copy \(Day.name(wd)) to every day") { copyAlert = true }.foregroundStyle(Theme.ivory).listRowBackground(Theme.card)
                        } footer: { Text("Friday and Saturday are off.") }
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.top, 10, for: .scrollContent)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editing) { it in
                ItemEditor(item: it, isNew: false) { new in
                    if let i = items.wrappedValue.firstIndex(where: { $0.id == new.id }) { items.wrappedValue[i] = new }
                }
            }
            .sheet(isPresented: $adding) {
                ItemEditor(item: PlanItem(title: "", category: .study, targetMinutes: 30), isNew: true) { items.wrappedValue.append($0) }
            }
            .alert("Replace every other day with \(Day.name(wd))'s plan?", isPresented: $copyAlert) {
                Button("Replace", role: .destructive) {
                    let src = items.wrappedValue
                    for d in Day.order where d != wd {
                        store.data.program[String(d)] = src.map { PlanItem(title: $0.title, category: $0.category, targetMinutes: $0.targetMinutes) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    func day(_ d: Int) -> some View {
        let sel = d == wd
        let mins = (store.data.program[String(d)] ?? []).reduce(0) { $0 + $1.targetMinutes }
        return Button { withAnimation(.snappy) { wd = d } } label: {
            VStack(spacing: 4) {
                Text(String(Day.name(d).prefix(3))).font(.subheadline.weight(.semibold))
                Text(String(format: "%.1fh", Double(mins) / 60)).font(.caption.monospacedDigit()).opacity(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(sel ? Theme.crimson : Theme.card))
            .foregroundStyle(Theme.ivory)
        }.buttonStyle(.plain)
    }
}

struct ItemEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var item: PlanItem
    let isNew: Bool
    var onSave: (PlanItem) -> Void
    var body: some View {
        NavigationStack {
            ZStack {
                Theme.ink.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        NoteField(placeholder: "Task name", text: $item.title).font(.title3)
                        SectionTitle(text: "Subject")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(Category.allCases) { c in
                                Button { withAnimation(.snappy) { item.category = c } } label: {
                                    VStack(spacing: 8) {
                                        SubjectIcon(category: c, size: 38)
                                        Text(c.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ivory)
                                    }
                                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
                                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(item.category == c ? c.color : .clear, lineWidth: 2))
                                }.buttonStyle(.plain)
                            }
                        }
                        SectionTitle(text: "Goal")
                        Card(padding: 20) {
                            VStack(spacing: 12) {
                                Text(item.targetMinutes == 0 ? "Just check it off" : fmtMin(item.targetMinutes)).font(.display(34)).contentTransition(.numericText())
                                Slider(value: Binding(get: { Double(item.targetMinutes) }, set: { item.targetMinutes = Int(($0 / 5).rounded()) * 5 }), in: 0...Double(Store.maxDaily))
                                    .tint(item.category.color).accessibilityLabel("Goal").accessibilityValue(fmtMin(item.targetMinutes))
                                HStack(spacing: 8) {
                                    ForEach([0, 30, 60, 90, 120], id: \.self) { v in
                                        Button { withAnimation(.snappy) { item.targetMinutes = v } } label: {
                                            Text(v == 0 ? "None" : fmtMin(v)).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(item.targetMinutes == v ? Theme.crimson : Theme.raised))
                                                .lineLimit(1).minimumScaleFactor(0.7)
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }.frame(maxWidth: .infinity)
                        }
                    }.padding(18)
                }
            }
            .navigationTitle(isNew ? "New task" : "Edit task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if item.title.trimmingCharacters(in: .whitespaces).isEmpty { item.title = item.category.title }
                        onSave(item); dismiss()
                    }.bold()
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
