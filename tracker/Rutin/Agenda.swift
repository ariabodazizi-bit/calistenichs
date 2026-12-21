import SwiftUI
import UserNotifications

enum AgendaKind: String, Codable, CaseIterable, Identifiable {
    case note, meeting, event
    var id: String { rawValue }
    var title: String {
        switch self {
        case .note: "Note"
        case .meeting: "Meeting"
        case .event: "Event"
        }
    }
    var plural: String {
        switch self {
        case .note: "Notes"
        case .meeting: "Meetings"
        case .event: "Events"
        }
    }
    var icon: String {
        switch self {
        case .note: "note.text"
        case .meeting: "person.2.fill"
        case .event: "party.popper.fill"
        }
    }
    var color: Color {
        switch self {
        case .note: Color(hex: 0xE9C46A)
        case .meeting: Color(hex: 0xFF4D6D)
        case .event: Color(hex: 0xD98FA6)
        }
    }
}

struct AgendaItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: AgendaKind
    var title: String
    var notes: String = ""
    var date: Date
    var hasTime: Bool = false
    var place: String = ""
    var done: Bool = false
}

extension Store {
    var agenda: [AgendaItem] {
        get { data.agenda ?? [] }
        set { data.agenda = newValue }
    }

    func saveAgenda(_ item: AgendaItem) {
        var list = agenda
        if let i = list.firstIndex(where: { $0.id == item.id }) { list[i] = item } else { list.append(item) }
        agenda = list
    }

    func deleteAgenda(_ id: UUID) { agenda = agenda.filter { $0.id != id } }

    func toggleAgendaDone(_ id: UUID) {
        var list = agenda
        if let i = list.firstIndex(where: { $0.id == id }) { list[i].done.toggle() }
        agenda = list
    }

    /// Reminders: 3, 2, 1 days before and on the day (9:00), plus 1 hour before if it has a time.
    nonisolated static func scheduleAgenda(_ items: [AgendaItem]) {
        let c = UNUserNotificationCenter.current()
        c.getPendingNotificationRequests { pending in
            c.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("ag-") })
            let cal = Calendar.current
            let now = Date()
            var reqs: [(Date, UNNotificationRequest)] = []
            for it in items where !it.done {
                let day = cal.startOfDay(for: it.date)
                let when = it.hasTime ? " at \(it.date.formatted(date: .omitted, time: .shortened))" : ""
                let place = it.place.isEmpty ? "" : " · \(it.place)"
                for back in [3, 2, 1, 0] {
                    let d = cal.date(byAdding: .day, value: -back, to: day)!
                    var fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: d)!
                    if back == 0 && it.hasTime && it.date < fire { fire = it.date.addingTimeInterval(-3 * 3600) }
                    guard fire > now else { continue }
                    let n = UNMutableNotificationContent()
                    let lead = back == 0 ? "Today" : back == 1 ? "Tomorrow" : "In \(back) days"
                    n.title = "\(lead): \(it.title)"
                    n.subtitle = "\(it.kind.title)\(when)\(place)"
                    n.body = it.notes.isEmpty ? "Don't forget." : it.notes
                    n.sound = .default
                    reqs.append((fire, req("ag-\(it.id.uuidString)-\(back)", n, fire)))
                }
                if it.hasTime {
                    let fire = it.date.addingTimeInterval(-3600)
                    if fire > now {
                        let n = UNMutableNotificationContent()
                        n.title = "In 1 hour: \(it.title)"
                        n.subtitle = "\(it.kind.title)\(when)\(place)"
                        n.body = it.notes.isEmpty ? "Get ready." : it.notes
                        n.sound = .default
                        reqs.append((fire, req("ag-\(it.id.uuidString)-h", n, fire)))
                    }
                }
            }
            // iOS keeps at most 64 pending; leave room for the daily reminders.
            for (_, r) in reqs.sorted(by: { $0.0 < $1.0 }).prefix(56) { c.add(r) }
        }
    }

    nonisolated private static func req(_ id: String, _ n: UNNotificationContent, _ d: Date) -> UNNotificationRequest {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        return UNNotificationRequest(identifier: id, content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }
}

