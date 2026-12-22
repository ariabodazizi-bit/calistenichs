import SwiftUI
import PhotosUI

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var solver: Solver
    @AppStorage("area") private var area = Area.physics
    @State private var adding: AddSource?
    @State private var picked: PhotosPickerItem?
    @State private var showPhotos = false
    @State private var camera = false
    @State private var shot: UIImage?
    @State private var quiz = false
    @State private var settings = false
    @State private var opened: UUID?
    @State private var photoError = false

    var body: some View {
        let due = store.due()
        let doubt = store.problems.filter { !$0.quizzable && solver.working[$0.id] == nil }
        NavigationStack {
            Page {
                Picker("Section", selection: $area) { ForEach(Area.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                if due.isEmpty {
                    Card {
                        Text(store.problems.isEmpty ? "Start with one mistake" : "No quiz today").font(.display(26)).foregroundStyle(Theme.ivory)
                        Text(emptyText).foregroundStyle(.secondary)
                    }
                } else {
                    Card(fill: Theme.wine) {
                        Text(due.count == 1 ? "1 problem to try again" : "\(due.count) problems to try again").font(.display(26)).foregroundStyle(Theme.ivory)
                        Text(topics(due)).foregroundStyle(Theme.ivory.opacity(0.8))
                        BigButton(title: "Start quiz", fill: Theme.ivory, ink: Theme.ink) { quiz = true }.padding(.top, 4)
                    }
                }

                WeeklyCard()

                SectionTitle("Got one wrong?")
                BigButton(title: "Take a photo", icon: "camera.fill") {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true } else { showPhotos = true }
                }
                HStack(spacing: 10) {
                    BigButton(title: "From photos", icon: "photo", fill: Theme.raised) { showPhotos = true }
                    BigButton(title: "Type it", icon: "keyboard", fill: Theme.raised) { adding = .typed }
                }
                Text("One problem per photo works best. Hold the phone flat, in good light.").font(.footnote).foregroundStyle(.secondary)

                if !solver.working.isEmpty {
                    SectionTitle("Solving now")
                    ForEach(store.problems.filter { solver.working[$0.id] != nil }) { p in
                        NavigationLink(value: p.id) { ProblemRow(p: p) }.buttonStyle(.plain)
                    }
                }
                if !doubt.isEmpty {
                    SectionTitle("Needs you")
                    ForEach(doubt) { p in NavigationLink(value: p.id) { ProblemRow(p: p) }.buttonStyle(.plain) }
                }
            }
            .navigationTitle(store.area.title)
            .toolbar { ToolbarItem(placement: .primaryAction) { Button("Settings", systemImage: "gearshape") { settings = true } } }
            .navigationDestination(for: UUID.self) { ProblemView(id: $0) }
            .navigationDestination(item: $opened) { ProblemView(id: $0) }
        }
        .photosPicker(isPresented: $showPhotos, selection: $picked, matching: .images)
        .onChange(of: picked) { _, p in
            guard let p else { return }
            picked = nil
            Task {
                if let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d), let j = i.forReading() { adding = .photo(j) } else { photoError = true }
            }
        }
        .alert("Couldn't open that photo", isPresented: $photoError) { Button("OK") {} } message: { Text("Try another one, or take a new photo.") }
        .fullScreenCover(isPresented: $camera, onDismiss: {
            // The next screen can only open once the camera is gone.
            if let j = shot?.forReading() { adding = .photo(j) }
            shot = nil
        }) { CameraPicker { shot = $0; camera = false }.ignoresSafeArea() }
        .sheet(item: $adding) { s in AddView(source: s) { opened = $0 } }
        .sheet(isPresented: $settings) { SettingsView() }
        .fullScreenCover(isPresented: $quiz) { QuizView(ids: due.map(\.id)) }
    }

    private var emptyText: String {
        if store.problems.isEmpty { return "Take a photo of a problem you got wrong. You get the solution now, and a quiz tomorrow." }
        guard let next = store.problems.filter({ !$0.mastered && $0.quizzable }).map(\.due).min() else { return "Add a problem you got wrong and it comes back tomorrow." }
        return "The next one comes " + (Calendar.current.isDateInTomorrow(next) ? "tomorrow." : "on \(next.formatted(.dateTime.weekday(.wide).day().month(.wide))).")
    }
    private func topics(_ ps: [Problem]) -> String {
        var seen: [String] = []
        for p in ps where !seen.contains(p.topic) { seen.append(p.topic) }
        return seen.prefix(3).map(Topics.show).joined(separator: ", ") + (seen.count > 3 ? " and more" : "")
    }
}

struct ProblemRow: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var solver: Solver
    let p: Problem
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: Topics.icon(p.topic)).font(.headline).foregroundStyle(Theme.rose)
                .frame(width: 40, height: 40).background(Circle().fill(Theme.rose.opacity(0.13))).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).lineLimit(2).foregroundStyle(Theme.ivory)
                Text(status).font(.footnote).foregroundStyle(color)
            }
            Spacer(minLength: 0)
            if solver.working[p.id] != nil { ProgressView() }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.card))
        .contentShape(Rectangle())
    }
    private var status: String {
        if let w = solver.working[p.id] { return w }
        if p.solution == nil && p.book.isEmpty { return solver.errors[p.id] != nil ? "Solving failed. Tap to try again" : "Not solved yet" }
        if !p.quizzable { return "The answer isn't sure. Tap to fix" }
        if p.mastered { return "Learned" }
        let n = Calendar.current.dateComponents([.day], from: Store.day(Date()), to: Store.day(p.due)).day ?? 0
        return n <= 0 ? "Ready to try again" : n == 1 ? "Quiz tomorrow" : "Quiz in \(n) days"
    }
    private var color: Color {
        if solver.working[p.id] != nil { return .secondary }
        if !p.quizzable { return Theme.warn }
        return p.mastered ? Theme.good : .secondary
    }
}
