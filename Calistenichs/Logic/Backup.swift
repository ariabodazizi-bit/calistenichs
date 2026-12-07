import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct BackupData: Codable {
    struct Ex: Codable { var id: UUID; var name: String; var unit: String; var counter: String; var goal: Int; var active: Bool; var weekdays: String; var order: Int; var createdAt: Date }
    struct En: Codable { var exerciseID: UUID; var day: Date; var amount: Int; var verified: Bool; var createdAt: Date }
    var version = 1
    var exercises: [Ex]
    var entries: [En]
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

enum Backup {
    static func export(_ ctx: ModelContext) -> Data {
        let ex = (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? []
        let en = (try? ctx.fetch(FetchDescriptor<LogEntry>())) ?? []
        let b = BackupData(
            exercises: ex.map { .init(id: $0.id, name: $0.name, unit: $0.unitRaw, counter: $0.counterRaw, goal: $0.dailyGoal, active: $0.isActive, weekdays: $0.weekdaysRaw, order: $0.sortOrder, createdAt: $0.createdAt) },
            entries: en.compactMap { e in e.exercise.map { .init(exerciseID: $0.id, day: e.day, amount: e.amount, verified: e.verified, createdAt: e.createdAt) } })
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = .prettyPrinted
        return (try? enc.encode(b)) ?? Data()
    }

    static func restore(_ data: Data, into ctx: ModelContext) throws {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let b = try dec.decode(BackupData.self, from: data)
        try ctx.delete(model: LogEntry.self)
        try ctx.delete(model: Exercise.self)
        var map: [UUID: Exercise] = [:]
        for x in b.exercises {
            let e = Exercise(name: x.name, counter: CounterType(rawValue: x.counter) ?? .none, goal: x.goal, active: x.active, order: x.order)
            e.id = x.id; e.unitRaw = x.unit; e.weekdaysRaw = x.weekdays; e.createdAt = x.createdAt
            ctx.insert(e); map[x.id] = e
        }
        for y in b.entries {
            guard let ex = map[y.exerciseID] else { continue }
            let l = LogEntry(exercise: ex, day: y.day, amount: y.amount, verified: y.verified)
            l.createdAt = y.createdAt
            ctx.insert(l)
        }
        try ctx.save()
    }
}
