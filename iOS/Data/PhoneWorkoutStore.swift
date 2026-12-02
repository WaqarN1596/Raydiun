import Foundation
import CryptoKit
import Observation

// The journal is the source of truth. A command is one atomic file replacement, even when
// it contains several domain events; failed writes never change the published read model.
private struct PhoneWorkoutCommand: Codable {
    let id: UUID
    let sessionId: UUID
    let changes: [PhoneWorkoutChange]
    var metadata: PhoneWorkoutMetadata?
}

private struct PhoneWorkoutMetadata: Codable {
    var routineID: UUID?
    var plannedSetCount: Int?
    var notes: String?
}

private enum PhoneWorkoutChange: Codable {
    case domain(WorkoutEvent)
    case title(String)
    case exerciseName(UUID, String)
    case restEnd(Date?)
    case undoSet(UUID)
    case ended(Date)
}

struct PhoneWorkoutExercise: Identifiable {
    var performance: ExercisePerformance
    var name: String
    var sets: [SetRecord] = []
    var id: UUID { performance.id }
}

struct PhoneWorkoutSummary: Identifiable {
    var session: WorkoutSession
    var title: String
    var exercises: [PhoneWorkoutExercise] = []
    var restEnd: Date?
    var notes: String?
    var plannedSetCount: Int?
    var id: UUID { session.id }
    var confirmedSets: [SetRecord] { exercises.flatMap(\.sets).filter(\.confirmed) }
}

struct PhoneHistoryImport: Decodable {
    let version: Int
    let workouts: [Workout]

    struct Workout: Decodable, Identifiable {
        let id: UUID
        let title: String
        let startedAt: Date
        let endedAt: Date
        let exercises: [Exercise]
    }

    struct Exercise: Decodable {
        let name: String
        let sets: [Set]
    }

    struct Set: Decodable {
        let reps: Int
        let weight: WorkoutWeight?
    }

    static func read(_ url: URL, defaultCSVUnit: WeightUnit? = nil) throws -> Self {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let limit = 2_000_000
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        let bytes = try input.read(upToCount: limit + 1) ?? Data()
        guard bytes.count <= limit else { throw ImportError.invalidFile }
        let file: Self
        if url.pathExtension.lowercased() == "csv" {
            guard let text = String(data: bytes, encoding: .utf8) else { throw ImportError.invalidFile }
            file = try readCSV(text, defaultUnit: defaultCSVUnit)
        } else {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            file = try decoder.decode(Self.self, from: bytes)
        }
        guard file.version == 1, !file.workouts.isEmpty,
              workoutIDsAreUnique(file.workouts),
              file.workouts.allSatisfy({ item in
                  !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      && item.endedAt >= item.startedAt
                      && !item.exercises.isEmpty
                      && item.exercises.allSatisfy { exercise in
                          !exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              && !exercise.sets.isEmpty
                              && exercise.sets.allSatisfy { (1...999).contains($0.reps) }
                      }
              }) else { throw ImportError.invalidFile }
        return file
    }

    private struct CSVSet {
        let key: String
        let title: String
        let start: Date
        let end: Date
        let exercise: String
        let set: Set
    }

