import SwiftUI
import SwiftData

struct ExercisesView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Exercise.sortOrder) private var exercises: [Exercise]
    @Query private var entries: [LogEntry]
    @AppStorage("requireVideo") private var requireVideo = true
    @State private var showNew = false

    var body: some View {
        let locked = GoalEngine.lockStatus(exercises, entries: entries, requireVideo: requireVideo).isLocked && AppSettings.testLockUntil.map { $0 < Date() } ?? true
        NavigationStack {
            List {
                if locked {
                    Text("Kilitliyken hareket ve hedef değiştirilemez.").foregroundStyle(.red).font(.caption)
                }
                ForEach(exercises) { ex in
                    NavigationLink { ExerciseEditView(exercise: ex) } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(ex.name).font(.headline)
                                Text("Hedef: \(formatAmount(ex.effectiveGoal, ex.unit))\(ex.counter.isMandatory ? " · zorunlu" : "") · \(ex.counter == .none ? "elle sayım" : "otomatik sayım")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: ex.isActive ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(ex.isActive ? Color.green : Color.secondary)
                        }
                    }
                }
                .onDelete { idx in idx.map { exercises[$0] }.filter { !$0.counter.isMandatory }.forEach { ctx.delete($0) }; try? ctx.save() }
                .onMove { from, to in
                    var arr = exercises; arr.move(fromOffsets: from, toOffset: to)
                    for (i, e) in arr.enumerated() { e.sortOrder = i }
                    try? ctx.save()
                }
                .deleteDisabled(locked)
                .moveDisabled(locked)
            }
            .disabled(locked)
            .navigationTitle("Hareketler")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) { Button { showNew = true } label: { Image(systemName: "plus") } }
            }
            .sheet(isPresented: $showNew) { NavigationStack { ExerciseEditView(exercise: nil) } }
        }
    }
}

struct ExerciseEditView: View {
    let exercise: Exercise?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [Exercise]
    @State private var name = ""
    @State private var counter: CounterType = .none
    @State private var unit: MeasureUnit = .reps
    @State private var goal = 10
    @State private var active = true
    @State private var days: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    @State private var loaded = false
    private let dayNames = [(2, "Pzt"), (3, "Sal"), (4, "Çar"), (5, "Per"), (6, "Cum"), (7, "Cmt"), (1, "Paz")]

    var body: some View {
        Form {
            Section("Hareket") {
                TextField("Ad (ör. Barfiks)", text: $name)
                Picker("Otomatik sayma", selection: $counter) {
                    ForEach(CounterType.allCases) { Text($0.label).tag($0) }
                }
                .disabled(exercise?.counter.isMandatory == true)
                .onChange(of: counter) { _, c in if c != .none { unit = c.defaultUnit } }
                if counter == .none {
                    Picker("Ölçü", selection: $unit) { ForEach(MeasureUnit.allCases) { Text($0.label).tag($0) } }
                }
            }
            Section("Günlük hedef") {
                Stepper(formatAmount(goal, unit), value: $goal, in: counter.minimumGoal...2000, step: unit == .seconds ? 5 : 1)
                    .onChange(of: counter) { _, c in goal = max(goal, c.minimumGoal) }
                if counter.isMandatory {
                    Text("Zorunlu hareket: her gün en az \(counter.minimumGoal). Kapatılamaz.").font(.caption).foregroundStyle(.orange)
                } else {
                    Toggle("Aktif", isOn: $active)
                }
            }
            Section("Hangi günler") {
                HStack {
                    ForEach(dayNames, id: \.0) { d in
                        Text(d.1).font(.caption).padding(6)
                            .background(days.contains(d.0) ? Color.accentColor : Color.gray.opacity(0.2))
                            .foregroundStyle(days.contains(d.0) ? Color.white : Color.primary)
                            .clipShape(Capsule())
                            .onTapGesture { if days.contains(d.0) { days.remove(d.0) } else { days.insert(d.0) } }
                    }
                }
            }
        }
        .navigationTitle(exercise == nil ? "Yeni hareket" : "Düzenle")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Kaydet", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || days.isEmpty)
            }
            if exercise == nil {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
            }
        }
        .onAppear {
            guard !loaded, let e = exercise else { return }
            loaded = true
            name = e.name; counter = e.counter; unit = e.unit; goal = e.effectiveGoal; active = e.isActive; days = e.weekdays
        }
    }

    private func save() {
        let e = exercise ?? {
            let n = Exercise(name: name, counter: counter, goal: goal, order: (all.map(\.sortOrder).max() ?? 0) + 1)
            ctx.insert(n); return n
        }()
        e.name = name; e.counter = counter; e.unit = counter == .none ? unit : counter.defaultUnit
        e.dailyGoal = max(goal, counter.minimumGoal); e.isActive = active; e.weekdays = days
        try? ctx.save()
        dismiss()
    }
}
