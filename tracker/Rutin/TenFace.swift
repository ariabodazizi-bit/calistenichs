import SwiftUI

/// Ten: a glossy little robot head with a dark visor and glowing eyes.
/// Every frame is computed from the clock, so it never loses its animation state.
struct TenFace: View {
    enum Mood { case idle, thinking, happy }
    var size: CGFloat
    var mood: Mood = .idle
    var still = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: size < 60 ? 1 / 12 : 1 / 40, paused: still || reduceMotion)) { ctx in
            let t = still || reduceMotion ? 1 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
            face(t)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func face(_ t: Double) -> some View {
        let s = size
        let float = s >= 60 ? sin(t * 1.5) * s * 0.025 : 0
        let speed = mood == .thinking ? 2.2 : 0.7
        let mx = Float(0.5 + 0.22 * sin(t * speed)), my = Float(0.5 + 0.18 * cos(t * speed * 0.8))
        return ZStack {
            // glow
            if s >= 60 {
                Circle().fill(Theme.crimson.opacity(mood == .thinking ? 0.55 + 0.2 * sin(t * 5) : 0.4))
                    .frame(width: s * 0.9, height: s * 0.9).blur(radius: s * 0.22)
            }
            // ears
            HStack(spacing: s * 0.74) {
                Capsule().fill(Color(hex: 0x5A0B20)).frame(width: s * 0.1, height: s * 0.28)
                Capsule().fill(Color(hex: 0x5A0B20)).frame(width: s * 0.1, height: s * 0.28)
            }
            // head
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [mx, my], [1, 0.5],
                [0, 1], [0.5, 1], [1, 1],
            ], colors: [
                Color(hex: 0xFF9AA8), Color(hex: 0xE8405F), Color(hex: 0xB3193D),
                Color(hex: 0xD62F52), Color(hex: 0xA3143A), Color(hex: 0x6E0D28),
                Color(hex: 0x7A0F2C), Color(hex: 0x4C081B), Color(hex: 0x2C0510),
            ])
            .frame(width: s * 0.86, height: s * 0.86)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .clear, .clear], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.8, s * 0.014)))
            // shine
            Ellipse().fill(.white.opacity(0.4)).frame(width: s * 0.26, height: s * 0.1).blur(radius: s * 0.03)
                .rotationEffect(.degrees(-28)).offset(x: -s * 0.17, y: -s * 0.31)
            // visor
            RoundedRectangle(cornerRadius: s * 0.2, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x1C0A10), Color(hex: 0x070204)], startPoint: .top, endPoint: .bottom))
                .frame(width: s * 0.66, height: s * 0.42)
                .overlay(eyes(t))
                .offset(y: s * 0.03)
        }
        .frame(width: s, height: s)
        .offset(y: float)
    }

    private func eyes(_ t: Double) -> some View {
        let s = size
        let blinking = !still && mood != .happy && t.truncatingRemainder(dividingBy: 3.9) < 0.13
        // Looks around in slow, small jumps; scans side to side while thinking.
        let beat = floor(t / 2.6)
        let look = mood == .thinking ? sin(t * 3.2) * s * 0.07 : (still ? 0 : sin(beat * 2.4) * s * 0.04)
        let up = mood == .thinking ? -s * 0.03 : 0
        return HStack(spacing: s * 0.13) {
            ForEach(0..<2, id: \.self) { _ in
                if mood == .happy {
                    Smile().stroke(Theme.ivory, style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round)).frame(width: s * 0.14, height: s * 0.08)
                } else {
                    Capsule().fill(Theme.ivory).frame(width: s * 0.1, height: blinking ? max(1.5, s * 0.025) : s * 0.19)
                }
            }
        }
        .shadow(color: Theme.rose, radius: s * 0.05)
        .offset(x: look, y: up)
    }

    private struct Smile: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.maxY), control: CGPoint(x: r.midX, y: r.minY - r.height))
            return p
        }
    }
}
