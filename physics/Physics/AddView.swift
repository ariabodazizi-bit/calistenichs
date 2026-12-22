import SwiftUI

enum AddSource: Identifiable {
    case photo(Data), typed
    var id: String { if case .photo(let d) = self { "photo\(d.count)" } else { "typed" } }
}

/// Reads the photo, then shows what was read so mistakes can be fixed before solving.
struct AddView: View {
    let source: AddSource
    var saved: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Trainer.Read.Item] = []
    @State private var chosen: Trainer.Read.Item?
    @State private var error: String?
    @State private var reading = true
    @State private var began = Date()

    private var photo: Data? { if case .photo(let d) = source { d } else { nil } }

    var body: some View {
        NavigationStack {
            Group {
                if let chosen {
                    CheckView(photo: photo, item: chosen, more: items.count > 1 ? items : [], back: { self.chosen = nil }) { saved($0); dismiss() }
                } else {
                    Page {
                        if let photo, let i = UIImage(data: photo) {
                            Image(uiImage: i).resizable().scaledToFit().frame(maxHeight: 300).frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).accessibilityLabel("Your photo")
                        }
                        if reading {
                            HStack(spacing: 12) { ProgressView(); Text("Reading the problem").foregroundStyle(.secondary); Text(began, style: .timer).monospacedDigit().foregroundStyle(.secondary) }.frame(maxWidth: .infinity).padding(.top, 10)
                            BigButton(title: "Type it instead", fill: Theme.raised) { chosen = .init(text: "") }
                        } else if let error {
                            Notice(icon: "exclamationmark.triangle.fill", color: Theme.warn, title: "Couldn't read it", text: error)
                            BigButton(title: "Try again") { Task { await read() } }
                            BigButton(title: "Type it instead", fill: Theme.raised) { chosen = .init(text: "") }
                        } else {
                            SectionTitle("Which one did you get wrong?")
                            ForEach(items) { i in
                                Button { chosen = i } label: {
                                    Card {
                                        if let n = i.number, !n.isEmpty { Text("Problem \(n)").font(.headline).foregroundStyle(Theme.rose) }
                                        Text(i.text).lineLimit(4).foregroundStyle(Theme.ivory).multilineTextAlignment(.leading)
                                    }
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    .navigationTitle("New problem").navigationBarTitleDisplayMode(.inline)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .interactiveDismissDisabled()
        .task { if photo == nil { chosen = .init(text: "") } else if items.isEmpty { await read() } }
    }

    private func read() async {
        guard let photo else { return }
        reading = true; error = nil; began = Date()
        let awake = Awake()
        defer { reading = false; awake.end() }
        do {
            items = try await Trainer.read(UIImage(data: photo)?.forReading(max: 1600, quality: 0.7) ?? photo)
            if items.isEmpty { error = "No complete physics problem found. Take the photo closer and make sure the whole problem is in it." }
            if items.count == 1, chosen == nil { chosen = items[0] }
        } catch { self.error = error.localizedDescription }
    }
}

struct CheckView: View {
    let photo: Data?
    let item: Trainer.Read.Item
    let more: [Trainer.Read.Item]
    var back: () -> Void = {}
    var saved: (UUID) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var solver: Solver
    @State private var text = ""
    @State private var diagram = ""
    @State private var book = ""
    @State private var loaded = false

    var body: some View {
        Page {
            if photo != nil || !item.text.isEmpty {
                Text("Compare every number with your page. A misread number gives a wrong answer.").foregroundStyle(.secondary)
            }
            if let u = item.unclear, !u.isEmpty {
                Notice(icon: "eye.trianglebadge.exclamationmark", color: Theme.warn, title: "Hard to read", text: u.joined(separator: "\n"))
            }
            if let photo, let i = UIImage(data: photo) { ZoomPhoto(image: i) }
            SectionTitle("Problem")
            Field(placeholder: "Write the whole problem, with all numbers and units", text: $text, lines: 4...30)
            if !(item.diagram ?? "").isEmpty || photo == nil {
                SectionTitle("Figure")
                Field(placeholder: "Describe the figure, if there is one", text: $diagram, lines: 2...20)
            }
            SectionTitle("Correct answer from your book")
            Field(placeholder: "Example: 5 m/s", text: $book)
            Text("You can leave this empty, but it's the best way to be sure the solution is right.").font(.footnote).foregroundStyle(.secondary)
            BigButton(title: "Save and solve") { save() }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).padding(.top, 6)
            if !more.isEmpty { BigButton(title: "Pick another problem", fill: Theme.raised, action: back) }
        }
        .navigationTitle(photo == nil && item.text.isEmpty ? "New problem" : "Is this right?").navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { text = item.text; diagram = item.diagram ?? ""; loaded = true } }
    }

    private func save() {
        let p = Problem(text: text, diagram: diagram, photo: photo.flatMap(store.savePhoto), book: book.trimmingCharacters(in: .whitespacesAndNewlines),
                        due: Store.day(Date(), plus: Store.gaps[0]))
        store.add(p)
        if store.problems.count == 1 { Store.askForReminders() }
        solver.solve(p.id, store: store)
        saved(p.id)
    }
}

/// Tap to see the photo full screen and zoom in.
struct ZoomPhoto: View {
    let image: UIImage
    @State private var open = false
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    var body: some View {
        Button { zoom = 1; open = true } label: {
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240).frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain).accessibilityLabel("Your photo. Tap to make it bigger")
        .fullScreenCover(isPresented: $open) {
            GeometryReader { g in
                let z = max(1, min(6, zoom * pinch))
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image).resizable().scaledToFit().frame(width: g.size.width * z)
                        .frame(minHeight: g.size.height)
                }
                .gesture(MagnifyGesture().updating($pinch) { v, s, _ in s = v.magnification }.onEnded { zoom = max(1, min(6, zoom * $0.magnification)) })
                .onTapGesture(count: 2) { zoom = zoom > 1 ? 1 : 2.5 }
            }
            .background(Color.black.ignoresSafeArea())
            .overlay(alignment: .topTrailing) {
                Button("Close", systemImage: "xmark") { open = false }.labelStyle(.iconOnly).font(.headline)
                    .frame(width: 44, height: 44).glassEffect(.regular, in: .circle).padding()
            }
        }
    }
}
