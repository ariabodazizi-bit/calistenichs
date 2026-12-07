import SwiftUI
import SwiftData

@main
struct CalistenichsApp: App {
    var body: some Scene {
        WindowGroup { RootView() }
            .modelContainer(AppData.container)
    }
}

enum AppData {
    @MainActor static let container: ModelContainer = {
        do { return try ModelContainer(for: Exercise.self, LogEntry.self) }
        catch { fatalError("Veritabanı açılamadı: \(error)") }
    }()
}

enum AppSettings {
    static var requireVideo: Bool { UserDefaults.standard.object(forKey: "requireVideo") as? Bool ?? true }
    static var strictGrip: Bool { UserDefaults.standard.object(forKey: "strictGrip") as? Bool ?? true }
    static var keepVideoDays: Int { UserDefaults.standard.object(forKey: "keepVideoDays") as? Int ?? 7 }
}
