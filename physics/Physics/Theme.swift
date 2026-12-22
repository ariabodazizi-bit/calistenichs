import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// Same family as 10/10: black, maroon, serif titles.
enum Theme {
    static let ink = Color(hex: 0x0A0607)
    static let card = Color(hex: 0x181012)
    static let raised = Color(hex: 0x261A1D)
    static let wine = Color(hex: 0x8C1230)
    static let crimson = Color(hex: 0xB3193D)
    static let rose = Color(hex: 0xFF7A90)
    static let ivory = Color(hex: 0xF7EEE8)
    static let good = Color(hex: 0x7FD6A4)
    static let warn = Color(hex: 0xF5C16C)
}

extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .serif) }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Theme.ink
            RadialGradient(colors: [Theme.wine.opacity(0.45), Theme.wine.opacity(0.1), .clear], center: UnitPoint(x: 0.85, y: -0.08), startRadius: 10, endRadius: 460)
        }.ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var fill: Color = Theme.card
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(fill))
    }
}

struct SectionTitle: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.display(20)).foregroundStyle(Theme.ivory).padding(.top, 10).accessibilityAddTraits(.isHeader) }
}

struct BigButton: View {
    let title: String
    var icon: String? = nil
    var fill: Color = Theme.crimson
    var ink: Color = Theme.ivory
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.headline).multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(fill)).foregroundStyle(ink).opacity(enabled ? 1 : 0.4)
        }.buttonStyle(.plain)
    }
}

/// A scrolling page on the app background.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Backdrop())
    }
}

struct Field: View {
    let placeholder: String
    @Binding var text: String
    var lines: ClosedRange<Int> = 1...4
    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(lines).padding(13)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
    }
}

struct Notice: View {
    let icon: String, color: Color, title: String
    var text: String? = nil
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(Theme.ivory)
                if let text { Text(text).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(color.opacity(0.13)))
    }
}

/// Keeps the screen on and asks iOS for a little time if the app goes to the background.
@MainActor
final class Awake {
    private static var count = 0
    private var id = UIBackgroundTaskIdentifier.invalid
    init() {
        Self.count += 1
        UIApplication.shared.isIdleTimerDisabled = true
        id = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.release() } }
    }
    private func release() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id); id = .invalid
    }
    func end() {
        Self.count -= 1
        if Self.count == 0 { UIApplication.shared.isIdleTimerDisabled = false }
        release()
    }
}

extension UIImage {
    /// Upright and not too big, ready to send.
    func forReading(max longest: CGFloat = 2200, quality: CGFloat = 0.85) -> Data? {
        let k = min(1, longest / Swift.max(size.width * scale, size.height * scale))
        let s = CGSize(width: size.width * scale * k, height: size.height * scale * k)
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in draw(in: CGRect(origin: .zero, size: s)) }.jpegData(compressionQuality: quality)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var done: (UIImage?) -> Void
    func makeCoordinator() -> C { C(done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let v = UIImagePickerController()
        v.sourceType = .camera; v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: UIImagePickerController, context: Context) {}
    final class C: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ d: @escaping (UIImage?) -> Void) { done = d }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo i: [UIImagePickerController.InfoKey: Any]) { done(i[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}
