import SwiftUI
import UniformTypeIdentifiers

@main
struct RutinApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView().tabItem { Label("Bugün", systemImage: "checklist") }
                ProgramView().tabItem { Label("Program", systemImage: "calendar") }
                SessionView(kind: .language).tabItem { Label("Dil", systemImage: Category.language.icon) }
                SessionView(kind: .physics).tabItem { Label("Fizik", systemImage: Category.physics.icon) }
                HistoryView().tabItem { Label("Geçmiş", systemImage: "chart.bar.fill") }
            }
            .environmentObject(store)
            .onAppear { Store.scheduleReminders() }
        }
    }
}

// MARK: - Ortak

struct RatingPicker: View {
    @Binding var value: Int?
    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)
        LazyVGrid(columns: cols, spacing: 6) {
            ForEach(1...10, id: \.self) { n in
                Button { value = (value == n ? nil : n) } label: {
                    Text("\(n)").font(.headline).frame(maxWidth: .infinity, minHeight: 38)
                        .background(value == n ? color(n) : Color.secondary.opacity(0.15))
                        .foregroundStyle(value == n ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain)
            }
        }.padding(.vertical, 4)
    }
    func color(_ n: Int) -> Color { n <= 3 ? .red : n <= 6 ? .orange : n <= 8 ? .blue : .green }
}

struct Ring: View {
    var value: Double
    var color: Color = .accentColor
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 10)
            Circle().trim(from: 0, to: min(1, value)).stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("%\(Int(min(1, value) * 100))").font(.headline)
        }
    }
}

func fmtMin(_ m: Int) -> String { m >= 60 ? "\(m / 60) sa \(m % 60) dk" : "\(m) dk" }

// MARK: - Bugün

struct TodayView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                let today = ctx.date
                List {
                    Section {
                        HStack(spacing: 16) {
                            Ring(value: store.progress(today)).frame(width: 80, height: 80)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(Day.pretty(today)).font(.headline)
                                if Day.isRest(today) { Text("Dinlenme günü 🌴").foregroundStyle(.secondary) }
                                else {
                                    let items = store.plan(for: today)
                                    Text("\(items.filter { store.isDone($0, on: today) }.count)/\(items.count) görev tamam").foregroundStyle(.secondary)
                                }
                            }
                        }.padding(.vertical, 4)
                    }
                    if Day.isRest(today) {
                        Section { Text("Cuma senin dinlenme günün. Görev yok, puan yok. İyi dinlen!") }
                    } else {
                        Section("Görevler") {
                            let items = store.plan(for: today)
                            if items.isEmpty { Text("Bugün için program yok. Program sekmesinden ekle.").foregroundStyle(.secondary) }
                            ForEach(items) { TaskRow(item: $0, day: today) }
                        }
                        Section("Günün puanı") {
                            RatingPicker(value: Binding(get: { store.log(today).rating }, set: { v in store.updateLog(today) { $0.rating = v } }))
                            TextField("Not (isteğe bağlı)", text: Binding(get: { store.log(today).note }, set: { v in store.updateLog(today) { $0.note = v } }), axis: .vertical)
                        }
                        if Day.weekday(today) == 5 {
                            WeekRatingSection(date: today)
                        }
                    }
                }
                .navigationTitle("Bugün")
            }
        }
    }
}

struct TaskRow: View {
    @EnvironmentObject var store: Store
    let item: PlanItem
    let day: Date
    var body: some View {
        let done = store.isDone(item, on: day)
        HStack {
            Image(systemName: item.category.icon).foregroundStyle(item.category.color).frame(width: 28)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).strikethrough(done)
                if item.targetMinutes > 0 {
                    let m = store.minutes(item, on: day)
                    ProgressView(value: min(1, Double(m) / Double(item.targetMinutes))).tint(item.category.color)
                    Text("\(fmtMin(m)) / \(fmtMin(item.targetMinutes))" + (item.category.isSessionBased ? " · \(item.category.title) sekmesinden" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if item.targetMinutes == 0 {
                Button { store.toggle(item, on: day) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(done ? .green : .secondary)
                }.buttonStyle(.plain)
            } else if !item.category.isSessionBased {
                Menu {
                    ForEach([5, 15, 30, 60], id: \.self) { m in Button("+\(m) dk") { store.addMinutes(item, m, on: day) } }
                    Button("−15 dk") { store.addMinutes(item, -15, on: day) }
                    Button("Tamamlandı") { store.addMinutes(item, max(0, item.targetMinutes - store.minutes(item, on: day)), on: day) }
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "plus.circle").font(.title2).foregroundStyle(done ? .green : item.category.color)
                }
            } else if done {
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
            }
        }
    }
}

struct WeekRatingSection: View {
    @EnvironmentObject var store: Store
    let date: Date
    var body: some View {
        let k = store.weekKey(date)
        Section("Haftanın puanı") {
            if let a = store.weekAverage(date) { Text("Günlük puan ortalaması: \(String(format: "%.1f", a))").font(.caption).foregroundStyle(.secondary) }
            RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
            TextField("Hafta notu", text: Binding(get: { store.data.weekNotes[k] ?? "" }, set: { store.data.weekNotes[k] = $0 }), axis: .vertical)
        }
    }
}

// MARK: - Program

struct ProgramView: View {
    @EnvironmentObject var store: Store
    @State private var wd = Day.weekday(Date()) == Day.friday ? 7 : Day.weekday(Date())
    @State private var editing: PlanItem?
    @State private var adding = false
    @State private var copyAlert = false