    private static func readCSV(_ input: String, defaultUnit: WeightUnit?) throws -> Self {
        let rows = try csvRows(input)
        guard let headings = rows.first else { throw ImportError.invalidFile }
        let keys = headings.map { $0.lowercased().filter { $0.isLetter || $0.isNumber } }
        func column(_ names: String...) -> Int? {
            names.lazy.compactMap { keys.firstIndex(of: $0) }.first
        }
        guard let startColumn = column("starttime", "startedat", "date"),
              let exerciseColumn = column("exercisetitle", "exercisename", "exercise"),
              let repsColumn = column("reps", "repetitions") else { throw ImportError.invalidFile }
        let titleColumn = column("title", "workoutname", "workout")
        let endColumn = column("endtime", "endedat")
        let identityColumn = column("workoutid", "sessionid")
        let kilogramsColumn = column("weightkg")
        let poundsColumn = column("weightlbs", "weightlb")
        let weightColumn = column("weight", "load")
        let unitColumn = column("unit", "weightunit")
        let dateParser = DateFormatter()
        dateParser.locale = Locale(identifier: "en_US_POSIX")
        dateParser.timeZone = .current
        let iso = ISO8601DateFormatter()
        func date(_ value: String) -> Date? {
            if let exact = iso.date(from: value) { return exact }
            for format in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "dd MMM yyyy, HH:mm", "dd MMM yyyy, HH:mm:ss"] {
                dateParser.dateFormat = format
                if let parsed = dateParser.date(from: value) { return parsed }
            }
            return nil
        }
        let entries = try rows.dropFirst().filter { $0.contains { !$0.isEmpty } }.map { row -> CSVSet in
            func value(_ index: Int?) -> String {
                guard let index, row.indices.contains(index) else { return "" }
                return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            guard let start = date(value(startColumn)), let reps = Int(value(repsColumn)), (1...999).contains(reps) else {
                throw ImportError.invalidFile
            }
            let title = value(titleColumn).isEmpty ? "Imported workout" : value(titleColumn)
            let endText = value(endColumn)
            guard endText.isEmpty || date(endText) != nil else { throw ImportError.invalidFile }
            let end = date(endText) ?? start
            let raw = value(kilogramsColumn ?? poundsColumn ?? weightColumn)
            var weight: WorkoutWeight?
            if !raw.isEmpty {
                let unit: WeightUnit?
                if kilogramsColumn != nil { unit = .kg }
                else if poundsColumn != nil { unit = .lb }
                else {
                    switch value(unitColumn).lowercased() {
                    case "kg", "kgs", "kilograms": unit = .kg
                    case "lb", "lbs", "pounds": unit = .lb
                    case "": unit = defaultUnit
                    default: unit = nil
                    }
                }
                guard let unit, let amount = Double(raw), let valid = WorkoutWeight(value: amount, unit: unit) else {
                    throw ImportError.invalidFile
                }
                weight = valid
            }
            let identity = value(identityColumn)
            let key = identity + "|" + iso.string(from: start) + "|" + title
            return CSVSet(key: key, title: title, start: start, end: end,
                          exercise: value(exerciseColumn), set: Set(reps: reps, weight: weight))
        }
        let workouts = Dictionary(grouping: entries, by: \.key).values.compactMap { sets -> Workout? in
            guard let first = sets.first else { return nil }
            let id = stableUUID(first.key)
            var exercises: [Exercise] = []
            for group in exerciseGroups(sets) {
                exercises.append(Exercise(name: group[0].exercise, sets: group.map(\.set)))
            }
            return Workout(id: id, title: first.title, startedAt: first.start,
                           endedAt: sets.map(\.end).max() ?? first.end, exercises: exercises)
        }.sorted { ($0.startedAt, $0.id.uuidString) < ($1.startedAt, $1.id.uuidString) }
        return Self(version: 1, workouts: workouts)
    }

    private static func exerciseGroups(_ sets: [CSVSet]) -> [[CSVSet]] {
        var groups: [[CSVSet]] = []
        for set in sets {
            if let last = groups.last?.last, last.exercise == set.exercise {
                groups[groups.count - 1].append(set)
            } else {
                groups.append([set])
            }
        }
        return groups
    }

    private static func stableUUID(_ key: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data(("raydiun:workout-history-csv:" + key).utf8)).prefix(16))
        bytes[6] = (bytes[6] & 15) | 128
        bytes[8] = (bytes[8] & 63) | 128
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    private static func csvRows(_ content: String) throws -> [[String]] {
        let text = content.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
        let firstLine = text.prefix(while: { $0 != "\n" })
        let delimiter: Character = firstLine.contains(";") && !firstLine.contains(",") ? ";" : ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if character == "\"" {
                if quoted && index + 1 < characters.count && characters[index + 1] == "\"" {
                    field.append(character)
                    index += 1
                } else {
                    quoted.toggle()
                }
            } else if !quoted && (character == delimiter || character == "\n") {
                row.append(field)
                field = ""
                if character == "\n" {
                    rows.append(row)
                    row = []
                }
            } else {
                field.append(character)
            }
            index += 1
        }
        guard !quoted else { throw ImportError.invalidFile }
        row.append(field)
        rows.append(row)
        return rows
    }

    private static func workoutIDsAreUnique(_ entries: [Workout]) -> Bool {
        Swift.Set(entries.map(\.id)).count == entries.count
    }

    enum ImportError: LocalizedError {
        case invalidFile
        var errorDescription: String? { "Choose a supported CSV or version 1 JSON workout history file under 2 MB." }
    }
}

