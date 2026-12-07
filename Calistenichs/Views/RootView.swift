import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var phase
    @Query private var exercises: [Exercise]

    var body: some View {
        TabView {
            TodayView().tabItem { Label("Bugün", systemImage: "figure.strengthtraining.functional") }
            HistoryView().tabItem { Label("Geçmiş", systemImage: "calendar") }
            ExercisesView().tabItem { Label("Hareketler", systemImage: "list.bullet") }
            SettingsView().tabItem { Label("Ayarlar", systemImage: "gear") }
        }
        .task {
            if exercises.isEmpty && !UserDefaults.standard.bool(forKey: "seeded") {
                Seed.defaults().forEach { ctx.insert($0) }
                try? ctx.save()
                UserDefaults.standard.set(true, forKey: "seeded")
            }
            for c in [CounterType.pullUp, .pushUp] where !exercises.contains(where: { $0.counter == c }) {
                if let e = Seed.defaults().first(where: { $0.counter == c }) { ctx.insert(e) }
            }
            try? ctx.save()
            Reminders.requestPermission()
            refresh()
        }
        .onChange(of: phase) { _, p in if p == .active { refresh() } }
    }

    private func refresh() {
        VideoStore.cleanup(ctx)
        Reminders.reschedule(todayComplete: GoalEngine.currentStatus(ctx).todayComplete)
    }
}

/// Kilit durumunu hesaplamak için ortak yardımcı
struct LockReader<Content: View>: View {
    @Query private var exercises: [Exercise]
    @Query private var entries: [LogEntry]
    @AppStorage("requireVideo") private var requireVideo = true
    let content: (LockStatus) -> Content
    init(@ViewBuilder content: @escaping (LockStatus) -> Content) { self.content = content }
    var body: some View { content(GoalEngine.lockStatus(exercises, entries: entries, requireVideo: requireVideo)) }
}

func formatAmount(_ v: Int, _ unit: MeasureUnit) -> String {
    unit == .seconds ? (v >= 60 ? "\(v / 60) dk \(v % 60) sn" : "\(v) sn") : "\(v)"
}
