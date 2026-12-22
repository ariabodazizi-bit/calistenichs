import Foundation

/// The two halves of the app. Each has its own problems, subjects, formulas, quizzes, chat and weak spots.
enum Area: String, CaseIterable, Identifiable {
    case physics, electronics
    var id: String { rawValue }
    var title: String { self == .physics ? "Mechanics" : "Electronics" }
    var icon: String { self == .physics ? "gearshape.2" : "cpu" }

    /// For Gemini.
    var field: String { self == .physics ? "physics" : "electricity, magnetism or electronics" }

    /// What the user is looking at.
    static var selected: Area { UserDefaults.standard.string(forKey: "area").flatMap(Area.init) ?? .physics }
    /// Set around work in the background, which must stay in its own half when the user switches.
    @TaskLocal static var bound: Area?
    static var now: Area { bound ?? selected }
}
