import Vision
import CoreVideo

typealias Joint = VNHumanBodyPoseObservation.JointName

struct HandPose { var wrist: CGPoint?; var indexMCP: CGPoint?; var littleMCP: CGPoint? }

struct PoseFrame {
    var body: [Joint: CGPoint] = [:]   // normalize, y yukarı
    var hands: [HandPose] = []
}

final class PoseAnalyzer {
    private let bodyRequest = VNDetectHumanBodyPoseRequest()
    private let handRequest: VNDetectHumanHandPoseRequest = {
        let r = VNDetectHumanHandPoseRequest(); r.maximumHandCount = 2; return r
    }()

    func analyze(_ pb: CVPixelBuffer, wantHands: Bool) -> PoseFrame {
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, orientation: .up, options: [:])
        var reqs: [VNRequest] = [bodyRequest]
        if wantHands { reqs.append(handRequest) }
        try? handler.perform(reqs)
        var f = PoseFrame()
        if let obs = bodyRequest.results?.first, let pts = try? obs.recognizedPoints(.all) {
            for (k, p) in pts where p.confidence > 0.3 { f.body[k] = p.location }
        }
        if wantHands, let hs = handRequest.results {
            for h in hs {
                guard let pts = try? h.recognizedPoints(.all) else { continue }
                func g(_ n: VNHumanHandPoseObservation.JointName) -> CGPoint? {
                    guard let p = pts[n], p.confidence > 0.3 else { return nil }
                    return p.location
                }
                f.hands.append(HandPose(wrist: g(.wrist), indexMCP: g(.indexMCP), littleMCP: g(.littleMCP)))
            }
        }
        return f
    }
}
