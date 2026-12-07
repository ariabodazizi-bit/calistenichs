import Foundation
import CoreGraphics
import Vision

enum GripVerdict { case ok, wrong, unknown }

/// Vücut noktalarından tekrar sayar. Sadece video kuyruğunda kullanılır.
final class RepEngine {
    let type: CounterType
    var needsHands: Bool { type == .pullUp || type == .chinUp }
    private(set) var reps = 0
    private(set) var activeSeconds: Double = 0
    private(set) var feedback = ""
    private(set) var pronated = 0
    private(set) var supinated = 0
    private var recent: [Bool] = []
    private var smoothed: Double?
    private var scaleS: Double?
    private var minV = Double.greatestFiniteMagnitude
    private var maxV = -Double.greatestFiniteMagnitude
    private var reachedFar = false
    private var lastSide = 0
    /// Bir tekrarın sayılması için gereken minimum hareket açıklığı (tam formun %70'i)
    static let minROM = 0.7
    private var cycleMin = Double.greatestFiniteMagnitude
    private var cycleMax = -Double.greatestFiniteMagnitude
    private var romRefMax: Double = 0
    private var lastTime: Double?
    private var size = CGSize(width: 1, height: 1)

    init(type: CounterType) { self.type = type }

    // MARK: - Tutuş
    var grip: GripVerdict {
        guard needsHands else { return .ok }
        let good = type == .pullUp ? pronated : supinated
        let bad = type == .pullUp ? supinated : pronated
        if good + bad < 4 { return .unknown }
        return good >= bad * 2 ? .ok : .wrong
    }
    var liveGripText: String {
        guard needsHands else { return "" }
        guard recent.count >= 3 else { return "Tutuş: elleri görmeye çalışıyorum…" }
        let share = Double(recent.filter { $0 }.count) / Double(recent.count)
        if share > 0.6 { return type == .pullUp ? "Tutuş: Barfiks ✅" : "Tutuş: BARFİKS ❌ (chin-up olmalı)" }
        if share < 0.4 { return type == .chinUp ? "Tutuş: Chin-up ✅" : "Tutuş: CHIN-UP ❌ (avuç öne bakmalı)" }
        return "Tutuş: belirsiz"
    }