func relativeDay(_ d: Date) -> String {
    let cal = Calendar.current
    let n = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
    switch n {
    case 0: return "Today"
    case 1: return "Tomorrow"
    case -1: return "Yesterday"
    case 2...6: return d.formatted(.dateTime.weekday(.wide))
    case let x where x < 0: return "\(-x) days ago"
    default: return "In \(n) days"
    }
}

// MARK: - Views

struct AgendaView: View {
    @EnvironmentObject var store: Store
    @State private var filter: AgendaKind?
    @State private var editing: AgendaItem?
    @State private var showPast = false
    @State private var showCalendar = false

    var items: [AgendaItem] { store.agenda.filter { filter == nil || $0.kind == filter }.sorted { $0.date < $1.date } }

    var modeSwitch: some View {
        HStack(spacing: 4) {
            ForEach([false, true], id: \.self) { cal in
                Button { withAnimation(.snappy) { showCalendar = cal } } label: {
                    Image(systemName: cal ? "calendar" : "list.bullet").font(.headline)
                        .frame(width: 44, height: 36)
                        .background(Capsule().fill(showCalendar == cal ? Theme.maroon.opacity(0.6) : Color.clear))
                        .foregroundStyle(showCalendar == cal ? Theme.pink : Color.secondary)
                }.buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.07)))
    }

    var body: some View {
        let today = Calendar.current.startOfDay(for: Date())
        let upcoming = items.filter { !$0.done && $0.date >= today }
        let soon = upcoming.filter { $0.date < Calendar.current.date(byAdding: .day, value: 4, to: today)! }
        let later = upcoming.filter { !soon.contains($0) }
        let past = items.filter { $0.done || $0.date < today }.reversed()

        ZStack(alignment: .bottomTrailing) {
            Screen(title: "Agenda", subtitle: "Notes, meetings and events", accessory: AnyView(modeSwitch)) {
                if showCalendar {
                    CalendarPanel { editing = $0 }
                } else {
                HStack(spacing: 10) {
                    ForEach(AgendaKind.allCases) { k in
                        let n = store.agenda.filter { $0.kind == k && !$0.done && $0.date >= today }.count
                        Button { withAnimation(.snappy) { filter = filter == k ? nil : k } } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: k.icon).foregroundStyle(k.color)
                                Text("\(n)").font(.title2.weight(.heavy))
                                Text(k.plural).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(filter == k ? k.color.opacity(0.22) : Color.white.opacity(0.06)))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(filter == k ? k.color : Color.white.opacity(0.09), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }

                if upcoming.isEmpty && past.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Nothing here yet").font(.headline)
                            Text("Tap + to add a note, meeting or event. You'll get reminders 3, 2 and 1 days before, and on the day.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                if !soon.isEmpty {
                    SectionTitle(text: "Next 3 days")
                    ForEach(soon) { it in AgendaCard(item: it, highlight: true) { editing = $0 } }
                }
                if !later.isEmpty {
                    SectionTitle(text: "Later")
                    ForEach(later) { it in AgendaCard(item: it) { editing = $0 } }
                }
                if !past.isEmpty {
                    Button { withAnimation(.snappy) { showPast.toggle() } } label: {
                        HStack {
                            SectionTitle(text: "Done & past (\(past.count))")
                            Image(systemName: "chevron.down").rotationEffect(.degrees(showPast ? 180 : 0)).foregroundStyle(.secondary).padding(.top, 6)
                        }
                    }.buttonStyle(.plain)
                    if showPast { ForEach(Array(past)) { it in AgendaCard(item: it) { editing = $0 }.opacity(0.55) } }
                }
                }
                Spacer(minLength: 70)
            }

            Button {
                editing = AgendaItem(kind: filter ?? .note, title: "", date: Calendar.current.date(byAdding: .day, value: 3, to: Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: Date())!)!)
            } label: {
                Image(systemName: "plus").font(.title2.weight(.bold)).foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(Circle().fill(Theme.accent))
                    .shadow(color: Theme.violet.opacity(0.6), radius: 14)
            }
            .padding(22)
        }
        .sheet(item: $editing) { it in AgendaEditor(item: it, isNew: !store.agenda.contains { $0.id == it.id }) }
    }
}

struct AgendaCard: View {
    @EnvironmentObject var store: Store
    let item: AgendaItem
    var highlight = false
    var onTap: (AgendaItem) -> Void

