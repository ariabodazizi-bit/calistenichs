import AVFoundation
import SwiftUI
import Vision

struct WorkoutResult: Identifiable {
    let id = UUID()
    let reps: Int
    let activeSeconds: Double
    let elapsed: Double
    let grip: GripVerdict
    let videoURL: URL?
}

final class CameraController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    @Published var isRecording = false
    @Published var reps = 0
    @Published var activeSeconds: Double = 0
    @Published var elapsed: Double = 0
    @Published var feedback = ""
    @Published var gripText = ""
    @Published var points: [CGPoint] = []   // 0-1, sol-üst orijin
    @Published var permissionDenied = false
    @Published var usingFront = false

    private let counter: CounterType
    private var engine: RepEngine
    private let analyzer = PoseAnalyzer()
    private let sessionQueue = DispatchQueue(label: "cam.session")
    private let videoQueue = DispatchQueue(label: "cam.video")
    private let output = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var front = false
    // videoQueue üzerinde
    private var recording = false
    private var writer: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var url: URL?
    private var startPTS: CMTime?
    private var frameIndex = 0

    init(counter: CounterType) {
        self.counter = counter
        self.engine = RepEngine(type: counter)
        super.init()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { self.configure() } else { DispatchQueue.main.async { self.permissionDenied = true } }
            }
        default: permissionDenied = true
        }
    }

    func stop() { sessionQueue.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func configure() {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .hd1280x720
            self.setInput()
            if self.session.outputs.isEmpty, self.session.canAddOutput(self.output) {
                self.output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
                self.output.alwaysDiscardsLateVideoFrames = true
                self.output.setSampleBufferDelegate(self, queue: self.videoQueue)
                self.session.addOutput(self.output)
            }
            self.fixConnection()
            self.session.commitConfiguration()
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    private func setInput() {
        if let i = input { session.removeInput(i) }
        guard let d = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: front ? .front : .back),
              let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i) else { return }
        session.addInput(i); input = i
    }

    private func fixConnection() {
        guard let c = output.connection(with: .video) else { return }
        if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front }
    }

    func flip() {
        guard !isRecording else { return }
        sessionQueue.async {
            self.front.toggle()
            let f = self.front
            self.session.beginConfiguration(); self.setInput(); self.fixConnection(); self.session.commitConfiguration()
            DispatchQueue.main.async { self.usingFront = f }
        }
    }

    func startRecording() {
        isRecording = true
        videoQueue.async {
            self.engine = RepEngine(type: self.counter)
            self.url = VideoStore.newURL()
            self.writer = nil; self.writerInput = nil; self.startPTS = nil
            self.recording = true
        }
    }

    func stopRecording(_ done: @escaping (WorkoutResult) -> Void) {
        isRecording = false
        videoQueue.async {
            self.recording = false
            let r = WorkoutResult(reps: self.engine.reps, activeSeconds: self.engine.activeSeconds,
                                  elapsed: self.currentElapsed, grip: self.engine.grip,
                                  videoURL: self.writer == nil ? nil : self.url)
            guard let w = self.writer else { DispatchQueue.main.async { done(r) }; return }
            self.writerInput?.markAsFinished()
            w.finishWriting { DispatchQueue.main.async { done(r) } }
            self.writer = nil; self.writerInput = nil
        }
    }

    private var lastPTS: CMTime = .zero
    private var currentElapsed: Double { startPTS.map { CMTimeGetSeconds(CMTimeSubtract(lastPTS, $0)) } ?? 0 }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        lastPTS = pts
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        if recording { write(sb, width: w, height: h, pts: pts) }
        frameIndex += 1
        let frame = analyzer.analyze(pb, wantHands: engine.needsHands && recording && frameIndex % 3 == 0)
        if recording { engine.process(frame, size: CGSize(width: w, height: h), time: CMTimeGetSeconds(pts)) }
        let pts2 = frame.body.values.map { CGPoint(x: $0.x, y: 1 - $0.y) }
        let reps = engine.reps, secs = engine.activeSeconds, fb = engine.feedback, grip = engine.liveGripText
        let el = recording ? currentElapsed : 0
        let rec = recording
        DispatchQueue.main.async {
            self.points = pts2
            if rec { self.reps = reps; self.activeSeconds = secs; self.feedback = fb; self.gripText = grip; self.elapsed = el }
        }
    }

    private func write(_ sb: CMSampleBuffer, width: Int, height: Int, pts: CMTime) {
        if writer == nil {
            guard let url, let w = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
            let settings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_500_000],
            ]
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            i.expectsMediaDataInRealTime = true
            guard w.canAdd(i) else { return }
            w.add(i)
            guard w.startWriting() else { return }
            w.startSession(atSourceTime: pts)
            writer = w; writerInput = i; startPTS = pts
        }
        if let i = writerInput, i.isReadyForMoreMediaData { i.append(sb) }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        return v
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}
