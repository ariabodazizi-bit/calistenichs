import SwiftUI

enum AddSource: Identifiable {
    case photo(Data), typed
    var id: String { if case .photo(let d) = self { "photo\(d.count)" } else { "typed" } }
}

/// The phone reads the text at once and Gemini follows with the formulas and the figure. Then it shows what was read so mistakes can be fixed before solving.
struct AddView: View {
    let source: AddSource
    var saved: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Trainer.Read.Item] = []
    @State private var chosen: Trainer.Read.Item?
    @State private var error: String?
    @State private var reading = true
    @State private var began = Date()
    @State private var details = ""
    /// The phone's own text is on screen, and Gemini's follows.
    @State private var fromPhone = false
    @State private var better: Trainer.Read.Item?
    @State private var work: Task<Void, Never>?

    private var photo: Data? { if case .photo(let d) = source { d } else { nil } }

    var body: some View {
        NavigationStack {
            Group {
                if let chosen {
                    CheckView(photo: photo, item: chosen, more: items.count > 1 ? items : [], gemini: fromPhone ? (reading ? .reading : items.count > 1 ? .several(items.count) : better.map { .done($0) } ?? .failed((error ?? "") + "\n" + details)) : .none, back: { self.chosen = nil }) { saved($0); dismiss() }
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
                            BigButton(title: "Try again") { read() }
                            BigButton(title: "Type it instead", fill: Theme.raised) { chosen = .init(text: "") }
                            if !details.isEmpty {
                                SectionTitle("What happened")
                                Text(details).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        } else {
                            SectionTitle("Which one did you get wrong?")
                            ForEach(items) { i in
                                Button { fromPhone = false; chosen = i } label: {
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
        .onAppear { if photo == nil { chosen = .init(text: "") } else if items.isEmpty, work == nil { read() } }
        .onDisappear { work?.cancel() }
    }

    private func read() {
        guard let photo else { return }
        reading = true; error = nil; details = ""; began = Date()
        work?.cancel()
        Task {
            let t = await PhoneReader.text(photo)
            if t.count > 20, reading, chosen == nil { fromPhone = true; chosen = .init(text: t) }
        }
        // Not tied to the screen, so iOS can't stop it while the camera is closing.
        work = Task {
            let awake = Awake()
            defer { awake.end() }
            do {
                let found = try await Trainer.read(UIImage(data: photo)?.forReading(max: 1400, quality: 0.5) ?? photo)
                if Task.isCancelled { return }
                items = found
                if fromPhone, items.count == 1 { better = items[0] }
                if items.isEmpty { error = "Gemini found no \(Area.now.rawValue) problem in the photo. Take it closer, with the whole problem in it." }
                if items.count == 1, chosen == nil { chosen = items[0] }
            } catch {
                if Task.isCancelled { return }
                self.error = error.localizedDescription
                details = (error as? AIError)?.details ?? "\(error)"
            }
            reading = false
        }
    }
}

struct CheckView: View {
    let photo: Data?
    let item: Trainer.Read.Item
    let more: [Trainer.Read.Item]
    enum GeminiReading: Equatable { case none, reading, done(Trainer.Read.Item), several(Int), failed(String) }
    var gemini: GeminiReading = .none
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
            switch gemini {
            case .none: EmptyView()
            case .reading:
                Card {
                    HStack(spacing: 12) { ProgressView(); Text("Gemini is adding the formulas and the figure") }
                    Text("Your phone read this text by itself. You can fix it now and save without waiting.").font(.footnote).foregroundStyle(.secondary)
                }
            case .done(let g):
                if text != g.text || diagram != g.diagram ?? "" {
                    BigButton(title: "Use Gemini's reading instead", icon: "text.viewfinder", fill: Theme.raised) { use(g) }
                }
            case .several(let n):
                Notice(icon: "square.stack", color: Theme.rose, title: "There are \(n) problems in the photo", text: "Pick the one you got wrong.")
                BigButton(title: "Pick a problem", action: back)
            case .failed(let why):
                Notice(icon: "iphone", color: Theme.warn, title: "Read by your phone only", text: "Check fractions, powers and formulas, and describe the figure.")
                DisclosureGroup("Why Gemini didn't read it") { Text(why).font(.footnote.monospaced()).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }
            if let u = unclear, !u.isEmpty {
                Notice(icon: "eye.trianglebadge.exclamationmark", color: Theme.warn, title: "Hard to read", text: u.joined(separator: "\n"))
            }
            if let photo, let i = UIImage(data: photo) { ZoomPhoto(image: i) }
            SectionTitle("Problem")
            Field(placeholder: "Write the whole problem, with all numbers and units", text: $text, lines: 4...30)
            if !(item.diagram ?? "").isEmpty || !diagram.isEmpty || photo == nil || gemini != .none {
                SectionTitle("Figure")
                Field(placeholder: "Describe the figure, if there is one", text: $diagram, lines: 2...20)
            }
            SectionTitle("Correct answer from your book")
            Field(placeholder: "Example: 5 m/s", text: $book)
            Text("You can leave this empty, but it's the best way to be sure the solution is right.").font(.footnote).foregroundStyle(.secondary)
            BigButton(title: "Save and solve") { save() }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).padding(.top, 6)
            if !more.isEmpty, gemini == .none { BigButton(title: "Pick another problem", fill: Theme.raised, action: back) }
        }
        .navigationTitle(photo == nil && item.text.isEmpty ? "New problem" : "Is this right?").navigationBarTitleDisplayMode(.inline)
        .onAppear { if !loaded { text = item.text; diagram = item.diagram ?? ""; loaded = true } }
        .onChange(of: gemini) { _, g in if case .done(let g) = g, text == item.text, diagram.isEmpty { use(g) } } // never over the user's own changes
    }

    private var unclear: [String]? { if case .done(let g) = gemini, text == g.text { g.unclear } else { item.unclear } }
    private func use(_ g: Trainer.Read.Item) { text = g.text; diagram = g.diagram ?? "" }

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
