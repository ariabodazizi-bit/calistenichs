import SwiftUI
import SwiftData

struct TodayView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \Exercise.sortOrder) private var exercises: [Exercise]
    @Query(sort: \LogEntry.createdAt, order: .reverse) private var entries: [LogEntry]
    @AppStorage("requireVideo") private var requireVideo = true
    @State private var cameraFor: Exercise?
    @State private var manualFor: Exercise?

    var body: some View {
        let today = Date()
        let status = GoalEngine.lockStatus(exercises, entries: entries, requireVideo: requireVideo)
        let todays = GoalEngine.scheduled(exercises, on: today)
        let todayEntries = entries.filter { Calendar.current.isDateInToday($0.day) }
        NavigationStack {
            List {
                Section { LockBanner(status: status) }
                Section("Bugünkü hedefler") {
                    if todays.isEmpty { Text("Bugün için aktif hareket yok. 'Hareketler' sekmesinden ekle.").foregroundStyle(.secondary) }
                    ForEach(todays) { ex in
                        let p = GoalEngine.progress(ex, entries: entries, on: today)
                        ExerciseRow(progress: p, requireVideo: requireVideo,
                                    onCamera: { cameraFor = ex }, onManual: { manualFor = ex })
                    }
                }
                if !todayEntries.isEmpty {
                    Section("Bugünkü kayıtlar") {
                        ForEach(todayEntries) { e in EntryRow(entry: e) }
                            .onDelete { idx in idx.map { todayEntries[$0] }.forEach(delete) }
                    }
                }
            }
            .navigationTitle("Bugün")
            .fullScreenCover(item: $cameraFor) { WorkoutCameraView(exercise: $0) }
            .sheet(item: $manualFor) { ManualEntrySheet(exercise: $0) }
        }
    }

    private func delete(_ e: LogEntry) {
        if let n = e.videoFileName { try? FileManager.default.removeItem(at: VideoStore.url(n)) }
        ctx.delete(e)
        try? ctx.save()
    }
}

struct LockBanner: View {
    let status: LockStatus
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: status.isLocked ? "lock.fill" : "lock.open.fill")
                .font(.title).foregroundStyle(status.isLocked ? Color.red : Color.green)
            VStack(alignment: .leading, spacing: 4) {
                if status.isLocked {
                    Text(status.isTest ? "TEST KİLİDİ (3 dk)" : "TikTok, Instagram, YouTube KİLİTLİ").bold()
                    Text("Dünkü hedefi kaçırdın. Bugünkü hedeflerin hepsini videoyla tamamlayınca açılır.").font(.caption)
                } else if status.todayComplete {
                    Text("Bugün tamam! 💪").bold()
                } else {
                    Text("Uygulamalar açık").bold()
                    Text("Gece 12'ye kadar bugünkü hedefleri bitirmezsen kilitlenir.").font(.caption)
                }
            }
        }
    }
}

struct ExerciseRow: View {
    let progress: ExerciseProgress
    let requireVideo: Bool
    let onCamera: () -> Void
    let onManual: () -> Void
    var body: some View {
        let ex = progress.exercise
        let done = progress.counted(requireVideo)
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(ex.name).font(.headline)
                    if progress.isComplete(requireVideo) { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
                }
                ProgressView(value: min(Double(done), Double(ex.effectiveGoal)), total: Double(max(ex.effectiveGoal, 1)))
                Text("\(formatAmount(done, ex.unit)) / \(formatAmount(ex.effectiveGoal, ex.unit))"
                     + (requireVideo && progress.total > progress.verified ? "  (videosuz: \(progress.total - progress.verified))" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onManual) { Image(systemName: "plus.circle") }.buttonStyle(.borderless).font(.title2)
            Button(action: onCamera) { Image(systemName: "video.circle.fill") }.buttonStyle(.borderless).font(.largeTitle)
        }
    }
}

struct EntryRow: View {
    let entry: LogEntry
    @State private var play = false
    var body: some View {
        HStack {
            Image(systemName: entry.verified ? "video.fill" : "hand.raised").foregroundStyle(entry.verified ? Color.green : Color.orange)
            Text(entry.exercise?.name ?? "?")
            Spacer()
            Text(formatAmount(entry.amount, entry.exercise?.unit ?? .reps)).bold()
            Text(entry.createdAt, style: .time).font(.caption).foregroundStyle(.secondary)
            if entry.videoFileName != nil {
                Button { play = true } label: { Image(systemName: "play.circle") }.buttonStyle(.borderless)
            }
        }
        .sheet(isPresented: $play) {
            if let n = entry.videoFileName { VideoPlayerSheet(url: VideoStore.url(n)) }
        }
    }
}

struct ManualEntrySheet: View {
    let exercise: Exercise
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @AppStorage("requireVideo") private var requireVideo = true
    @State private var amount = 10
    var body: some View {
        NavigationStack {
            Form {
                Stepper("\(formatAmount(amount, exercise.unit))", value: $amount, in: 1...1000, step: exercise.unit == .seconds ? 5 : 1)
                if requireVideo {
                    Text("Videosuz kayıt hedefe sayılmaz ve kilidi açmaz. Sadece not olarak tutulur.").font(.caption).foregroundStyle(.orange)
                }
            }
            .navigationTitle("\(exercise.name) (elle)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        ctx.insert(LogEntry(exercise: exercise, day: Date(), amount: amount, verified: false))
                        try? ctx.save()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
