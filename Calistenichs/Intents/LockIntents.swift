import AppIntents
import SwiftData

struct CheckLockIntent: AppIntent {
    static var title: LocalizedStringResource = "Spor kilidi aktif mi"
    static var description = IntentDescription("Dünkü hedefler bitmediyse ve bugünküler videoyla yapılmadıysa 'true' (kilitli) döner.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let status = GoalEngine.currentStatus(ModelContext(AppData.container))
        return .result(value: status.isLocked)
    }
}

struct CalistenichsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckLockIntent(),
                    phrases: ["\(.applicationName) kilit durumu"],
                    shortTitle: "Spor kilidi aktif mi",
                    systemImageName: "lock")
    }
}