@MainActor
@Observable
final class PhoneWorkoutStore {
    enum StoreError: LocalizedError {
        case unavailable, activeSession, noActiveSession, invalidState, invalidSet, invalidInput

        var errorDescription: String? {
            switch self {
            case .unavailable: "Workout history could not be read. No changes were made."
            case .activeSession: "Finish the current workout before starting another."
            case .noActiveSession: "There is no active workout."
            case .invalidState: "This action is not available in the current workout state."
            case .invalidSet: "That set is no longer available."
            case .invalidInput: "Enter valid reps and a nonnegative weight."
            }
        }
    }

    private let fileURL: URL
    private var journal: [PhoneWorkoutCommand] = []
    private(set) var sessions: [PhoneWorkoutSummary] = []
    private(set) var loadError: String?
    private let deviceId: UUID

    var active: PhoneWorkoutSummary? { sessions.first { $0.session.endedAt == nil } }
    var completed: [PhoneWorkoutSummary] {
        sessions.filter { $0.session.endedAt != nil }.sorted { $0.session.startedAt > $1.session.startedAt }
    }

    init(fileURL: URL = RaydiunStorage.directory.appending(path: "phone-workouts-v1.json")) {
        self.fileURL = fileURL
        deviceId = UUID()
        do {
            let data = try Data(contentsOf: fileURL)
            journal = try JSONDecoder().decode([PhoneWorkoutCommand].self, from: data)
            guard Set(journal.map(\.id)).count == journal.count else { throw StoreError.unavailable }
            sessions = Self.project(journal)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A missing file is a fresh installation; other read/decode failures block writes.
        } catch {
            loadError = error.localizedDescription
        }
    }

    func start(template: WorkoutTemplate?, library: ExerciseLibrary, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        guard active == nil else { throw StoreError.activeSession }
        let id = UUID()
        let session = WorkoutSession(
            id: id, templateId: template?.id, startedAt: now, endedAt: nil,
            timeZoneAtStart: TimeZone.current.identifier, originDeviceId: deviceId,
            status: .trackingSet, planSnapshotVersion: template == nil ? nil : 1
        )
        var changes: [PhoneWorkoutChange] = [
            .domain(event(id, .sessionStarted(session: session), now)),
            .title(template?.name ?? "Manual Workout")
        ]
        let metadata = template.map { PhoneWorkoutMetadata(plannedSetCount: $0.exercises.reduce(0) { $0 + $1.targetSets }) }
        if let template {
            changes += routineExercises(template, library: library, sessionID: id, now: now, offset: 1)
        }
        try commit(commandId, sessionId: id, changes: changes, metadata: metadata)
    }

    func configureEmptyWorkout(with template: WorkoutTemplate, library: ExerciseLibrary,
                               commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard workout.session.templateId == nil, workout.exercises.isEmpty,
              !template.exercises.isEmpty else { throw StoreError.invalidState }
        let changes: [PhoneWorkoutChange] = [.title(template.name)]
        let metadata = PhoneWorkoutMetadata(routineID: template.id,
                                            plannedSetCount: template.exercises.reduce(0) { $0 + $1.targetSets })
        try commit(commandId, sessionId: workout.id, changes: changes +
                   routineExercises(template, library: library, sessionID: workout.id, now: now, offset: 0),
                   metadata: metadata)
    }

    private func routineExercises(_ template: WorkoutTemplate, library: ExerciseLibrary, sessionID: UUID,
                                  now: Date, offset: Int) -> [PhoneWorkoutChange] {
        template.exercises.sorted { $0.position < $1.position }.enumerated().flatMap { index, item -> [PhoneWorkoutChange] in
            let performance = ExercisePerformance(
                id: UUID(), sessionId: sessionID, exerciseId: item.exerciseId, positionObserved: index,
                labelSource: .manual, modelVersion: nil, confidence: nil, startedAt: now, endedAt: nil
            )
            return [
                .domain(event(sessionID, .exerciseRecorded(performance: performance), now, offset: index + offset)),
                .exerciseName(performance.id, library.name(for: item.exerciseId))
            ]
        }
    }

    func addExercise(_ definition: ExerciseDefinition, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        let performance = ExercisePerformance(
            id: UUID(), sessionId: workout.id, exerciseId: definition.id,
            positionObserved: workout.exercises.count, labelSource: .manual,
            modelVersion: nil, confidence: nil, startedAt: now, endedAt: nil
        )
        try commit(commandId, sessionId: workout.id, changes: [
            .domain(event(workout.id, .exerciseRecorded(performance: performance), now)),
            .exerciseName(performance.id, definition.name)
        ])
    }