    var body: some View {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: item.date)).day ?? 0
        Button { onTap(item) } label: {
            Card(padding: 14) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 2) {
                        Text(item.date.formatted(.dateTime.day())).font(.title2.weight(.heavy))
                        Text(item.date.formatted(.dateTime.month(.abbreviated)).uppercased()).font(.caption2.weight(.bold)).foregroundStyle(item.kind.color)
                    }
                    .frame(width: 52, height: 56)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(item.kind.color.opacity(0.15)))
                    .shadow(color: item.kind.color.opacity(highlight ? 0.5 : 0), radius: 8)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: item.kind.icon).font(.caption).foregroundStyle(item.kind.color)
                            Text(item.title).font(.headline).strikethrough(item.done, color: Color.white.opacity(0.5)).lineLimit(2)
                        }
                        Text(relativeDay(item.date) + (item.hasTime ? " · \(item.date.formatted(date: .omitted, time: .shortened))" : "") + (item.place.isEmpty ? "" : " · \(item.place)"))
                            .font(.caption.weight(.semibold)).foregroundStyle(days <= 0 && !item.done ? item.kind.color : .secondary)
                        if !item.notes.isEmpty {
                            Text(item.notes).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                        }
                    }
                    Spacer(minLength: 0)
                    Button { withAnimation(.spring) { store.toggleAgendaDone(item.id) } } label: {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.system(size: 26))
                            .foregroundStyle(item.done ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.white.opacity(0.3)))
                    }.buttonStyle(.plain)
                }
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(item.done ? "Mark not done" : "Mark done", systemImage: "checkmark") { store.toggleAgendaDone(item.id) }
            Button("Delete", systemImage: "trash", role: .destructive) { store.deleteAgenda(item.id) }
        }
    }
}

struct AgendaEditor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var item: AgendaItem
    let isNew: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Backdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 8) {
                            ForEach(AgendaKind.allCases) { k in
                                Button { withAnimation(.snappy) { item.kind = k; if k != .note { item.hasTime = true } } } label: {
                                    Label(k.title, systemImage: k.icon).font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity, minHeight: 40)
                                        .background(Capsule().fill(item.kind == k ? k.color.opacity(0.25) : Color.white.opacity(0.06)))
                                        .overlay(Capsule().stroke(item.kind == k ? k.color : Color.clear, lineWidth: 1.5))
                                        .foregroundStyle(.white)
                                }.buttonStyle(.plain)
                            }
                        }
                        NoteField(placeholder: item.kind == .note ? "What's due?" : item.kind == .meeting ? "Meeting with…" : "Event name", text: $item.title).font(.title3)

                        SectionTitle(text: item.kind == .note ? "Deadline" : "When")
                        Card {
                            VStack(spacing: 10) {
                                DatePicker("Date", selection: $item.date, displayedComponents: item.hasTime ? [.date, .hourAndMinute] : [.date])
                                Toggle("Specific time", isOn: $item.hasTime.animation())
                            }
                        }
                        HStack(spacing: 8) {
                            ForEach([1, 3, 7, 14], id: \.self) { d in
                                Button { item.date = Calendar.current.date(byAdding: .day, value: d, to: Date())! } label: {
                                    Chip(text: d == 1 ? "Tomorrow" : "+\(d)d")
                                }.buttonStyle(.plain)
                            }
                        }

                        if item.kind != .note {
                            SectionTitle(text: "Where")
                            NoteField(placeholder: "Place or link (optional)", text: $item.place)
                        }

                        SectionTitle(text: "Notes")
                        TextEditor(text: $item.notes)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 120)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))

                        Label("Reminders 3, 2 and 1 days before and on the day at 9:00\(item.hasTime ? ", plus 1 hour before" : ""). Your notes show in each reminder.", systemImage: "bell.badge.fill")
                            .font(.caption).foregroundStyle(.secondary)

                        if !isNew {
                            Button(role: .destructive) { store.deleteAgenda(item.id); dismiss() } label: {
                                Label("Delete", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44)
                            }.buttonStyle(.bordered).tint(.red)
                        }
                    }.padding(18)
                }
            }
            .navigationTitle(isNew ? "New \(item.kind.title.lowercased())" : item.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { store.saveAgenda(item); dismiss() }.bold()
                        .disabled(item.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
