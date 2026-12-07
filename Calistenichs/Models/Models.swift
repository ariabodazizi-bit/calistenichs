import Foundation
import SwiftData

enum MeasureUnit: String, CaseIterable, Identifiable, Codable {
    case reps, seconds
    var id: String { rawValue }
    var label: String { self == .reps ? "Tekrar" : "Süre (sn)" }
    var short: String { self == .reps ? "tekrar" : "sn" }
}

enum CounterType: String, CaseIterable, Identifiable, Codable {
    case none, pullUp, chinUp, pushUp, squat, crunch, legRaise, plank, russianTwist, calfRaise
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Otomatik sayma yok (sayıyı sen girersin)"
        case .pullUp: return "Barfiks (avuç öne)"
        case .chinUp: return "Chin-up (avuç sana dönük)"
        case .pushUp: return "Şınav"
        case .squat: return "Squat"
        case .crunch: return "Mekik / Crunch"
        case .legRaise: return "Leg raise"
        case .plank: return "Plank (süre)"
        case .russianTwist: return "Russian twist"
        case .calfRaise: return "Calf raise"
        }
    }
    /// Zorunlu günlük minimum (kilit için)
    var minimumGoal: Int {
        switch self { case .pushUp: return 30; case .pullUp: return 10; default: return 1 }
    }
    var isMandatory: Bool { minimumGoal > 1 }
    var defaultUnit: MeasureUnit { self == .plank ? .seconds : .reps }
    var cameraTip: String {
        switch self {
        case .pullUp, .chinUp: return "Kamerayı önüne ya da arkana koy. Ellerin ve tüm üst vücudun görünsün."
        case .pushUp: return "Kamerayı yere, önüne ya da yanına koy. Omuzların ve ellerin görünsün."
        case .squat, .calfRaise: return "Tüm vücudun ayaklar dahil görünsün."
        case .crunch, .legRaise, .plank: return "Kamerayı yanına koy, tüm vücudun görünsün."
        case .russianTwist: return "Kamerayı önüne koy, ellerin ve kalçan görünsün."
        case .none: return "Hareketi kaydet, sonra yaptığın sayıyı gir."
        }
    }
}

@Model
final class Exercise {
    var id: UUID = UUID()
    var name: String = ""
    var unitRaw: String = "reps"
    var counterRaw: String = "none"
    var dailyGoal: Int = 10
    var isActive: Bool = true
    var weekdaysRaw: String = "1234567"
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \LogEntry.exercise) var entries: [LogEntry]? = []

    init(name: String, counter: CounterType, goal: Int, active: Bool = true, order: Int = 0) {
        self.name = name
        self.counterRaw = counter.rawValue
        self.unitRaw = counter.defaultUnit.rawValue
        self.dailyGoal = goal
        self.isActive = active
        self.sortOrder = order
    }

    var unit: MeasureUnit {
        get { MeasureUnit(rawValue: unitRaw) ?? .reps }
        set { unitRaw = newValue.rawValue }
    }
    var counter: CounterType {
        get { CounterType(rawValue: counterRaw) ?? .none }
        set { counterRaw = newValue.rawValue }
    }
    /// Calendar weekday numbers, 1 = Pazar ... 7 = Cumartesi
    var weekdays: Set<Int> {
        get { Set(weekdaysRaw.compactMap { Int(String($0)) }) }
        set { weekdaysRaw = newValue.sorted().map(String.init).joined() }
    }
    var effectiveGoal: Int { max(dailyGoal, counter.minimumGoal) }
    func isScheduled(on day: Date) -> Bool {
        if counter.isMandatory { return true }
        return weekdays.contains(Calendar.current.component(.weekday, from: day))
    }
}

@Model
final class LogEntry {
    var id: UUID = UUID()
    var day: Date = Date()
    var amount: Int = 0
    var verified: Bool = false
    var videoFileName: String?
    var createdAt: Date = Date()
    var exercise: Exercise?

    init(exercise: Exercise, day: Date, amount: Int, verified: Bool, videoFileName: String? = nil) {
        self.exercise = exercise
        self.day = Calendar.current.startOfDay(for: day)
        self.amount = amount
        self.verified = verified
        self.videoFileName = videoFileName
    }
}

enum Seed {
    static func defaults() -> [Exercise] {
        [
            Exercise(name: "Barfiks", counter: .pullUp, goal: 10, active: true, order: 0),
            Exercise(name: "Şınav", counter: .pushUp, goal: 30, active: true, order: 1),
            Exercise(name: "Chin-up", counter: .chinUp, goal: 5, active: false, order: 2),
            Exercise(name: "Mekik", counter: .crunch, goal: 20, active: false, order: 3),
            Exercise(name: "Leg raise", counter: .legRaise, goal: 15, active: false, order: 4),
            Exercise(name: "Plank", counter: .plank, goal: 60, active: false, order: 5),
            Exercise(name: "Russian twist", counter: .russianTwist, goal: 30, active: false, order: 6),
            Exercise(name: "Squat", counter: .squat, goal: 30, active: false, order: 7),
            Exercise(name: "Calf raise", counter: .calfRaise, goal: 30, active: false, order: 8),
        ]
    }
}
