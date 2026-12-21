import SwiftUI
import Charts

struct StatsView: View {
    @EnvironmentObject var store: Store

    var weeks: [Date] {
        let s = Day.weekStart(Date())
        return (0..<8).map { Day.cal.date(byAdding: .day, value: -7 * $0, to: s)! }.filter { w in
            store.data.startDate.map { w >= Day.weekStart($0) } ?? true
        }
    }

    var ratedDays: [(Date, Int)] {
        let t = Day.cal.startOfDay(for: Date())
        return (0..<28).reversed().map { Day.cal.date(byAdding: .day, value: -$0, to: t)! }.compactMap { d in store.log(d).rating.map { (d, $0) } }
    }

    var body: some View {
        let week = Day.weekDays(Date())
        let total = week.reduce(0) { $0 + store.totalMinutes(on: $1) }
        let subjects = Category.allCases.map { c in (c, week.reduce(0) { $0 + store.minutes(c, on: $1) }) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        Screen(title: "Stats", subtitle: store.data.startDate.map { "Since \($0.formatted(.dateTime.month(.wide).day()))" }) {
            HStack(alignment: .top) {
                figure(fmtMin(total), "this week")
                Spacer()
                figure("\(store.streak())", "day streak")
                Spacer()
                figure(store.weekAverage(Date()).map { String(format: "%.1f", $0) } ?? "–", "average rating")
            }.padding(.vertical, 6)

            SectionTitle(text: "Time this week")
            Card {
                if total == 0 {
                    Text("No time logged this week yet.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        Chart {
                            ForEach(week, id: \.self) { d in
                                ForEach(Category.allCases) { c in
                                    BarMark(x: .value("Day", String(Day.name(Day.weekday(d)).prefix(3))), y: .value("Minutes", store.minutes(c, on: d)), width: .ratio(0.55))
                                        .foregroundStyle(c.color)
                                }
                            }
                        }
                        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
                        .chartYAxis { AxisMarks(position: .leading, values: hourTicks(week.map { store.totalMinutes(on: $0) }.max() ?? 0)) { v in
                            AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                            AxisValueLabel { if let m = v.as(Int.self) { Text(fmtMin(m)) } }
                        } }
                        .frame(height: 190)
                        ForEach(subjects, id: \.0) { s in
                            HStack {
                                Circle().fill(s.0.color).frame(width: 9, height: 9)
                                Text(s.0.title).font(.subheadline)
                                Spacer()
                                Text(fmtMin(s.1)).font(.subheadline.weight(.semibold).monospacedDigit())
                            }
                        }
                    }
                }
            }

            SectionTitle(text: "Your ratings")
            Card {
                if ratedDays.count < 2 {
                    Text("Rate at least two days to see the line.").foregroundStyle(.secondary)
                } else {
                    Chart {
                        ForEach(ratedDays, id: \.0) { d, r in
                            LineMark(x: .value("Day", d, unit: .day), y: .value("Rating", r)).foregroundStyle(Theme.rose).lineStyle(StrokeStyle(lineWidth: 2.5))
                            PointMark(x: .value("Day", d, unit: .day), y: .value("Rating", r)).foregroundStyle(Theme.rose)
                        }
                    }
                    .chartYScale(domain: 0...10)
                    .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel() } }
                    .chartYAxis { AxisMarks(position: .leading, values: [0, 5, 10]) { _ in AxisGridLine().foregroundStyle(Color.white.opacity(0.06)); AxisValueLabel() } }
                    .frame(height: 150)
                }
            }

            SectionTitle(text: "Weeks")
            ForEach(weeks, id: \.self) { WeekCard(start: $0) }
        }
    }

    func figure(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(.display(32)).foregroundStyle(Theme.ivory)
            Text(l).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct WeekCard: View {
    @EnvironmentObject var store: Store
    let start: Date
    @State private var open = false
    var body: some View {
        let days = Day.weekDays(start).filter { !Day.isRest($0) && $0 <= Date() && !store.isBeforeStart($0) }
        let k = store.weekKey(start)
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Button { withAnimation(.snappy) { open.toggle() } } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Week of \(start.formatted(.dateTime.month(.abbreviated).day()))").font(.headline)
                            Text(fmtMin(Day.weekDays(start).reduce(0) { $0 + store.totalMinutes(on: $1) })).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(store.data.weekRatings[k].map { "\($0)/10" } ?? "Not rated").font(store.data.weekRatings[k] == nil ? .subheadline : .display(22)).foregroundStyle(store.data.weekRatings[k] == nil ? Color.secondary : Theme.ivory)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if open {
                    ForEach(days, id: \.self) { d in
                        HStack {
                            Text(d.formatted(.dateTime.weekday(.wide))).font(.subheadline)
                            Spacer()
                            Text("\(Int(store.progress(d) * 100))% done").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            Text(store.log(d).rating.map { "\($0)/10" } ?? "–").font(.subheadline.weight(.semibold)).frame(width: 52, alignment: .trailing)
                        }
                    }
                    RatingPicker(value: Binding(get: { store.data.weekRatings[k] }, set: { store.data.weekRatings[k] = $0 }))
                }
            }
        }
    }
}
