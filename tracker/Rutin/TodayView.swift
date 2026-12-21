import SwiftUI

struct TodayView: View {
    @EnvironmentObject var store: Store
    @State private var fixing: TimeTarget?
    @State private var showSettings = false
    var openFocus: (Category) -> Void
    var openPlan: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            let today = ctx.date
            let items = store.plan(for: today)
            let doneCount = items.filter { store.isDone($0, on: today) }.count
            Screen(title: Day.name(Day.weekday(today)), subtitle: today.formatted(.dateTime.month(.wide).day()),
                   accessory: AnyView(RoundButton(icon: "gearshape.fill", label: "Settings") { showSettings = true })) {
                if Day.isRest(today) {
                    Card(padding: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Day off").font(.display(26))
                            Text("Nothing to finish today. Your plan opens on Sunday.").foregroundStyle(.secondary)
                        }
                    }
                } else {
                    score(today, doneCount: doneCount, total: items.count)
                    if store.isPlanLocked == false { planOpen }
                    if items.isEmpty {
                        Card { Text("No tasks for today. Add some in Plan when it opens on Sunday.").foregroundStyle(.secondary) }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                                TaskRow(item: it, day: today, onFix: { fixing = TimeTarget(kind: it.category, day: today) }, onStart: {
                                    store.startTimer(it.category, label: it.title)
                                    openFocus(it.category)
                                })
                                if i < items.count - 1 { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 72) }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
                        Text("Tap a task to fix its time or change today's goal.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
                    }
                    SectionTitle(text: "How was today?")
                    Card {
                        VStack(alignment: .leading, spacing: 16) {
                            RatingPicker(value: Binding(get: { store.log(today).rating }, set: { v in store.updateLog(today) { $0.rating = v } }))
                            NoteField(placeholder: "What did you do today?", text: Binding(get: { store.log(today).note }, set: { v in store.updateLog(today) { $0.note = v } }))
                        }
                    }
                    if Day.weekday(today) == 5 {
                        SectionTitle(text: "How was the week?")
                        WeekRatingCard(date: today)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: doneCount)
        }
        .sheet(item: $fixing) { TimeSheet(target: $0) }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    func score(_ d: Date, doneCount: Int, total: Int) -> some View {
        let p = store.progress(d)
        let streak = store.streak()
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(p * 10 + 0.0001))").font(.display(84, .medium)).foregroundStyle(Theme.ivory).contentTransition(.numericText())
                Text("/10").font(.display(34, .regular)).foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(doneCount) of \(total) done")
                    Text("\(fmtMin(store.totalMinutes(on: d))) logged")
                    if streak > 0 { Text("\(streak) day streak").foregroundStyle(Theme.rose) }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            TenBars(value: p)
        }
        .padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }

    var planOpen: some View {
        Button(action: openPlan) {
            HStack {
                Image(systemName: "lock.open.fill").foregroundStyle(Theme.rose)
                Text("Your weekly plan is open today").font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.wine.opacity(0.35)))
        }.buttonStyle(.plain)
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: Store
    let item: PlanItem
    let day: Date
    var onFix: () -> Void
    var onStart: () -> Void

    var body: some View {
        let done = store.isDone(item, on: day)
        let m = store.minutes(item, on: day)
        let timed = item.targetMinutes > 0
        let changed = store.log(day).goals?[item.id.uuidString] != nil
        HStack(spacing: 14) {
            Button { if timed { onFix() } else { withAnimation(.snappy) { store.toggle(item, on: day) } } } label: {
                HStack(spacing: 14) {
                    ProgressIcon(category: item.category, value: timed ? Double(m) / Double(item.targetMinutes) : (done ? 1 : 0))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.body.weight(.semibold)).foregroundStyle(done ? Color.secondary : Theme.ivory)
                        Text(timed ? "\(fmtMin(m)) of \(fmtMin(item.targetMinutes))\(changed ? ", changed today" : "")" : done ? "Done" : "Tap when done")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if timed && !done {
                RoundButton(icon: "play.fill", label: "Start \(item.title)", color: item.category.color, action: onStart)
            }
        }
        .padding(14)
    }
}

