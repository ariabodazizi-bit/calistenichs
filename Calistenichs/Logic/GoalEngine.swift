import Foundation
import SwiftData
import UserNotifications

struct ExerciseProgress: Identifiable {
    let exercise: Exercise
    let total: Int
    let verified: Int
    var id: UUID { exercise.id }
    func counted(_ requireVideo: Bool) -> Int { requireVideo ? verified : total }
    func isComplete(_ requireVideo: Bool) -> Bool { counted(requireVideo) >= exercise.effectiveGoal }
}

struct LockStatus {
    let isLocked: Bool
    let yesterdayComplete: Bool
    let todayComplete: Bool
    var isTest = false
}

enum GoalEngine {
    static var cal: Calendar { Calendar.current }

    static func scheduled(_ all: [Exercise], on day: Date) -> [Exercise] {
        let d = cal.startOfDay(for: day)
        return all.filter { ($0.isActive || $0.counter.isMandatory) && $0.isScheduled(on: d) && cal.startOfDay(for: $0.createdAt) <= d }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    static func progress(_ ex: Exercise, entries: [LogEntry], on day: Date) -> ExerciseProgress {
        let mine = entries.filter { $0.exercise?.id == ex.id && cal.isDate($0.day, inSameDayAs: day) }
        return ExerciseProgress(exercise: ex,
                                total: mine.reduce(0) { $0 + $1.amount },
                                verified: mine.filter(\.verified).reduce(0) { $0 + $1.amount })
    }

    static func isDayComplete(_ all: [Exercise], entries: [LogEntry], day: Date, requireVideo: Bool) -> Bool {
        scheduled(all, on: day).allSatisfy { progress($0, entries: entries, on: day).isComplete(requireVideo) }
    }

    /// Dün hedefler bitmediyse, bugünküler (videolu) bitene kadar kilitli.
    static func lockStatus(_ all: [Exercise], entries: [LogEntry], now: Date = Date(), requireVideo: Bool) -> LockStatus {
        let yesterday = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        let y = isDayComplete(all, entries: entries, day: yesterday, requireVideo: requireVideo)
        let t = isDayComplete(all, entries: entries, day: now, requireVideo: true)
        let real = !y && !t
        let test = (AppSettings.testLockUntil ?? .distantPast) > now
        return LockStatus(isLocked: real || test, yesterdayComplete: y, todayComplete: t, isTest: test && !real)
    }

    @MainActor static func currentStatus(_ ctx: ModelContext) -> LockStatus {
        let ex = (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? []
        let en = (try? ctx.fetch(FetchDescriptor<LogEntry>())) ?? []
        return lockStatus(ex, entries: en, requireVideo: AppSettings.requireVideo)
    }
}

enum Reminders {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }
    static func reschedule(todayComplete: Bool) {
        let center = UNUserNotificationCenter.current()
        let slots: [(Int, String)] = [(21, "Bugünkü hedeflerin bitmedi. Gece 12'de TikTok, Instagram ve YouTube kilitlenecek!"),
                                      (23, "Son 1 saat! Hedeflerini videoyla tamamla.")]
        var ids: [String] = []
        for d in 0..<7 { for s in slots { ids.append("r-\(d)-\(s.0)") } }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for d in 0..<7 {
            if d == 0 && todayComplete { continue }
            for s in slots {
                guard let day = cal.date(byAdding: .day, value: d, to: today),
                      let date = cal.date(bySettingHour: s.0, minute: 0, second: 0, of: day), date > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Kalistenik"
                content.body = s.1
                content.sound = .default
                let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                center.add(UNNotificationRequest(identifier: "r-\(d)-\(s.0)", content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }
    }
}

enum VideoStore {
    static var dir: URL {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Videolar")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func url(_ name: String) -> URL { dir.appendingPathComponent(name) }
    static func newURL() -> URL { url(UUID().uuidString + ".mp4") }

    @MainActor static func cleanup(_ ctx: ModelContext) {
        let limit = Calendar.current.date(byAdding: .day, value: -AppSettings.keepVideoDays, to: Date())!
        let entries = (try? ctx.fetch(FetchDescriptor<LogEntry>())) ?? []
        for e in entries where e.createdAt < limit {
            if let n = e.videoFileName { try? FileManager.default.removeItem(at: url(n)); e.videoFileName = nil }
        }
        try? ctx.save()
    }
}