    func substituteExercise(_ performanceID: UUID, with exercise: ExerciseDefinition,
                            commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard let original = workout.exercises.first(where: { $0.id == performanceID }),
              original.sets.isEmpty else { throw StoreError.invalidState }
        var updated = original.performance
        updated.exerciseId = exercise.id
        updated.labelSource = .manual
        updated.modelVersion = nil
        updated.confidence = nil
        try commit(commandId, sessionId: workout.id, changes: [
            .domain(event(workout.id, .exerciseCorrected(performance: updated), now)),
            .exerciseName(performanceID, exercise.name)
        ])
    }

    func recordSet(performanceId: UUID, reps: Int, weight: WorkoutWeight?, restSeconds: Int? = nil, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard (1...999).contains(reps), restSeconds.map({ (1...3600).contains($0) }) ?? true else {
            throw StoreError.invalidInput
        }
        guard let exercise = workout.exercises.first(where: { $0.id == performanceId }) else { throw StoreError.invalidState }
        let set = SetRecord(
            id: UUID(), performanceId: performanceId, index: (exercise.sets.map(\.index).max() ?? 0) + 1,
            reps: reps, weight: weight, startedAt: now, endedAt: now,
            restStartedAt: restSeconds.map { _ in now }, restSeconds: restSeconds, repsSource: .manual,
            repsConfidence: nil, confirmed: true, userNotes: nil
        )
        try commit(commandId, sessionId: workout.id, changes: [
            .domain(event(workout.id, .setRecorded(set: set), now)),
            .restEnd(restSeconds.map { now.addingTimeInterval(TimeInterval($0)) }),
            .domain(event(workout.id, .sessionStatusChanged(status: restSeconds == nil ? .trackingSet : .resting), now, offset: 1))
        ])
    }

    func editSet(_ setId: UUID, reps: Int, weight: WorkoutWeight?, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        guard reps > 0 && reps <= 999 else { throw StoreError.invalidInput }
        guard let workout = sessions.first(where: { $0.exercises.contains { $0.sets.contains { $0.id == setId } } }),
              let old = workout.exercises.flatMap(\.sets).first(where: { $0.id == setId }) else {
            throw StoreError.invalidSet
        }
        var updated = old
        updated.reps = reps
        updated.weight = weight
        try commit(commandId, sessionId: workout.id, changes: [.domain(event(workout.id, .setCorrected(set: updated), now))])
    }

    func undoSet(_ setId: UUID, commandId: UUID = UUID()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard workout.exercises.flatMap(\.sets).contains(where: { $0.id == setId }) else { throw StoreError.invalidSet }
        try commit(commandId, sessionId: workout.id, changes: [.undoSet(setId)])
    }

    func rest(seconds: Int, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard (1...3600).contains(seconds) else { throw StoreError.invalidInput }
        try commit(commandId, sessionId: workout.id, changes: [
            .restEnd(now.addingTimeInterval(TimeInterval(seconds))),
            .domain(event(workout.id, .sessionStatusChanged(status: .resting), now))
        ])
    }

    func editSetOptions(_ setID: UUID, kind: WorkoutSetKind, repetitionsInReserve: Int?,
                        commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        guard var set = workout.exercises.flatMap(\.sets).first(where: { $0.id == setID }),
              repetitionsInReserve.map({ (0...10).contains($0) }) ?? true else { throw StoreError.invalidInput }
        set.kind = kind
        set.repetitionsInReserve = repetitionsInReserve
        try commit(commandId, sessionId: workout.id,
                   changes: [.domain(event(workout.id, .setCorrected(set: set), now))])
    }

    func adjustRest(by seconds: Int, now: Date = Date()) throws {
        let workout = try workingSession()
        guard let end = workout.restEnd, end > now else { throw StoreError.invalidState }
        let adjusted = min(end.addingTimeInterval(TimeInterval(seconds)), now.addingTimeInterval(3600))
        if adjusted <= now {
            try endRest(now: now)
        } else {
            try commit(UUID(), sessionId: workout.id, changes: [.restEnd(adjusted)])
        }
    }

