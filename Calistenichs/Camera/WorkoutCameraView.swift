import SwiftUI
import SwiftData

struct WorkoutCameraView: View {
    let exercise: Exercise
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var ctx
    @StateObject private var cam: CameraController
    @State private var result: WorkoutResult?

    init(exercise: Exercise) {
        self.exercise = exercise
        _cam = StateObject(wrappedValue: CameraController(counter: exercise.counter))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            ZStack {
                CameraPreview(session: cam.session)
                Canvas { c, size in
                    for p in cam.points {
                        c.fill(Path(ellipseIn: CGRect(x: p.x * size.width - 4, y: p.y * size.height - 4, width: 8, height: 8)), with: .color(.green))
                    }
                }
            }
            .aspectRatio(9.0 / 16.0, contentMode: .fit)

            VStack(spacing: 10) {
                HStack {
                    Button { cam.stop(); dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title) }
                    Spacer()
                    Text(exercise.name).font(.headline)
                    Spacer()
                    Button { cam.flip() } label: { Image(systemName: "arrow.triangle.2.circlepath.camera").font(.title) }
                        .disabled(cam.isRecording)
                }
                if !cam.isRecording { Text(exercise.counter.cameraTip).font(.callout).multilineTextAlignment(.center) }
                if cam.permissionDenied { Text("Kamera izni yok. Ayarlar > Kalistenik > Kamera'yı aç.").foregroundStyle(.red) }
                Spacer()
                if cam.isRecording {
                    Text(bigNumber).font(.system(size: 80, weight: .heavy, design: .rounded))
                    if !cam.gripText.isEmpty { Text(cam.gripText).font(.headline) }
                    Text(cam.feedback).font(.title3)
                    Text("Süre: \(Int(cam.elapsed)) sn").font(.caption)
                }
                Button {
                    if cam.isRecording { cam.stopRecording { result = $0 } } else { cam.startRecording() }
                } label: {
                    Circle().fill(cam.isRecording ? Color.white : Color.red).frame(width: 76, height: 76)
                        .overlay(RoundedRectangle(cornerRadius: cam.isRecording ? 6 : 38).fill(.red).frame(width: cam.isRecording ? 30 : 64, height: cam.isRecording ? 30 : 64))
                }
                .disabled(cam.permissionDenied)
            }
            .foregroundStyle(.white)
            .shadow(radius: 3)
            .padding()
        }
        .onAppear { cam.start() }
        .onDisappear { cam.stop() }
        .sheet(item: $result) { r in
            ResultSheet(exercise: exercise, result: r) { amount in
                if let amount {
                    ctx.insert(LogEntry(exercise: exercise, day: Date(), amount: amount, verified: true,
                                        videoFileName: r.videoURL?.lastPathComponent))
                    try? ctx.save()
                    Reminders.reschedule(todayComplete: GoalEngine.currentStatus(ctx).todayComplete)
                    result = nil
                    cam.stop(); dismiss()
                } else {
                    if let u = r.videoURL { try? FileManager.default.removeItem(at: u) }
                    result = nil
                }
            }
            .interactiveDismissDisabled()
        }
    }

    private var bigNumber: String {
        if exercise.counter == .none { return "●" }
        return exercise.unit == .seconds ? "\(Int(cam.activeSeconds)) sn" : "\(cam.reps)"
    }
}

struct ResultSheet: View {
    let exercise: Exercise
    let result: WorkoutResult
    let finish: (Int?) -> Void
    @AppStorage("strictGrip") private var strictGrip = true
    @State private var manual = 0

    private var autoAmount: Int {
        if exercise.counter == .none { return exercise.unit == .seconds ? Int(result.elapsed) : manual }
        return exercise.unit == .seconds ? Int(result.activeSeconds) : result.reps
    }
    private var gripProblem: String? {
        guard strictGrip, exercise.counter == .pullUp || exercise.counter == .chinUp else { return nil }
        switch result.grip {
        case .ok: return nil
        case .wrong: return exercise.counter == .pullUp
            ? "Bu bir CHIN-UP! Barfikste avuç içlerin öne bakmalı. Kayıt sayılmadı."
            : "Bu bir BARFİKS! Chin-up'ta avuç içlerin sana dönük olmalı. Kayıt sayılmadı."
        case .unknown: return "Ellerini yeterince net göremedim, tutuşu doğrulayamadım. Kamerayı biraz yaklaştırıp tekrar dene."
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let u = result.videoURL {
                    VideoPlayerSheet(url: u).frame(height: 260).listRowInsets(EdgeInsets())
                }
                if let g = gripProblem {
                    Text(g).foregroundStyle(.red).bold()
                } else if exercise.counter == .none && exercise.unit == .reps {
                    Stepper("Yaptığın sayı: \(manual)", value: $manual, in: 0...1000)
                } else {
                    Text("Sonuç: \(formatAmount(autoAmount, exercise.unit))").font(.title2).bold()
                }
                if result.videoURL == nil { Text("Video kaydedilemedi.").foregroundStyle(.orange) }
            }
            .navigationTitle(exercise.name)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Sil") { finish(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { finish(autoAmount) }
                        .disabled(gripProblem != nil || autoAmount <= 0 || result.videoURL == nil)
                }
            }
        }
    }
}
