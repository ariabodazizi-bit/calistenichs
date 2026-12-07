import SwiftUI
import SwiftData
import AVKit

struct HistoryView: View {
    @Query(sort: \Exercise.sortOrder) private var exercises: [Exercise]
    @Query(sort: \LogEntry.createdAt, order: .reverse) private var entries: [LogEntry]
    @AppStorage("requireVideo") private var requireVideo = true

    var body: some View {
        let cal = Calendar.current
        let start = exercises.map(\.createdAt).min().map { cal.startOfDay(for: $0) } ?? cal.startOfDay(for: Date())
        let days = (0..<60).compactMap { cal.date(byAdding: .day, value: -$0, to: cal.startOfDay(for: Date())) }.filter { $0 >= start }
        NavigationStack {
            List(days, id: \.self) { day in
                let sched = GoalEngine.scheduled(exercises, on: day)
                let ok = GoalEngine.isDayComplete(exercises, entries: entries, day: day, requireVideo: requireVideo)
                NavigationLink {
                    DayDetailView(day: day, exercises: sched, entries: entries.filter { cal.isDate($0.day, inSameDayAs: day) }, requireVideo: requireVideo)
                } label: {
                    HStack {
                        Text(day, format: .dateTime.day().month(.wide).weekday(.abbreviated))
                        Spacer()
                        if sched.isEmpty { Text("dinlenme").foregroundStyle(.secondary) }
                        else { Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(ok ? Color.green : Color.red) }
                    }
                }
            }
            .navigationTitle("Geçmiş")
        }
    }
}

struct DayDetailView: View {
    let day: Date
    let exercises: [Exercise]
    let entries: [LogEntry]
    let requireVideo: Bool
    var body: some View {
        List {
            Section("Hedefler") {
                ForEach(exercises) { ex in
                    let p = GoalEngine.progress(ex, entries: entries, on: day)
                    HStack {
                        Text(ex.name)
                        Spacer()
                        Text("\(formatAmount(p.counted(requireVideo), ex.unit)) / \(formatAmount(ex.effectiveGoal, ex.unit))")
                        Image(systemName: p.isComplete(requireVideo) ? "checkmark" : "xmark").foregroundStyle(p.isComplete(requireVideo) ? Color.green : Color.red)
                    }
                }
            }
            Section("Kayıtlar") { ForEach(entries) { EntryRow(entry: $0) } }
        }
        .navigationTitle(day.formatted(date: .abbreviated, time: .omitted))
    }
}

struct VideoPlayerSheet: View {
    let url: URL
    @State private var player: AVPlayer?
    var body: some View {
        VideoPlayer(player: player)
            .onAppear { player = AVPlayer(url: url); player?.play() }
            .onDisappear { player?.pause() }
            .ignoresSafeArea()
    }
}