    func endRest(now: Date = Date()) throws {
        let workout = try workingSession()
        guard workout.restEnd != nil else { return }
        try commit(UUID(), sessionId: workout.id, changes: [
            .restEnd(nil), .domain(event(workout.id, .sessionStatusChanged(status: .trackingSet), now))
        ])
    }

    func lastWeight(for performanceID: UUID) -> WorkoutWeight? {
        guard let exerciseID = active?.exercises.first(where: { $0.id == performanceID })?.performance.exerciseId else {
            return nil
        }
        return sessions
            .flatMap(\.exercises)
            .filter { $0.performance.exerciseId == exerciseID }
            .flatMap(\.sets)
            .filter { $0.confirmed && $0.weight != nil }
            .max { ($0.endedAt ?? $0.startedAt ?? .distantPast) < ($1.endedAt ?? $1.startedAt ?? .distantPast) }?.weight
    }

    func pause(commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        let workout = try workingSession()
        try commit(commandId, sessionId: workout.id, changes: [
            .domain(event(workout.id, .sessionStatusChanged(status: .paused), now))
        ])
    }

    func resume(commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        guard let workout = active else { throw StoreError.noActiveSession }
        guard workout.session.status == .paused else { throw StoreError.invalidState }
        let resting = (workout.restEnd ?? .distantPast) > now
        try commit(commandId, sessionId: workout.id, changes: [
            .domain(event(workout.id, .sessionStatusChanged(status: resting ? .resting : .trackingSet), now))
        ])
    }

    func finish(notes: String? = nil, commandId: UUID = UUID(), now: Date = Date()) throws {
        if journal.contains(where: { $0.id == commandId }) { return }
        guard let workout = active else { throw StoreError.noActiveSession }
        let changes: [PhoneWorkoutChange] = [
            .restEnd(nil), .ended(now),
            .domain(event(workout.id, .sessionStatusChanged(status: .finished), now))
        ]
        let metadata = notes.flatMap { $0.isEmpty ? nil : PhoneWorkoutMetadata(notes: $0) }
        try commit(commandId, sessionId: workout.id, changes: changes, metadata: metadata)
    }

    enum ImportExerciseMatch: Equatable {
        case exercise(UUID)
        case keepImportedName
    }

    @discardableResult
    func importHistory(_ file: PhoneHistoryImport, library: ExerciseLibrary,
                       exerciseMatches: [String: ImportExerciseMatch] = [:]) throws -> Int {
        guard loadError == nil else { throw StoreError.unavailable }
        let existing = Set(sessions.map(\.id))
        let additions = file.workouts.filter { !existing.contains($0.id) }
        guard !additions.isEmpty else { return 0 }
        let catalog = library.exercises ?? []
        var sequence = domainEventCount
        var commands: [PhoneWorkoutCommand] = []
        for item in additions {
            func change(_ payload: WorkoutEvent.Payload, on date: Date) -> PhoneWorkoutChange {
                sequence += 1
                return .domain(WorkoutEvent(sessionId: item.id, deviceId: deviceId,
                                            sequence: UInt64(sequence), recordedAt: date, payload: payload))
            }
            let session = WorkoutSession(id: item.id, templateId: nil, startedAt: item.startedAt,
                                         endedAt: item.endedAt, timeZoneAtStart: "UTC", originDeviceId: deviceId,
                                         status: .finished, planSnapshotVersion: nil)
            var changes: [PhoneWorkoutChange] = [change(.sessionStarted(session: session), on: item.startedAt), .title(item.title)]
            for (index, exercise) in item.exercises.enumerated() {
                let definition: ExerciseDefinition?
                switch exerciseMatches[exercise.name] {
                case let .exercise(id):
                    guard let match = catalog.first(where: { $0.id == id }) else { throw CocoaError(.fileReadCorruptFile) }
                    definition = match
                case .keepImportedName:
                    definition = nil
                case nil:
                    definition = catalog.first { $0.name.localizedCaseInsensitiveCompare(exercise.name) == .orderedSame }
                }
                let performance = ExercisePerformance(id: UUID(), sessionId: item.id, exerciseId: definition?.id,
                                                      positionObserved: index, labelSource: .manual, modelVersion: nil,
                                                      confidence: nil, startedAt: nil, endedAt: nil)
                changes.append(change(.exerciseRecorded(performance: performance), on: item.endedAt))
                changes.append(.exerciseName(performance.id, definition?.name ?? exercise.name))
                for (setIndex, entry) in exercise.sets.enumerated() {
                    let set = SetRecord(id: UUID(), performanceId: performance.id, index: setIndex + 1,
                                        reps: entry.reps, weight: entry.weight, startedAt: nil,
                                        endedAt: nil, restStartedAt: nil, restSeconds: nil,
                                        repsSource: .manual, repsConfidence: nil, confirmed: true, userNotes: nil)
                    changes.append(change(.setRecorded(set: set), on: item.endedAt))
                }
            }
            commands.append(PhoneWorkoutCommand(id: UUID(), sessionId: item.id, changes: changes))
        }
        try persist(journal + commands)
        return commands.count
    }

