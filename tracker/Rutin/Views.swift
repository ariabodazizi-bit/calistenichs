import SwiftUI
import Charts
import UniformTypeIdentifiers

@main
struct TenApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase
    @State private var focus: Category = .language
    @State private var tab = 0
    @State private var showAssistant = false
    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                TodayView().tabItem { Label("Today", systemImage: "sun.max.fill") }.tag(0)
                ProgramView().tabItem { Label("Plan", systemImage: "calendar") }.tag(1)
                AgendaView().tabItem { Label("Agenda", systemImage: "bell.fill") }.tag(2)
                SessionView(kind: $focus).tabItem { Label("Focus", systemImage: "timer") }.tag(3)
                HistoryView().tabItem { Label("Stats", systemImage: "chart.bar.xaxis") }.tag(4)
            }
            .overlay(alignment: .bottomLeading) {
                Button { showAssistant = true } label: { RobotFace(size: 46) }
                    .buttonStyle(.plain)
                    .padding(.leading, 16).padding(.bottom, 62)
            }
            .sheet(isPresented: $showAssistant) { AssistantView().environmentObject(store) }
            .tint(Theme.violet)
            .fontDesign(.rounded)
            .preferredColorScheme(.dark)
            .environmentObject(store)
            .onAppear { Store.scheduleReminders(); Store.scheduleAgenda(store.agenda) }
            .onChange(of: store.data.agenda) { _, a in Store.scheduleAgenda(a ?? []) }
            .onReceive(store.$data.dropFirst()) { _ in GitHubSync.shared.schedule(store) }
            .onChange(of: phase) { _, p in
                if p == .active {
                    store.reload()
                    GitHubSync.shared.schedule(store, delay: 1)
                    if let t = store.data.timer { focus = t.kind; tab = 3 }
                }
                if p == .background { GitHubSync.shared.syncInBackground(store) }
            }
        }
    }
}

// MARK: - Theme

enum Theme {
    // Maroon & black
    static let maroon = Color(hex: 0x800020)
    static let pink = Color(hex: 0xFF4D6D)    // bright rose highlight
    static let violet = Color(hex: 0xC1121F)  // crimson (main tint)
    static let cyan = Color(hex: 0xFFB3C1)    // soft blush
    static let accent = LinearGradient(colors: [pink, violet, maroon], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let ring = AngularGradient(colors: [maroon, violet, pink, maroon], center: .center)
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0x000000), Color(hex: 0x0D0306), Color(hex: 0x050102)], startPoint: .top, endPoint: .bottom)
            Circle().fill(Theme.maroon.opacity(0.55)).frame(width: 340).blur(radius: 120).offset(x: -150, y: -330)
            Circle().fill(Theme.maroon.opacity(0.35)).frame(width: 300).blur(radius: 130).offset(x: 170, y: 280)
            Circle().fill(Theme.violet.opacity(0.14)).frame(width: 240).blur(radius: 110).offset(x: 140, y: -120)
        }.ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }
}

struct Screen<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var accessory: AnyView? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("10/10").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                            Text(title).font(.system(size: 34, weight: .bold, design: .rounded))
                            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if let accessory { accessory }
                    }.padding(.top, 8)
                    content
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(.caption.weight(.bold)).tracking(1.2).foregroundStyle(.secondary).padding(.top, 6) }
}

struct Chip: View {
    let text: String
    var selected = false
    var color: Color = Theme.violet
    var body: some View {
        Text(text).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(selected ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.08))))
            .overlay(Capsule().stroke(selected ? Color.clear : color.opacity(0.35), lineWidth: 1))
            .foregroundStyle(.white)
    }
}

struct GlowIcon: View {
    let category: Category
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: category.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(category.color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).fill(category.color.opacity(0.16)))
            .shadow(color: category.color.opacity(0.5), radius: 8)
    }
}

struct Ring: View {
    var value: Double
    var lineWidth: CGFloat = 12
    var color: Color? = nil
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.08), lineWidth: lineWidth)
            Circle().trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(color.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.ring), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: (color ?? Theme.violet).opacity(0.6), radius: 8)
                .animation(.spring(duration: 0.6), value: value)
        }
    }
}

struct Bar: View {
    var value: Double
    var color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, g.size.width * min(1, value)))
                    .shadow(color: color.opacity(0.6), radius: 4)
            }
        }.frame(height: 6).animation(.spring(duration: 0.5), value: value)
    }
}

