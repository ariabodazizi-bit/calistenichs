import SwiftUI
import Charts

struct FocusView: View {
    @EnvironmentObject var store: Store
    @Binding var kind: Category
    @State private var label = ""
    @State private var fixing: TimeTarget?
    @State private var stopTick = 0

    /// Today's subjects first.
    var subjects: [Category] {
        let planned = store.plan(for: Date()).map(\.category)
        let base: [Category] = [.study, .language, .physics, .sport, .claude, .other]
        return base.filter { planned.contains($0) } + base.filter { !planned.contains($0) }
    }

    var body: some View {
        let now = Date()
        let mins = store.minutes(kind, on: now)
        let goal = store.goal(kind, on: now)
        let running = store.data.timer
        let here = running?.kind == kind ? running : nil
        Screen(title: "Focus") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(subjects) { c in
                        Button { withAnimation(.snappy) { kind = c; label = "" } } label: {
                            Label(c.title, systemImage: c.icon).font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).frame(minHeight: 44)
                                .background(Capsule().fill(kind == c ? c.color : Theme.card))
                                .foregroundStyle(kind == c ? Theme.ink : Theme.ivory)
                        }.buttonStyle(.plain)
                    }
                }
            }
            .scrollClipDisabled()

            Dial(minutes: mins, goal: goal, timer: here, color: kind.color, room: store.room(kind, on: now))
                .frame(maxWidth: 300).frame(maxWidth: .infinity).padding(.vertical, 12)

            if here != nil {
                PrimaryButton(title: "Stop and save", icon: "stop.fill", fill: Theme.ivory, ink: Theme.ink) { stop() }
                Label("Games and social apps stay locked until you stop.", systemImage: "lock.fill").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            } else {
                PrimaryButton(title: running == nil ? "Start" : "Switch to \(kind.title)", icon: "play.fill", fill: kind.color, ink: Theme.ink) {
                    withAnimation(.snappy) { store.startTimer(kind, label: label.trimmingCharacters(in: .whitespaces)) }
                }
                NoteField(placeholder: kind == .language ? "Which language? (optional)" : "What are you working on? (optional)", text: $label, fill: Theme.card)
                let recents = store.recentLabels(kind)
                if !recents.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(recents, id: \.self) { r in Button { label = r } label: { Chip(text: r, selected: label == r) }.buttonStyle(.plain) }
                        }
                    }.scrollClipDisabled()
                }
            }

            SectionTitle(text: "Forgot the timer?")
            HStack(spacing: 8) {
                ForEach([15, 30, 60], id: \.self) { m in
                    Button { withAnimation(.snappy) { _ = store.addSession(kind, label: label.trimmingCharacters(in: .whitespaces), minutes: m) }; stopTick += 1 } label: {
                        Text("+\(fmtMin(m))").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                            .background(Capsule().fill(Theme.card)).foregroundStyle(kind.color)
                    }.buttonStyle(.plain)
                }
                Button { fixing = TimeTarget(kind: kind, day: now) } label: {
                    Label("Fix", systemImage: "slider.horizontal.3").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 46)
                        .background(Capsule().fill(Theme.raised)).foregroundStyle(Theme.ivory)
                }.buttonStyle(.plain)
            }
            Text("Fix sets the exact time, up or down, and today's goal.").font(.footnote).foregroundStyle(.secondary)

            SectionTitle(text: "This week")
            week(now)

            let list = Array(store.data.sessions.filter { $0.kind == kind }.sorted { $0.date > $1.date }.prefix(20))
            if !list.isEmpty {
                SectionTitle(text: "Sessions")
                VStack(spacing: 0) { ForEach(list) { row($0) } }
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
            }
        }
        .sensoryFeedback(.success, trigger: stopTick)
        .sheet(item: $fixing) { TimeSheet(target: $0) }
    }

    func stop() {
        guard let t = store.data.timer else { return }
        var ran = 0
        withAnimation(.snappy) { ran = store.stopTimer() }
        stopTick += 1
        // A very long run is usually a forgotten timer, so let them check it.
        if ran >= 180 { fixing = TimeTarget(kind: t.kind, day: t.start) }
    }

    func week(_ now: Date) -> some View {
        let days = Day.weekDays(now)
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text(fmtMin(days.reduce(0) { $0 + store.minutes(kind, on: $1) })).font(.display(28))
                Chart {
                    ForEach(days, id: \.self) { d in
                        BarMark(x: .value("Day", String(Day.name(Day.weekday(d)).prefix(3))), y: .value("Minutes", store.minutes(kind, on: d)), width: .ratio(0.55))
                            .foregroundStyle(Day.cal.isDate(d, inSameDayAs: now) ? kind.color : kind.color.opacity(0.4))
                            .cornerRadius(6)
                    }
                    if store.goal(kind, on: now) > 0 {
                        RuleMark(y: .value("Goal", store.goal(kind, on: now)))
                            .foregroundStyle(Theme.ivory.opacity(0.35)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                            .annotation(position: .top, alignment: .trailing) { Text("Today's goal").font(.caption2).foregroundStyle(.secondary) }
                    }
                }
                .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
                .chartYAxis { AxisMarks(position: .leading, values: hourTicks(max(store.goal(kind, on: now), days.map { store.minutes(kind, on: $0) }.max() ?? 0))) { v in
                    AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                    AxisValueLabel { if let m = v.as(Int.self) { Text(fmtMin(m)) } }
                } }
                .frame(height: 150)
            }
        }
    }

    func row(_ s: Session) -> some View {
        HStack(spacing: 12) {
            Button { fixing = TimeTarget(kind: s.kind, day: s.date) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.label.isEmpty ? s.kind.title : s.label).font(.body.weight(.medium)).foregroundStyle(Theme.ivory)
                        Text(s.date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute())).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(fmtMin(s.minutes)).font(.body.weight(.semibold).monospacedDigit()).foregroundStyle(s.kind.color)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { withAnimation(.snappy) { store.deleteSession(s.id) } } label: {
                Image(systemName: "trash").font(.subheadline).foregroundStyle(.secondary).frame(width: 44, height: 44)
            }.buttonStyle(.plain).accessibilityLabel("Delete session")
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
    }
}