    private func workingSession() throws -> PhoneWorkoutSummary {
        guard let workout = active else { throw StoreError.noActiveSession }
        guard workout.session.status != .paused else { throw StoreError.invalidState }
        return workout
    }

    private var domainEventCount: Int {
        journal.reduce(0) { count, command in
            count + command.changes.filter { if case .domain = $0 { return true }; return false }.count
        }
    }

    private func event(_ sessionId: UUID, _ payload: WorkoutEvent.Payload, _ now: Date, offset: Int = 0) -> WorkoutEvent {
        WorkoutEvent(sessionId: sessionId, deviceId: deviceId,
                     sequence: UInt64(domainEventCount + offset + 1), recordedAt: now, payload: payload)
    }

    private func commit(_ id: UUID, sessionId: UUID, changes: [PhoneWorkoutChange],
                        metadata: PhoneWorkoutMetadata? = nil) throws {
        guard loadError == nil else { throw StoreError.unavailable }
        if journal.contains(where: { $0.id == id }) { return } // Retried command, including after relaunch.
        try persist(journal + [PhoneWorkoutCommand(id: id, sessionId: sessionId, changes: changes, metadata: metadata)])
    }

    private func persist(_ next: [PhoneWorkoutCommand]) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: fileURL, options: .atomic)
        journal = next
        sessions = Self.project(next)
    }

    private static func project(_ commands: [PhoneWorkoutCommand]) -> [PhoneWorkoutSummary] {
        var result: [PhoneWorkoutSummary] = []
        for command in commands {
            for change in command.changes {
                if case let .domain(event) = change, case let .sessionStarted(session) = event.payload {
                    result.append(PhoneWorkoutSummary(session: session, title: "Manual Workout"))
                    continue
                }
                guard let index = result.firstIndex(where: { $0.id == command.sessionId }) else { continue }
                switch change {
                case let .domain(event):
                    switch event.payload {
                    case let .sessionStatusChanged(status): result[index].session.status = status
                    case let .exerciseRecorded(performance):
                        result[index].exercises.append(PhoneWorkoutExercise(performance: performance, name: "Exercise"))
                    case let .setRecorded(set), let .setCorrected(set):
                        if let exerciseIndex = result[index].exercises.firstIndex(where: { $0.id == set.performanceId }) {
                            if let setIndex = result[index].exercises[exerciseIndex].sets.firstIndex(where: { $0.id == set.id }) {
                                result[index].exercises[exerciseIndex].sets[setIndex] = set
                            } else {
                                result[index].exercises[exerciseIndex].sets.append(set)
                            }
                        }
                    case let .exerciseCorrected(performance):
                        if let exerciseIndex = result[index].exercises.firstIndex(where: { $0.id == performance.id }) {
                            result[index].exercises[exerciseIndex].performance = performance
                        }
                    case .sessionStarted: break
                    }
                case let .title(title): result[index].title = title
                case let .exerciseName(id, name):
                    if let exerciseIndex = result[index].exercises.firstIndex(where: { $0.id == id }) {
                        result[index].exercises[exerciseIndex].name = name
                    }
                case let .restEnd(date): result[index].restEnd = date
                case let .undoSet(id):
                    for exerciseIndex in result[index].exercises.indices {
                        result[index].exercises[exerciseIndex].sets.removeAll { $0.id == id }
                    }
                case let .ended(date): result[index].session.endedAt = date
                }
            }
            if let metadata = command.metadata,
               let index = result.firstIndex(where: { $0.id == command.sessionId }) {
                if let id = metadata.routineID {
                    result[index].session.templateId = id
                    result[index].session.planSnapshotVersion = 1
                }
                if let count = metadata.plannedSetCount { result[index].plannedSetCount = count }
                if let notes = metadata.notes { result[index].notes = notes }
            }
        }
        return result
    }
}