func mood(_ n: Int) -> String {
    switch n {
    case ...2: "💀"
    case 3...4: "😮‍💨"
    case 5...6: "😐"
    case 7...8: "🙂"
    case 9: "🔥"
    default: "👑"
    }
}

struct RatingPicker: View {
    @Binding var value: Int?
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(value.map { "\($0)/10" } ?? "–/10").font(.system(size: 40, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
                Spacer()
                Text(value.map(mood) ?? "🫥").font(.system(size: 40))
            }
            let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(1...10, id: \.self) { n in
                    Button { value = (value == n ? nil : n) } label: {
                        Text("\(n)").font(.headline).frame(maxWidth: .infinity, minHeight: 42)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(value == n ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.07))))
                            .foregroundStyle(.white)
                    }.buttonStyle(.plain)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}

func fmtMin(_ m: Int) -> String { m >= 60 ? (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m") : "\(m)m" }

struct NoteField: View {
    let placeholder: String
    @Binding var text: String
    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(1...4)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
    }
}

// MARK: - Today

struct TodayView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let today = ctx.date
            let items = store.plan(for: today)
            let doneCount = items.filter { store.isDone($0, on: today) }.count
            Screen(title: Day.name(Day.weekday(today)), subtitle: today.formatted(.dateTime.month(.wide).day())) {
                hero(today, items: items, doneCount: doneCount)
                if Day.isRest(today) {
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("🌙  Weekend").font(.title2.bold())
                            Text("Friday and Saturday are off. Use today to plan next week in the Plan tab, or ask Ten (the little robot) to plan it with you. The plan locks on Sunday.").foregroundStyle(.secondary)
                        }
                    }
                } else {
                    SectionTitle(text: "Today's plan")
                    if items.isEmpty {
                        Card { Text("Nothing planned. Add tasks in the Plan tab.").foregroundStyle(.secondary) }
                    }
                    ForEach(items) { TaskCard(item: $0, day: today) }
                    SectionTitle(text: "What did you do today?")
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            NoteField(placeholder: "Write what you did today", text: Binding(get: { store.log(today).note }, set: { v in store.updateLog(today) { $0.note = v } }))
                        }
                    }
                    SectionTitle(text: "Rate your day")
                    Card {
                        RatingPicker(value: Binding(get: { store.log(today).rating }, set: { v in store.updateLog(today) { $0.rating = v } }))
                    }
                    if Day.weekday(today) == 5 {
                        SectionTitle(text: "Rate your week")
                        WeekRatingCard(date: today)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: doneCount)
        }
    }

    func hero(_ today: Date, items: [PlanItem], doneCount: Int) -> some View {
        Card(padding: 20) {
            HStack(spacing: 20) {
                ZStack {
                    Ring(value: store.progress(today), lineWidth: 14)
                    VStack(spacing: 0) {
                        Text("\(Int(store.progress(today) * 100))").font(.system(size: 30, weight: .heavy, design: .rounded))
                        Text("%").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
                }.frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 10) {
                    stat("flame.fill", Color(hex: 0xFF7A45), "\(store.streak()) day streak")
                    stat("checkmark.seal.fill", Theme.cyan, Day.isRest(today) ? "Rest day" : "\(doneCount)/\(items.count) tasks")
                    stat("clock.fill", Theme.violet, "\(fmtMin(store.totalMinutes(on: today))) today")
                }
            }
        }
    }

    func stat(_ icon: String, _ c: Color, _ t: String) -> some View {
        Label { Text(t).font(.subheadline.weight(.semibold)) } icon: { Image(systemName: icon).foregroundStyle(c) }
    }
}

