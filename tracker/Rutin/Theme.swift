import SwiftUI

enum Theme {
    static let ink = Color(hex: 0x0A0607)
    static let card = Color(hex: 0x181012)
    static let raised = Color(hex: 0x261A1D)
    static let wine = Color(hex: 0x8C1230)
    static let crimson = Color(hex: 0xB3193D)
    static let rose = Color(hex: 0xFF7A90)
    static let ivory = Color(hex: 0xF7EEE8)
}

extension Font {
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .serif) }
}

struct Backdrop: View {
    var body: some View {
        ZStack {
            Theme.ink
            RadialGradient(colors: [Theme.wine.opacity(0.5), Theme.wine.opacity(0.12), .clear], center: UnitPoint(x: 0.85, y: -0.08), startRadius: 10, endRadius: 460)
        }.ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Theme.card))
    }
}

struct Screen<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var accessory: AnyView? = nil
    @ViewBuilder var content: Content
    var body: some View {
        ZStack {
            Backdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.display(36)).foregroundStyle(Theme.ivory)
                            if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if let accessory { accessory }
                    }
                    .padding(.top, 10).padding(.bottom, 4)
                    content
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.display(20)).foregroundStyle(Theme.ivory).padding(.top, 12) }
}

struct Chip: View {
    let text: String
    var selected = false
    var body: some View {
        Text(text).font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(selected ? Theme.crimson : Theme.raised))
            .foregroundStyle(Theme.ivory)
    }
}

struct SubjectIcon: View {
    let category: Category
    var size: CGFloat = 40
    var body: some View {
        Image(systemName: category.icon)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(category.color)
            .frame(width: size, height: size)
            .background(Circle().fill(category.color.opacity(0.14)))
    }
}

/// Subject icon with the task's progress around it.
struct ProgressIcon: View {
    let category: Category
    let value: Double
    var body: some View {
        ZStack {
            Circle().stroke(category.color.opacity(0.18), lineWidth: 3.5)
            Circle().trim(from: 0, to: min(1, value))
                .stroke(category.color, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: value >= 1 ? "checkmark" : category.icon)
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(category.color)
                .contentTransition(.symbolEffect(.replace))
        }
        .frame(width: 44, height: 44)
        .animation(.snappy, value: value)
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var fill: Color = Theme.crimson
    var ink: Color = Theme.ivory
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Capsule().fill(fill)).foregroundStyle(ink)
        }.buttonStyle(.plain)
    }
}

/// The day's score: ten bars that fill up.
struct TenBars: View {
    let value: Double // 0...1
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<10, id: \.self) { i in
                let f = min(1, max(0, value * 10 - Double(i)))
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.raised)
                        Capsule().fill(LinearGradient(colors: [Theme.crimson, Theme.rose], startPoint: .bottom, endPoint: .top))
                            .frame(width: g.size.width).mask(alignment: .bottom) { Rectangle().frame(height: g.size.height * f) }
                    }
                }
                .animation(.spring(duration: 0.5).delay(Double(i) * 0.03), value: value)
            }
        }
        .frame(height: 46)
        .accessibilityHidden(true)
    }
}

struct RatingPicker: View {
    @Binding var value: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value.map(String.init) ?? "–").font(.display(38)).foregroundStyle(Theme.ivory).contentTransition(.numericText())
                Text("/10").font(.display(20, .regular)).foregroundStyle(.secondary)
                Spacer()
                Text(word).font(.subheadline).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(1...10, id: \.self) { n in
                    Button { withAnimation(.snappy) { value = (value == n ? nil : n) } } label: {
                        Text("\(n)").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(value == n ? Theme.crimson : Theme.raised))
                            .foregroundStyle(Theme.ivory)
                    }.buttonStyle(.plain)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    var word: String {
        switch value {
        case nil: "Not rated yet"
        case .some(...3): "Rough one"
        case .some(4...5): "Could be better"
        case .some(6...7): "Solid"
        case .some(8...9): "Really good"
        default: "Perfect"
        }
    }
}

func fmtMin(_ m: Int) -> String { m >= 60 ? (m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m") : "\(m)m" }

struct NoteField: View {
    let placeholder: String
    @Binding var text: String
    var fill: Color = Theme.raised
    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(1...5)
            .padding(13)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fill))
    }
}

struct RoundButton: View {
    let icon: String
    var label: String
    var fill: Color = Theme.raised
    var color: Color = Theme.ivory
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.headline).foregroundStyle(color)
                .frame(width: 44, height: 44).background(Circle().fill(fill))
        }.buttonStyle(.plain).accessibilityLabel(label)
    }
}
