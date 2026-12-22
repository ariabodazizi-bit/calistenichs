import SwiftUI

@main
struct PhysicsApp: App {
    @AppStorage("area") private var area = Area.physics
    @StateObject private var solver = Solver.shared
    init() { Store.shared.moveElectricity(to: .electronics) }
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(Store.of(area)).environmentObject(solver)
                .tint(Theme.rose).preferredColorScheme(.dark)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var phase
    @AppStorage("gemini.key") private var key = ""
    @AppStorage("skippedKey") private var skipped = false
    @State private var tab = 0
    @State private var demo: String?

    var body: some View {
        Group {
            if let demo { DemoScreen(name: demo) }
            else if key.isEmpty && !skipped { KeyView(first: true) { skipped = true } }
            else {
                TabView(selection: $tab) {
                    Tab("Today", systemImage: "camera.fill", value: 0) { HomeView() }
                    Tab("Mistakes", systemImage: "tray.full.fill", value: 1) { ListView() }
                    Tab("Ten", systemImage: "bubble.left.fill", value: 3) { ChatView() }
                    Tab("Formulas", systemImage: "function", value: 4) { FormulasView() }
                    Tab("Weak spots", systemImage: "chart.bar.fill", value: 2) { TopicsView() }
                }.id(store.area)
            }
        }
        .alert("Couldn't open your problems", isPresented: .constant(store.loadProblem != nil)) {
            Button("OK") { store.loadProblem = nil }
        } message: { Text(store.loadProblem ?? "") }
        .onChange(of: phase) { _, p in if p == .active { store.objectWillChange.send() } } // a new day may have started
        .onAppear {
            #if targetEnvironment(simulator)
            let d = UserDefaults.standard
            if d.bool(forKey: "selftest") { Task { print(await SelfTest.run()); fflush(stdout); exit(0) }; return }
            if d.bool(forKey: "demo") {
                d.removeObject(forKey: "area"); SelfTest.fillDemo(.shared); skipped = true
                switch d.string(forKey: "screen") ?? "" {
                case "list": tab = 1
                case "topics": tab = 2
                case "home": tab = 0
                case "electronics": d.set("electronics", forKey: "area"); SelfTest.fillElectronics(); tab = 4
                case "chat": tab = 3
                case "formulas": tab = 4
                case let s: demo = s
                }
            }
            print("APPEARED"); fflush(stdout)
            #endif
        }
    }
}

/// Opens one inner screen for the CI screenshots.
struct DemoScreen: View {
    let name: String
    @EnvironmentObject var store: Store
    var body: some View {
        #if targetEnvironment(simulator)
        switch name {
        case "check": NavigationStack { CheckView(photo: nil, item: SelfTest.demoRead, more: []) { _ in } }
        case "phone": NavigationStack { CheckView(photo: nil, item: .init(text: SelfTest.demoRead.text), more: [], gemini: .failed("photo: 180 KB\ngemini-3.5-flash-lite: no answer in time, 40 of 240 KB sent after 24 s (25 s)")) { _ in } }
        case "good": NavigationStack { ProblemView(id: store.problems[0].id) }
        case "warn": NavigationStack { ProblemView(id: store.problems[1].id) }
        case "subjects": NavigationStack { SubjectsView(sheet: true) }
        case "weekly": WeeklyView(demo: ("F = ma", true))
        case "quiz": QuizView(ids: store.due().map(\.id), demoTyped: "4.9 m/s²")
        default: KeyView(first: true) {}
        }
        #endif
    }
}

/// Switches between Physics and Electronics on every main page.
struct AreaMenu: ToolbarContent {
    @AppStorage("area") private var area = Area.physics
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Section", selection: $area) { ForEach(Area.allCases) { Label($0.title, systemImage: $0.icon).tag($0) } }
            } label: { Label(area.title, systemImage: area.icon).labelStyle(.titleAndIcon).font(.subheadline.weight(.semibold)) }
        }
    }
}