struct TaskCard: View {
    @EnvironmentObject var store: Store
    let item: PlanItem
    let day: Date
    var body: some View {
        let done = store.isDone(item, on: day)
        let m = store.minutes(item, on: day)
        Card(padding: 14) {
            HStack(spacing: 14) {
                GlowIcon(category: item.category)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.title).font(.headline).strikethrough(done, color: Color.white.opacity(0.5)).opacity(done ? 0.6 : 1)
                        Spacer()
                        if item.targetMinutes > 0 {
                            Text("\(fmtMin(m)) / \(fmtMin(item.targetMinutes))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                    if item.targetMinutes > 0 {
                        Bar(value: Double(m) / Double(item.targetMinutes), color: item.category.color)
                    }
                    if item.category.isSessionBased && !done {
                        Text("Use the \(item.category.title) tab timer").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                action(done)
            }
        }
        .contextMenu {
            if item.targetMinutes > 0 && !item.category.isSessionBased {
                ForEach([5, 15, 30, 60], id: \.self) { v in Button("+\(v) min") { store.addMinutes(item, v, on: day) } }
                Button("−15 min") { store.addMinutes(item, -15, on: day) }
                Button("Mark complete") { store.addMinutes(item, max(0, item.targetMinutes - m), on: day) }
                Button("Reset", role: .destructive) { store.addMinutes(item, -m, on: day) }
            }
        }
    }

    @ViewBuilder func action(_ done: Bool) -> some View {
        if item.targetMinutes == 0 {
            Button { withAnimation(.spring) { store.toggle(item, on: day) } } label: { check(done) }.buttonStyle(.plain)
        } else if item.category.isSessionBased {
            if done { check(true) }
        } else if done {
            check(true)
        } else {
            Button { withAnimation(.spring) { store.addMinutes(item, 15, on: day) } } label: {
                Text("+15").font(.subheadline.bold()).frame(width: 46, height: 36)
                    .background(Capsule().fill(item.category.color.opacity(0.2)))
                    .foregroundStyle(item.category.color)
            }.buttonStyle(.plain)
        }
    }

    func check(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 28))
            .foregroundStyle(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.3)))
    }
}

struct WeekRatingCard: View {
    @EnvironmentObject var store: Store
    let date: Date
    var body: some View {
        let k = store.weekKey(date)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                if let a = store.weekAverage(date) {
                    Text("Your daily average this week: \(String(format: "%.1f", a))").font(.caption).foregroundStyle(.secondary)
                }
                RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
                NoteField(placeholder: "Week reflection", text: Binding(get: { store.data.weekNotes[k] ?? "" }, set: { store.data.weekNotes[k] = $0 }))
            }
        }
    }
}

// MARK: - Plan

struct ProgramView: View {
    @EnvironmentObject var store: Store
    @State private var wd = Day.isRest(Date()) ? 1 : Day.weekday(Date())
    @State private var editing: PlanItem?
    @State private var adding = false
    @State private var copyAlert = false