    // MARK: - Ana giriş
    func process(_ f: PoseFrame, size: CGSize, time: Double) {
        self.size = size
        let dt = lastTime.map { time - $0 } ?? 0
        lastTime = time
        guard !f.body.isEmpty else { feedback = "Vücudunu göremiyorum"; return }
        let ls = p(f, .leftShoulder), rs = p(f, .rightShoulder)
        let lh = p(f, .leftHip), rh = p(f, .rightHip)
        let sh = mid(ls, rs), hip = mid(lh, rh) ?? p(f, .root)
        let neck = p(f, .neck)
        let torso = (neck ?? sh).flatMap { a in hip.map { dist(a, $0) } }
        let shoulderW = (ls != nil && rs != nil) ? dist(ls!, rs!) : nil

        switch type {
        case .none: break
        case .pullUp, .chinUp: pull(f, ls: ls, rs: rs, shoulderW: shoulderW ?? 80)
        case .pushUp:
            var upper: Double = 0
            if let s = ls, let e = p(f, .leftElbow) { upper = max(upper, dist(s, e)) }
            if let s = rs, let e = p(f, .rightElbow) { upper = max(upper, dist(s, e)) }
            romRefMax = max(romRefMax, upper)
            adaptive(sh?.y, scale: max(shoulderW ?? 0, upper), startHigh: true, minRange: 0.3, missing: "Omuzların görünsün",
                     romRef: romRefMax > 1 ? romRefMax : nil)
        case .squat:
            var thigh: Double = 0
            if let h = lh, let k = p(f, .leftKnee) { thigh = max(thigh, dist(h, k)) }
            if let h = rh, let k = p(f, .rightKnee) { thigh = max(thigh, dist(h, k)) }
            romRefMax = max(romRefMax, thigh)
            adaptive(hip?.y, scale: torso, startHigh: true, minRange: 0.35, missing: "Tüm vücudun görünsün",
                     romRef: romRefMax > 1 ? romRefMax : nil)
        case .calfRaise:
            adaptive((p(f, .nose) ?? neck)?.y, scale: torso, startHigh: false, minRange: 0.06, missing: "Başın ve gövden görünsün")
        case .crunch:
            adaptive(sh.flatMap { s in hip.map { s.y - $0.y } }, scale: sh.flatMap { s in hip.map { dist(s, $0) } },
                     startHigh: false, minRange: 0.2, missing: "Omuz ve kalçan görünsün")
        case .legRaise:
            let ank = mid(p(f, .leftAnkle), p(f, .rightAnkle))
            adaptive(ank.flatMap { a in hip.map { a.y - $0.y } }, scale: ank.flatMap { a in hip.map { dist(a, $0) } },
                     startHigh: false, minRange: 0.3, missing: "Bacakların ve kalçan görünsün")
        case .russianTwist:
            let wr = mid(p(f, .leftWrist), p(f, .rightWrist))
            twist(wr.flatMap { w in hip.map { w.x - $0.x } }, scale: shoulderW ?? torso)
        case .plank:
            let ank = mid(p(f, .leftAnkle), p(f, .rightAnkle)) ?? mid(p(f, .leftKnee), p(f, .rightKnee))
            guard let s = sh, let h = hip, let a = ank else { feedback = "Yandan tüm vücudun görünsün"; return }
            let hipAngle = angle(s, h, a)
            let line = abs(atan2(s.y - a.y, s.x - a.x) * 180 / .pi)
            let tilt = min(line, 180 - line)
            if hipAngle > 150 && tilt < 40 {
                if dt > 0 && dt < 0.5 { activeSeconds += dt }
                feedback = "Plank ✅ devam"
            } else { feedback = tilt >= 40 ? "Plank pozisyonuna geç" : "Kalçanı düz tut" }
        }
    }

    // MARK: - Barfiks / chin-up
    private func pull(_ f: PoseFrame, ls: CGPoint?, rs: CGPoint?, shoulderW: Double) {
        var angles: [Double] = []
        if let s = ls, let e = p(f, .leftElbow), let w = p(f, .leftWrist) { angles.append(angle(s, e, w)) }
        if let s = rs, let e = p(f, .rightElbow), let w = p(f, .rightWrist) { angles.append(angle(s, e, w)) }
        updateGrip(f, midX: mid(ls, rs)?.x ?? p(f, .neck)?.x, shoulderY: mid(ls, rs)?.y)
        guard !angles.isEmpty else { feedback = "Kollarını ve ellerini göremiyorum"; return }
        let elbow = angles.reduce(0, +) / Double(angles.count)
        let wristY = mid(p(f, .leftWrist), p(f, .rightWrist))?.y
        var headHigh = true
        if let wy = wristY {
            if let n = p(f, .nose) { headHigh = n.y >= wy - 0.25 * shoulderW }
            else if let n = p(f, .neck) { headHigh = n.y >= wy - 0.6 * shoulderW }
        }
        _ = headHigh
        cycleMin = min(cycleMin, elbow); cycleMax = max(cycleMax, elbow)
        if elbow < 110 {
            reachedFar = true; feedback = "Yukarı ✅ şimdi kolları aç"
        } else if elbow > 140 {
            if reachedFar {
                reachedFar = false
                let pct = (cycleMax - cycleMin) / 120
                if pct >= Self.minROM { reps += 1; feedback = "Sayıldı ✅ (%\(min(100, Int(pct * 100))))" }
                else { feedback = "Yarım tekrar (%\(Int(pct * 100))) sayılmadı ❌" }
                cycleMin = elbow; cycleMax = elbow
            } else if !feedback.hasPrefix("Sayıldı") && !feedback.hasPrefix("Yarım") { feedback = "Asılı. Çek!" }
        }
    }