/// Round time steps for a chart axis.
func hourTicks(_ top: Int) -> [Int] {
    let step = top <= 90 ? 30 : top <= 240 ? 60 : top <= 480 ? 120 : 240
    return Array(stride(from: 0, through: max(step, top + step - 1), by: step))
}

/// Sixty ticks, like a watch bezel. They light up toward the day's goal.
struct Dial: View {
    let minutes: Int
    let goal: Int
    let timer: RunningTimer?
    let color: Color
    let room: Int

    var body: some View {
        TimelineView(.periodic(from: .now, by: timer == nil ? 60 : 1)) { ctx in
            let live = timer.map { min(max(0, Int(ctx.date.timeIntervalSince($0.start))), room * 60) } ?? 0
            let seconds = minutes * 60 + live
            let value = goal > 0 ? min(1, Double(seconds) / Double(goal * 60)) : min(1, Double(seconds) / Double(Store.maxDaily * 60))
            let lit = seconds == 0 ? 0 : max(1, Int(value * 60))
            ZStack {
                ForEach(0..<60, id: \.self) { i in
                    Capsule().fill(i < lit ? color : Color.white.opacity(0.14))
                        .frame(width: i % 5 == 0 ? 5 : 3, height: i % 5 == 0 ? 22 : 15)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .rotationEffect(.degrees(Double(i) * 6))
                }
                .animation(.easeOut(duration: 0.4), value: lit)
                VStack(spacing: 6) {
                    if timer != nil {
                        Text(clock(live)).font(.display(live >= 3600 ? 46 : 60, .medium).monospacedDigit()).foregroundStyle(Theme.ivory)
                        Text(room * 60 <= live ? "8 hour limit reached" : goal > 0 ? "\(fmtMin(seconds / 60)) of \(fmtMin(goal)) today" : "\(fmtMin(seconds / 60)) today")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text(fmtMin(minutes)).font(.display(54, .medium)).foregroundStyle(Theme.ivory).contentTransition(.numericText())
                        Text(goal > 0 ? (minutes >= goal ? "Goal of \(fmtMin(goal)) reached" : "of \(fmtMin(goal)) today") : "No goal today")
                            .font(.subheadline).foregroundStyle(minutes >= goal && goal > 0 ? color : .secondary)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6).padding(40)
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement(children: .combine)
        }
    }

    func clock(_ s: Int) -> String {
        s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