    var items: Binding<[PlanItem]> {
        Binding(get: { store.data.program[String(wd)] ?? [] }, set: { store.data.program[String(wd)] = $0 })
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                List {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: store.isPlanLocked ? "lock.fill" : "lock.open.fill").font(.title3).foregroundStyle(Theme.pink)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.isPlanLocked ? "Plan locked until Friday" : "Planning time").font(.headline)
                                Text(store.isPlanLocked ? "Stick to it. You can still add notes, meetings and events in Agenda." : "Set next week's plan now. It locks on Sunday. Your assistant can help.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .listRowBackground(Theme.maroon.opacity(0.35))
                    }
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Day.order, id: \.self) { d in
                                    Button { withAnimation(.snappy) { wd = d } } label: { Chip(text: String(Day.name(d).prefix(3)), selected: wd == d) }
                                        .buttonStyle(.plain)
                                }
                                Chip(text: "Fri 🌙", color: .gray).opacity(0.4)
                                Chip(text: "Sat 🌙", color: .gray).opacity(0.4)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    }
                    Section {
                        ForEach(items.wrappedValue) { it in
                            Button { if !store.isPlanLocked { editing = it } } label: {
                                HStack(spacing: 12) {
                                    GlowIcon(category: it.category, size: 34)
                                    VStack(alignment: .leading) {
                                        Text(it.title).foregroundStyle(.white)
                                        Text(it.category.title).font(.caption).foregroundStyle(it.category.color)
                                    }
                                    Spacer()
                                    Text(it.targetMinutes > 0 ? fmtMin(it.targetMinutes) : "✓").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete(perform: store.isPlanLocked ? nil : { items.wrappedValue.remove(atOffsets: $0) })
                        .onMove(perform: store.isPlanLocked ? nil : { items.wrappedValue.move(fromOffsets: $0, toOffset: $1) })
                        .listRowBackground(Color.white.opacity(0.06))
                        if !store.isPlanLocked {
                            Button { adding = true } label: { Label("Add task", systemImage: "plus.circle.fill").foregroundStyle(Theme.accent) }
                                .listRowBackground(Color.white.opacity(0.06))
                        }
                    } header: {
                        let total = items.wrappedValue.reduce(0) { $0 + $1.targetMinutes }
                        Text("\(Day.name(wd)) · \(fmtMin(total)) planned")
                    }
                    if !store.isPlanLocked {
                        Section {
                            Button("Copy \(Day.name(wd)) to every day") { copyAlert = true }.listRowBackground(Color.white.opacity(0.06))
                        } footer: { Text("Friday and Saturday are off. Tap a task to edit, swipe to delete, Edit to reorder.") }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Weekly plan")
            .toolbar { if !store.isPlanLocked { EditButton() } }
            .sheet(item: $editing) { it in
                ItemEditor(item: it) { new in
                    if let i = items.wrappedValue.firstIndex(where: { $0.id == new.id }) { items.wrappedValue[i] = new }
                }
            }
            .sheet(isPresented: $adding) {
                ItemEditor(item: PlanItem(title: "", category: .sport, targetMinutes: 30)) { items.wrappedValue.append($0) }
            }
            .alert("Replace every other day's plan with \(Day.name(wd))?", isPresented: $copyAlert) {
                Button("Copy", role: .destructive) {
                    let src = items.wrappedValue
                    for d in Day.order where d != wd {
                        store.data.program[String(d)] = src.map { PlanItem(title: $0.title, category: $0.category, targetMinutes: $0.targetMinutes) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

struct ItemEditor: View {
    @Environment(\.dismiss) var dismiss
    @State var item: PlanItem
    var onSave: (PlanItem) -> Void
    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        NoteField(placeholder: "Task name", text: $item.title).font(.title3)
                        SectionTitle(text: "Category")
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(Category.allCases) { c in
                                Button { item.category = c; if item.title.isEmpty { item.title = c.title } } label: {
                                    VStack(spacing: 6) {
                                        GlowIcon(category: c, size: 36)
                                        Text(c.title).font(.caption.weight(.semibold)).foregroundStyle(.white)
                                    }
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(item.category == c ? 0.14 : 0.05)))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(item.category == c ? c.color : .clear, lineWidth: 1.5))
                                }.buttonStyle(.plain)
                            }
                        }
                        SectionTitle(text: "Target")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach([0, 15, 30, 45, 60, 90, 120, 180], id: \.self) { v in
                                    Button { item.targetMinutes = v } label: { Chip(text: v == 0 ? "Just check" : fmtMin(v), selected: item.targetMinutes == v) }.buttonStyle(.plain)
                                }
                            }
                        }
                        Card {
                            Stepper(item.targetMinutes == 0 ? "Just a checkbox" : "Target: \(fmtMin(item.targetMinutes))", value: $item.targetMinutes, in: 0...600, step: 5)
                        }
                        if item.category.isSessionBased {
                            Text("Time for this task comes automatically from the \(item.category.title) tab timer.").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(18)
                }
            }
            .navigationTitle(item.title.isEmpty ? "New task" : item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(item); dismiss() }.bold().disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Language / Physics

struct SessionView: View {
    @EnvironmentObject var store: Store
    @Binding var kind: Category
    @State private var label = ""
    @State private var stopTick = 0
    @State private var editingSession: Session?

    var goal: Binding<Int> {
        switch kind {
        case .language: Binding(get: { store.data.languageGoal }, set: { store.data.languageGoal = $0 })
        case .study: Binding(get: { store.data.studyGoal ?? 120 }, set: { store.data.studyGoal = $0 })
        default: Binding(get: { store.data.physicsGoal }, set: { store.data.physicsGoal = $0 })
        }
    }

    var body: some View {
        timerBody.sheet(item: $editingSession) { sessionSheet($0) }
    }

    var timerBody: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let now = ctx.date
            let todayMin = store.sessionMinutes(kind, on: now)
            let running = store.data.timer?.kind == kind ? store.data.timer : nil
            let live = running.map { max(0, Int(now.timeIntervalSince($0.start))) } ?? 0
            let progress = Double(todayMin * 60 + live) / Double(max(1, goal.wrappedValue) * 60)
            Screen(title: kind.title, subtitle: kind == .language ? "Lessons and practice, timed" : kind == .study ? "Study sessions. Phone down." : "Physics only. Deep focus.", accessory: AnyView(switcher)) {
                Card(padding: 22) {
                    VStack(spacing: 18) {
                        ZStack {
                            Ring(value: progress, lineWidth: 16, color: kind.color)
                            VStack(spacing: 4) {
                                if running != nil {
                                    Text(String(format: "%02d:%02d", live / 60, live % 60))
                                        .font(.system(size: 46, weight: .bold, design: .monospaced))
                                    Text(running?.label.isEmpty == false ? running!.label : "Focusing…").font(.subheadline).foregroundStyle(.secondary)
                                } else {
                                    Text(fmtMin(todayMin)).font(.system(size: 44, weight: .heavy, design: .rounded))
                                    Text("of \(fmtMin(goal.wrappedValue)) today").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .frame(width: 220, height: 220)
                        .frame(maxWidth: .infinity)
                        if progress >= 1 {
                            Text("Goal reached ✨").font(.headline).foregroundStyle(kind.color)
                        }
                        if running != nil {
                            bigButton("Stop & save", icon: "stop.fill", fill: AnyShapeStyle(Color.red.opacity(0.85))) {
                                store.stopTimer(); stopTick += 1
                            }
                        } else {
                            bigButton("Start", icon: "play.fill", fill: AnyShapeStyle(LinearGradient(colors: [kind.color, Theme.violet], startPoint: .leading, endPoint: .trailing))) {
                                store.startTimer(kind, label: label.trimmingCharacters(in: .whitespaces))
                            }
                        }
                    }
                }
                .sensoryFeedback(.success, trigger: stopTick)

                if running != nil {
                    Card(padding: 14) {
                        Label("Games and social media are locked until you stop the timer.", systemImage: "lock.fill")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(kind.color)
                    }
                }

                if running == nil {
                    SectionTitle(text: kind == .language ? "Language" : kind == .study ? "Subject" : "Topic")
                    let recents = store.recentLabels(kind)
                    if !recents.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(recents, id: \.self) { r in
                                    Button { label = r } label: { Chip(text: r, selected: label == r, color: kind.color) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    NoteField(placeholder: kind == .language ? "e.g. English, German, Spanish" : kind == .study ? "e.g. Math, Chemistry, Biology" : "e.g. Mechanics, Electricity", text: $label)

                    SectionTitle(text: "Quick log")
                    HStack(spacing: 8) {
                        ForEach([10, 15, 30, 45, 60], id: \.self) { m in
                            Button { store.addSession(kind, label: label.trimmingCharacters(in: .whitespaces), minutes: m); stopTick += 1 } label: {
                                Text("+\(m)").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(kind.color.opacity(0.15)))
                                    .foregroundStyle(kind.color)
                            }.buttonStyle(.plain)
                        }
                    }
                }

                SectionTitle(text: "This week")
                Card {
                    let days = Day.weekDays(now)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(fmtMin(days.reduce(0) { $0 + store.sessionMinutes(kind, on: $1) })) total").font(.headline)
                        Chart {
                            ForEach(days, id: \.self) { d in
                                BarMark(x: .value("Day", String(Day.name(Day.weekday(d)).prefix(2))), y: .value("Minutes", store.sessionMinutes(kind, on: d)))
                                    .foregroundStyle(kind.color.gradient)
                                    .cornerRadius(6)
                            }
                            RuleMark(y: .value("Goal", goal.wrappedValue))
                                .foregroundStyle(Color.white.opacity(0.4))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        .frame(height: 140)
                        if store.isPlanLocked {
                            Label("Daily goal: \(fmtMin(goal.wrappedValue)) · change it on Fri/Sat", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
                        } else {
                            Stepper("Daily goal: \(fmtMin(goal.wrappedValue))", value: goal, in: 5...420, step: 5).font(.subheadline)
                        }
                    }
                }

                SectionTitle(text: "Recent sessions")
                let list = Array(store.data.sessions.filter { $0.kind == kind }.sorted { $0.date > $1.date }.prefix(30))
                if list.isEmpty { Card { Text("No sessions yet. Hit Start.").foregroundStyle(.secondary) } }
                ForEach(list) { s in
                    Button { editingSession = s } label: { Card(padding: 14) {
                        HStack {
                            GlowIcon(category: kind, size: 32)
                            VStack(alignment: .leading) {
                                Text(s.label.isEmpty ? kind.title : s.label).font(.subheadline.weight(.semibold))
                                Text(s.date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(fmtMin(s.minutes)).font(.headline).foregroundStyle(kind.color)
                            Image(systemName: "slider.horizontal.3").font(.caption).foregroundStyle(.secondary)
                        }
                    } }.buttonStyle(.plain)
                }
                if !list.isEmpty { Text("Tap a session to change or delete it. Max 7h per subject a day.").font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }

    func sessionSheet(_ s: Session) -> some View {
        SessionEditor(session: s, maxMinutes: store.remainingToday(s.kind, on: s.date, excluding: s.id)) { m in
            store.updateSession(s.id, minutes: m)
        } onDelete: { store.deleteSession(s.id) }
        .presentationDetents([.height(320)])
    }

    var switcher: some View {
        HStack(spacing: 4) {
            ForEach([Category.study, .language, .physics]) { c in
                Button { withAnimation(.snappy) { kind = c; label = "" } } label: {
                    Image(systemName: c.icon).font(.headline)
                        .frame(width: 44, height: 36)
                        .background(Capsule().fill(kind == c ? c.color.opacity(0.3) : Color.clear))
                        .foregroundStyle(kind == c ? c.color : Color.secondary)
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    func bigButton(_ title: String, icon: String, fill: AnyShapeStyle, action: @escaping () -> Void) -> some View {
        Button(action: { withAnimation(.spring) { action() } }) {
            Label(title, systemImage: icon).font(.headline)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(Capsule().fill(fill))
                .foregroundStyle(.white)
        }.buttonStyle(.plain)
    }
}

// MARK: - Stats

struct HistoryView: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    @State private var msg: String?
    @State private var showSync = false
    @ObservedObject private var sync = GitHubSync.shared

    var weeks: [Date] {
        let s = Day.weekStart(Date())
        return (0..<8).map { Day.cal.date(byAdding: .day, value: -7 * $0, to: s)! }
    }

    var exportURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("10of10-backup.json")
        try? store.exportData().write(to: u)
        return u
    }

    var summaryURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("10of10-summary.md")
        try? store.claudeSummary().write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    var lastDays: [Date] {
        let t = Day.cal.startOfDay(for: Date())
        return (0..<14).reversed().map { Day.cal.date(byAdding: .day, value: -$0, to: t)! }.filter { !Day.isRest($0) }
    }

    var body: some View {
        let week = Day.weekDays(Date()).filter { !Day.isRest($0) }
        Screen(title: "Stats", subtitle: "Your week at a glance") {
            HStack(spacing: 12) {
                tile("🔥", "\(store.streak())", "day streak")
                tile("⭐️", store.weekAverage(Date()).map { String(format: "%.1f", $0) } ?? "–", "avg rating")
                tile("⏱", fmtMin(week.reduce(0) { $0 + store.totalMinutes(on: $1) }), "this week")
            }

            SectionTitle(text: "Time this week")
            Card {
                Chart {
                    ForEach(week, id: \.self) { d in
                        ForEach(Category.allCases) { c in
                            BarMark(x: .value("Day", String(Day.name(Day.weekday(d)).prefix(2))), y: .value("Minutes", store.categoryMinutes(c, on: d)))
                                .foregroundStyle(by: .value("Category", c.title))
                                .cornerRadius(4)
                        }
                    }
                }
                .chartForegroundStyleScale(domain: Category.allCases.map(\.title), range: Category.allCases.map(\.color))
                .chartLegend(position: .bottom)
                .frame(height: 200)
            }

            SectionTitle(text: "Daily ratings · 2 weeks")
            Card {
                Chart {
                    ForEach(lastDays, id: \.self) { d in
                        if let r = store.log(d).rating {
                            LineMark(x: .value("Day", d, unit: .day), y: .value("Rating", r))
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(Theme.accent)
                                .lineStyle(StrokeStyle(lineWidth: 3))
                            PointMark(x: .value("Day", d, unit: .day), y: .value("Rating", r)).foregroundStyle(Theme.pink)
                        }
                    }
                }
                .chartYScale(domain: 0...10)
                .frame(height: 160)
            }

            SectionTitle(text: "Weeks")
            ForEach(weeks, id: \.self) { WeekCard(start: $0) }

            SectionTitle(text: "Claude")
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Button { showSync = true } label: {
                        HStack {
                            Label(sync.isConfigured ? "Auto-sync on" : "Set up auto-sync", systemImage: sync.isConfigured ? "checkmark.icloud.fill" : "icloud.and.arrow.up")
                                .font(.headline).foregroundStyle(sync.isConfigured ? Theme.cyan : Category.claude.color)
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                    }.buttonStyle(.plain)
                    if sync.isConfigured {
                        Text(sync.status.isEmpty ? (sync.lastSync.map { "Last sync \($0.formatted(date: .omitted, time: .shortened))" } ?? "Waiting…") : sync.status)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Divider().overlay(Color.white.opacity(0.1))
                    ShareLink(item: summaryURL) { Label("Send summary to Claude", systemImage: "sparkles").font(.headline).foregroundStyle(Category.claude.color) }
                    Text("Auto-sync uploads your summary to your private GitHub repo whenever something changes, so Claude can read it. You can also share it by hand.").font(.caption).foregroundStyle(.secondary)
                }
            }

            SectionTitle(text: "Backup")
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    ShareLink(item: exportURL) { Label("Export backup", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("Restore from backup", systemImage: "square.and.arrow.down") }
                    if let msg { Text(msg).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .sheet(isPresented: $showSync) { SyncSettingsView() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            do {
                let u = try r.get()
                let ok = u.startAccessingSecurityScopedResource()
                defer { if ok { u.stopAccessingSecurityScopedResource() } }
                try store.importData(Data(contentsOf: u))
                msg = "Restored ✓"
            } catch { msg = "Error: \(error.localizedDescription)" }
        }
    }

    func tile(_ e: String, _ v: String, _ l: String) -> some View {
        Card(padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(e).font(.title3)
                Text(v).font(.title3.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
                Text(l).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct WeekCard: View {
    @EnvironmentObject var store: Store
    let start: Date
    @State private var open = false
    var body: some View {
        let days = Day.weekDays(start).filter { !Day.isRest($0) && $0 <= Date() }
        let k = store.weekKey(start)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Button { withAnimation(.snappy) { open.toggle() } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Week of \(start.formatted(.dateTime.month(.abbreviated).day()))").font(.headline)
                            if let a = store.weekAverage(start) { Text("Daily avg \(String(format: "%.1f", a))").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Text(store.data.weekRatings[k].map { "\($0)/10 \(mood($0))" } ?? "–").font(.title3.bold()).foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(.secondary)
                    }
                }.buttonStyle(.plain)
                if open {
                    ForEach(days, id: \.self) { d in
                        HStack {
                            Text(d.formatted(.dateTime.weekday(.wide))).font(.subheadline)
                            Spacer()
                            Text("\(Int(store.progress(d) * 100))%").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            Text(store.log(d).rating.map { "\($0)/10" } ?? "–").bold().frame(width: 54, alignment: .trailing)
                        }
                    }
                    let totals = Category.allCases.map { c in (c, days.reduce(0) { $0 + store.categoryMinutes(c, on: $1) }) }.filter { $0.1 > 0 }
                    ForEach(totals, id: \.0) { t in
                        Label("\(t.0.title): \(fmtMin(t.1))", systemImage: t.0.icon).font(.caption).foregroundStyle(t.0.color)
                    }
                    RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
                }
            }
        }
    }
}


// MARK: - Session editor

struct SessionEditor: View {
    @Environment(\.dismiss) var dismiss
    let session: Session
    let maxMinutes: Int
    var onSave: (Int) -> Void
    var onDelete: () -> Void
    @State private var minutes = 0

    var body: some View {
        ZStack {
            Backdrop()
            VStack(spacing: 16) {
                Text(session.label.isEmpty ? session.kind.title : session.label).font(.headline)
                Text(fmtMin(minutes)).font(.system(size: 44, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
                HStack(spacing: 10) {
                    ForEach([-60, -15, -5, 5, 15, 60], id: \.self) { d in
                        Button { minutes = min(max(0, minutes + d), max(0, maxMinutes)) } label: {
                            Text(d > 0 ? "+\(d)" : "\(d)").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.08)))
                        }.buttonStyle(.plain)
                    }
                }
                Text("Max \(fmtMin(max(0, maxMinutes))) for this session (7h per subject a day).").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    Button(role: .destructive) { onDelete(); dismiss() } label: {
                        Label("Delete", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 46)
                    }.buttonStyle(.bordered).tint(.red)
                    Button { onSave(minutes); dismiss() } label: {
                        Text("Save").bold().frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().fill(Theme.accent)).foregroundStyle(.white)
                    }.buttonStyle(.plain)
                }
            }.padding(20)
        }
        .preferredColorScheme(.dark)
        .onAppear { minutes = min(session.minutes, max(0, maxMinutes)) }
    }
}