    var items: Binding<[PlanItem]> {
        Binding(get: { store.data.program[String(wd)] ?? [] }, set: { store.data.program[String(wd)] = $0 })
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Gün", selection: $wd) {
                    ForEach(Day.order, id: \.self) { Text(String(Day.name($0).prefix(3))).tag($0) }
                }.pickerStyle(.segmented).listRowBackground(Color.clear)
                Section(Day.name(wd)) {
                    ForEach(items.wrappedValue) { it in
                        Button { editing = it } label: {
                            HStack {
                                Image(systemName: it.category.icon).foregroundStyle(it.category.color).frame(width: 28)
                                Text(it.title).foregroundStyle(.primary)
                                Spacer()
                                Text(it.targetMinutes > 0 ? fmtMin(it.targetMinutes) : "✓").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { items.wrappedValue.remove(atOffsets: $0) }
                    .onMove { items.wrappedValue.move(fromOffsets: $0, toOffset: $1) }
                    Button { adding = true } label: { Label("Görev ekle", systemImage: "plus") }
                }
                Section {
                    Button("Bu günü diğer tüm günlere kopyala") { copyAlert = true }
                } footer: { Text("Cuma dinlenme günü, programda yok.") }
            }
            .navigationTitle("Haftalık program")
            .toolbar { EditButton() }
            .sheet(item: $editing) { it in
                ItemEditor(item: it) { new in
                    if let i = items.wrappedValue.firstIndex(where: { $0.id == new.id }) { items.wrappedValue[i] = new }
                }
            }
            .sheet(isPresented: $adding) {
                ItemEditor(item: PlanItem(title: "", category: .sport, targetMinutes: 30)) { items.wrappedValue.append($0) }
            }
            .alert("Diğer günlerin programı silinip bu günle değiştirilsin mi?", isPresented: $copyAlert) {
                Button("Kopyala", role: .destructive) {
                    let src = items.wrappedValue
                    for d in Day.order where d != wd {
                        store.data.program[String(d)] = src.map { PlanItem(title: $0.title, category: $0.category, targetMinutes: $0.targetMinutes) }
                    }
                }
                Button("Vazgeç", role: .cancel) {}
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
            Form {
                TextField("Görev adı", text: $item.title)
                Picker("Kategori", selection: $item.category) {
                    ForEach(Category.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                Stepper(item.targetMinutes == 0 ? "Hedef: sadece tik" : "Hedef: \(fmtMin(item.targetMinutes))", value: $item.targetMinutes, in: 0...600, step: 5)
                if item.category.isSessionBased {
                    Text("Bu görevin süresi \(item.category.title) sekmesindeki zamanlayıcıdan otomatik gelir.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Görev")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { onSave(item); dismiss() }.disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

// MARK: - Dil / Fizik

struct SessionView: View {
    @EnvironmentObject var store: Store
    let kind: Category
    @State private var label = ""
    @State private var manual = 30

    var goal: Binding<Int> {
        kind == .language
            ? Binding(get: { store.data.languageGoal }, set: { store.data.languageGoal = $0 })
            : Binding(get: { store.data.physicsGoal }, set: { store.data.physicsGoal = $0 })
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let now = ctx.date
                let todayMin = store.sessionMinutes(kind, on: now)
                let running = store.data.timer?.kind == kind ? store.data.timer : nil
                let live = running.map { Int(now.timeIntervalSince($0.start)) } ?? 0
                List {
                    Section {
                        HStack(spacing: 16) {
                            Ring(value: Double(todayMin * 60 + live) / Double(max(1, goal.wrappedValue) * 60), color: kind.color).frame(width: 90, height: 90)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Bugün: \(fmtMin(todayMin + live / 60))").font(.headline)
                                Text("Hedef: \(fmtMin(goal.wrappedValue))").foregroundStyle(.secondary)
                                Text("Bu hafta: \(fmtMin(Day.weekDays(now).reduce(0) { $0 + store.sessionMinutes(kind, on: $1) }))").font(.caption).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 4)
                        Stepper("Günlük hedef: \(goal.wrappedValue) dk", value: goal, in: 5...300, step: 5)
                    }
                    Section("Zamanlayıcı") {
                        if let r = running {
                            Text("\(r.label.isEmpty ? kind.title : r.label)").font(.headline)
                            Text(String(format: "%02d:%02d:%02d", live / 3600, live / 60 % 60, live % 60))
                                .font(.system(size: 44, weight: .semibold, design: .monospaced)).frame(maxWidth: .infinity)
                            Button { store.stopTimer() } label: { Label("Durdur ve kaydet", systemImage: "stop.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.borderedProminent).tint(.red)
                        } else {
                            TextField(kind == .language ? "Dil (ör. İngilizce, Almanca)" : "Konu (ör. Elektrik, Mekanik)", text: $label)
                            Button { store.startTimer(kind, label: label.trimmingCharacters(in: .whitespaces)) } label: {
                                Label("Başlat", systemImage: "play.fill").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent).tint(kind.color)
                        }
                    }
                    Section("Elle ekle") {
                        Stepper("\(manual) dk", value: $manual, in: 5...300, step: 5)
                        Button("Ekle") { store.addSession(kind, label: label.trimmingCharacters(in: .whitespaces), minutes: manual) }
                    }
                    Section("Son oturumlar") {
                        let list = store.data.sessions.filter { $0.kind == kind }.sorted { $0.date > $1.date }.prefix(40)
                        if list.isEmpty { Text("Henüz oturum yok.").foregroundStyle(.secondary) }
                        ForEach(Array(list)) { s in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(s.label.isEmpty ? kind.title : s.label)
                                    Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(fmtMin(s.minutes)).bold()
                            }
                            .swipeActions { Button("Sil", role: .destructive) { store.deleteSession(s.id) } }
                        }
                    }
                }
                .navigationTitle(kind.title)
            }
        }
    }
}

// MARK: - Geçmiş

struct HistoryView: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    @State private var msg: String?

    var weeks: [Date] {
        let s = Day.weekStart(Date())
        return (0..<8).map { Day.cal.date(byAdding: .day, value: -7 * $0, to: s)! }
    }

    var exportURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rutin-yedek.json")
        try? store.exportData().write(to: u)
        return u
    }

    var summaryURL: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("rutin-ozet.md")
        try? store.claudeSummary().write(to: u, atomically: true, encoding: .utf8)
        return u
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(weeks, id: \.self) { w in
                    WeekCard(start: w)
                }
                Section {
                    ShareLink(item: summaryURL) { Label("Claude'a gönder (özet)", systemImage: "sparkles") }
                } header: { Text("Claude") } footer: { Text("Kestirmeler otomasyonu bu özeti her gece Google Drive'a kaydedebilir, Claude da oradan okur.") }
                Section("Yedek") {
                    ShareLink(item: exportURL) { Label("Yedeği dışa aktar", systemImage: "square.and.arrow.up") }
                    Button { importing = true } label: { Label("Yedekten geri yükle", systemImage: "square.and.arrow.down") }
                    if let msg { Text(msg).font(.caption) }
                }
            }
            .navigationTitle("Geçmiş")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
                do {
                    let u = try r.get()
                    let ok = u.startAccessingSecurityScopedResource()
                    defer { if ok { u.stopAccessingSecurityScopedResource() } }
                    try store.importData(Data(contentsOf: u))
                    msg = "Geri yüklendi ✓"
                } catch { msg = "Hata: \(error.localizedDescription)" }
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
        Section {
            DisclosureGroup(isExpanded: $open) {
                ForEach(days, id: \.self) { d in
                    HStack {
                        Text(Day.pretty(d)).font(.subheadline)
                        Spacer()
                        Text("%\(Int(store.progress(d) * 100))").foregroundStyle(.secondary)
                        Text(store.log(d).rating.map { "\($0)/10" } ?? "–").bold().frame(width: 50, alignment: .trailing)
                    }
                }
                let totals = Category.allCases.map { c in (c, days.reduce(0) { $0 + store.categoryMinutes(c, on: $1) }) }.filter { $0.1 > 0 }
                ForEach(totals, id: \.0) { t in
                    Label("\(t.0.title): \(fmtMin(t.1))", systemImage: t.0.icon).font(.caption).foregroundStyle(t.0.color)
                }
                Text("Haftanın puanı").font(.caption).foregroundStyle(.secondary)
                RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(start.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "tr_TR"))) + " haftası").font(.headline)
                        if let a = store.weekAverage(start) { Text("Gün ortalaması \(String(format: "%.1f", a))").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(store.data.weekRatings[k].map { "\($0)/10" } ?? "–").font(.title3).bold()
                }
            }
        }
    }
}