struct WeekRatingCard: View {
    @EnvironmentObject var store: Store
    let date: Date
    var body: some View {
        let k = store.weekKey(date)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                if let a = store.weekAverage(date) {
                    Text("Your days averaged \(String(format: "%.1f", a)).").font(.subheadline).foregroundStyle(.secondary)
                }
                RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
                NoteField(placeholder: "What would you change next week?", text: Binding(get: { store.data.weekNotes[k] ?? "" }, set: { store.data.weekNotes[k] = $0 }))
            }
        }
    }
}

// MARK: - Fix time and goal

struct TimeTarget: Identifiable {
    let kind: Category
    let day: Date
    var id: String { kind.rawValue + Day.key(day) }
}

/// Set the exact time for a subject and change that day's goal.
struct TimeSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    let target: TimeTarget
    @State private var total = 0
    @State private var goals: [UUID: Int] = [:]
    @State private var loaded = false

    var body: some View {
        let isToday = Day.cal.isDateInToday(target.day)
        let items = store.plan(for: target.day).filter { $0.category == target.kind && $0.targetMinutes > 0 }
        let limit = min(Store.maxDaily, store.minutes(target.kind, on: target.day) + store.room(target.kind, on: target.day))
        NavigationStack {
            ZStack {
                Theme.ink.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Card(padding: 20) {
                            VStack(spacing: 14) {
                                Text(isToday ? "Time today" : "Time on \(target.day.formatted(.dateTime.weekday(.wide)))").font(.subheadline).foregroundStyle(.secondary)
                                Text(fmtMin(total)).font(.display(58, .medium)).foregroundStyle(target.kind.color).contentTransition(.numericText())
                                Slider(value: Binding(get: { Double(total) }, set: { total = min(limit, Int(($0 / 5).rounded()) * 5) }), in: 0...Double(Store.maxDaily))
                                    .tint(target.kind.color).accessibilityLabel("Time").accessibilityValue(fmtMin(total))
                                steps([-60, -15, -5, 5, 15, 60]) { d in total = min(limit, max(0, total + d)) }
                                Text("8 hours is the most per subject in a day.").font(.footnote).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity)
                        }
                        if isToday {
                            ForEach(items) { it in
                                Card(padding: 20) {
                                    VStack(alignment: .leading, spacing: 12) {
                                        HStack(alignment: .firstTextBaseline) {
                                            Text(items.count > 1 ? "Today's goal, \(it.title)" : "Today's goal").font(.headline)
                                            Spacer()
                                            Text(fmtMin(goals[it.id] ?? it.targetMinutes)).font(.display(26)).contentTransition(.numericText())
                                        }
                                        steps([-30, -15, -5, 5, 15, 30]) { d in goals[it.id] = min(Store.maxDaily, max(5, (goals[it.id] ?? it.targetMinutes) + d)) }
                                        Text("Only changes today. Your weekly plan stays the same.").font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                        PrimaryButton(title: "Save", action: save).padding(.top, 4)
                    }.padding(18)
                }
            }
            .navigationTitle(target.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.large])
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: total)
        .onAppear {
            if loaded { return }
            loaded = true
            total = store.minutes(target.kind, on: target.day)
        }
    }

    func steps(_ list: [Int], _ apply: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(list, id: \.self) { d in
                Button { withAnimation(.snappy) { apply(d) } } label: {
                    Text(d > 0 ? "+\(d)" : "−\(-d)").font(.subheadline.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
                }.buttonStyle(.plain)
            }
        }
    }

    func save() {
        for it in store.plan(for: target.day) {
            if let g = goals[it.id] { store.setGoal(it, to: g, on: target.day) }
        }
        store.setTotal(target.kind, on: target.day, to: total)
        dismiss()
    }
}
