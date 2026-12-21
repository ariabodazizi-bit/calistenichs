import SwiftUI

/// Month calendar: plan days, agenda items, and "get ready" days (1–3 days before something).
struct CalendarPanel: View {
    @EnvironmentObject var store: Store
    @State private var month = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date()))!
    @State private var selected = Calendar.current.startOfDay(for: Date())
    var onEdit: (AgendaItem) -> Void

    private let cal = Calendar.current

    func items(on d: Date) -> [AgendaItem] {
        store.agenda.filter { cal.isDate($0.date, inSameDayAs: d) }.sorted { $0.date < $1.date }
    }

    /// Undone items happening 1–3 days after d.
    func prep(for d: Date) -> [(AgendaItem, Int)] {
        store.agenda.compactMap { it in
            guard !it.done else { return nil }
            let n = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: it.date)).day ?? 0
            return (1...3).contains(n) ? (it, n) : nil
        }.sorted { $0.1 < $1.1 }
    }

    var days: [Date?] {
        let first = month
        let count = cal.range(of: .day, in: .month, for: first)!.count
        let lead = (cal.component(.weekday, from: first) - 1) // Sunday first
        return Array(repeating: nil, count: lead) + (0..<count).map { cal.date(byAdding: .day, value: $0, to: first)! }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Card(padding: 14) {
                VStack(spacing: 10) {
                    HStack {
                        Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 36, height: 36) }
                        Spacer()
                        Text(month.formatted(.dateTime.month(.wide).year())).font(.headline)
                        Spacer()
                        Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 36, height: 36) }
                    }
                    .buttonStyle(.plain).foregroundStyle(Theme.pink)

                    let cols = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
                    LazyVGrid(columns: cols, spacing: 6) {
                        ForEach(["S", "M", "T", "W", "T", "F", "S"].indices, id: \.self) { i in
                            Text(["S", "M", "T", "W", "T", "F", "S"][i]).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                        }
                        ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                            if let d { cell(d) } else { Color.clear.frame(height: 44) }
                        }
                    }
                    HStack(spacing: 12) {
                        legend(AgendaKind.note.color, "Note")
                        legend(AgendaKind.meeting.color, "Meeting")
                        legend(AgendaKind.event.color, "Event")
                        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 3).stroke(Theme.pink, lineWidth: 1).frame(width: 10, height: 10); Text("Get ready").font(.caption2) }
                    }.foregroundStyle(.secondary)
                }
            }
            detail(selected)
        }
    }

    func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { Circle().fill(c).frame(width: 6, height: 6); Text(t).font(.caption2) }
    }

    func shift(_ n: Int) {
        withAnimation(.snappy) { month = cal.date(byAdding: .month, value: n, to: month)! }
    }

    func cell(_ d: Date) -> some View {
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let isToday = cal.isDateInToday(d)
        let its = items(on: d)
        let ready = !prep(for: d).isEmpty && d >= cal.startOfDay(for: Date())
        return Button { withAnimation(.snappy) { selected = d } } label: {
            VStack(spacing: 3) {
                Text("\(cal.component(.day, from: d))")
                    .font(.subheadline.weight(isToday ? .heavy : .medium))
                    .foregroundStyle(Day.isRest(d) ? Color.secondary : Color.white)
                HStack(spacing: 2) {
                    ForEach(Array(its.prefix(3))) { Circle().fill($0.kind.color).frame(width: 5, height: 5) }
                }.frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSel ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(isToday ? Theme.maroon.opacity(0.45) : Color.white.opacity(0.03))))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ready && !isSel ? Theme.pink.opacity(0.7) : Color.clear, lineWidth: 1))
        }.buttonStyle(.plain)
    }

    @ViewBuilder func detail(_ d: Date) -> some View {
        let its = items(on: d)
        let pr = prep(for: d)
        let plan = store.plan(for: d)
        SectionTitle(text: d.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        if !pr.isEmpty {
            Card(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Get ready for", systemImage: "exclamationmark.circle.fill").font(.headline).foregroundStyle(Theme.pink)
                    ForEach(pr, id: \.0.id) { p in
                        let it = p.0, n = p.1
                        HStack {
                            Image(systemName: it.kind.icon).foregroundStyle(it.kind.color)
                            Text(it.title).font(.subheadline)
                            Spacer()
                            Text(n == 1 ? "next day" : "in \(n) days").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        ForEach(its) { AgendaCard(item: $0, highlight: true, onTap: onEdit) }
        if Day.isRest(d) {
            Card { Text("🌙 Weekend. No plan. Good day to plan next week.").foregroundStyle(.secondary) }
        } else if !plan.isEmpty {
            Card(padding: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Plan").font(.headline)
                    ForEach(plan) { p in
                        HStack {
                            Image(systemName: p.category.icon).foregroundStyle(p.category.color).frame(width: 22)
                            Text(p.title).font(.subheadline)
                            Spacer()
                            if d <= Date() {
                                Image(systemName: store.isDone(p, on: d) ? "checkmark.circle.fill" : "circle").foregroundStyle(store.isDone(p, on: d) ? Color.green : Color.secondary)
                            } else {
                                Text(p.targetMinutes > 0 ? fmtMin(p.targetMinutes) : "✓").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        if its.isEmpty && pr.isEmpty && plan.isEmpty && !Day.isRest(d) {
            Card { Text("Nothing on this day.").foregroundStyle(.secondary) }
        }
    }
}