    private func updateGrip(_ f: PoseFrame, midX: CGFloat?, shoulderY: CGFloat?) {
        guard let mx = midX else { return }
        for h in f.hands {
            guard let i = h.indexMCP, let l = h.littleMCP else { continue }
            if let w = h.wrist, let sy = shoulderY, w.y * size.height < sy { continue } // el omuzdan aşağıdaysa sayma
            let ix = i.x * size.width, lx = l.x * size.width
            let span = hypot(ix - lx, (i.y - l.y) * size.height)
            guard span > 4 else { continue }
            let di = abs(ix - mx), dl = abs(lx - mx)
            guard abs(di - dl) > 0.35 * span else { continue } // nötr / belirsiz
            let isPronated = di < dl   // barfikste başparmak/işaret parmağı içte
            if isPronated { pronated += 1 } else { supinated += 1 }
            recent.append(isPronated)
            if recent.count > 20 { recent.removeFirst() }
        }
    }

    // MARK: - Uyarlanır sayaç
    private func normalized(_ s: Double, _ scale: Double) -> Double {
        scaleS = scaleS.map { $0 * 0.9 + scale * 0.1 } ?? scale
        let v = s / max(scaleS!, 1)
        smoothed = smoothed.map { $0 * 0.3 + v * 0.7 } ?? v
        let x = smoothed!
        minV = min(minV, x); maxV = max(maxV, x)
        minV += (x - minV) * 0.002; maxV -= (maxV - x) * 0.002
        return x
    }

    private func adaptive(_ signal: CGFloat?, scale: Double?, startHigh: Bool, minRange: Double, missing: String, romRef: Double? = nil) {
        guard let s = signal, let sc = scale, sc > 1 else { feedback = missing; return }
        cycleMin = min(cycleMin, Double(s)); cycleMax = max(cycleMax, Double(s))
        let x = normalized(Double(s), sc)
        let range = maxV - minV
        guard range >= minRange else { feedback = "Hazır, başla"; return }
        let pos = (x - minV) / range
        let start = startHigh ? pos : 1 - pos
        if start < 0.38 { reachedFar = true; feedback = "İyi, geri dön" }
        else if start > 0.62 {
            if reachedFar {
                reachedFar = false
                if let ref = romRef {
                    let pct = (cycleMax - cycleMin) / ref
                    if pct >= Self.minROM { reps += 1; feedback = "Sayıldı ✅ (%\(min(100, Int(pct * 100))))" }
                    else { feedback = "Yarım tekrar (%\(Int(pct * 100))) sayılmadı ❌" }
                } else { reps += 1; feedback = "Devam" }
                cycleMin = Double(s); cycleMax = Double(s)
            } else if romRef == nil { feedback = "Devam" }
        }
    }

    private func twist(_ signal: CGFloat?, scale: Double?) {
        guard let s = signal, let sc = scale, sc > 1 else { feedback = "Ellerin ve kalçan görünsün"; return }
        let x = normalized(Double(s), sc)
        let range = maxV - minV
        guard range >= 0.4 else { feedback = "Hazır, başla"; return }
        let pos = (x - minV) / range
        let side = pos > 0.7 ? 1 : (pos < 0.3 ? -1 : 0)
        if side != 0 && side != lastSide { reps += 1; lastSide = side; feedback = side > 0 ? "Sağ ✅" : "Sol ✅" }
    }

    // MARK: - Yardımcılar
    private func p(_ f: PoseFrame, _ j: Joint) -> CGPoint? {
        f.body[j].map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
    }
    private func mid(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        switch (a, b) {
        case let (a?, b?): return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        case let (a?, nil): return a
        case let (nil, b?): return b
        default: return nil
        }
    }
    private func dist(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    private func angle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> Double {
        let v1 = (a.x - b.x, a.y - b.y), v2 = (c.x - b.x, c.y - b.y)
        let m = hypot(v1.0, v1.1) * hypot(v2.0, v2.1)
        guard m > 0 else { return 180 }
        return acos(max(-1, min(1, (v1.0 * v2.0 + v1.1 * v2.1) / m))) * 180 / .pi
    }
}
