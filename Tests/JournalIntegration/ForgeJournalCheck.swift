import Foundation

@main
struct ForgeJournalCheck {
    @MainActor
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let journal = directory.appending(path: "journal.json")
        let library = ExerciseLibrary(fileURL: directory.appending(path: "exercises.json"))
        library.load()
        let exercise = try unwrap(library.exercises?.first)
        let substitute = try unwrap(library.exercises?.dropFirst().first)
        let routine = WorkoutTemplate(id: UUID(), name: "Upper A", goal: .strength, exercises: [
            TemplateExercise(id: UUID(), exerciseId: exercise.id, targetSets: 3, repMin: 5,
                             repMax: 8, initialRestSeconds: 90, position: 0, preferredWeightUnit: .kg)
        ])
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let original = PhoneWorkoutStore(fileURL: journal)
        try original.start(template: nil, library: library, now: start)

        let resumed = PhoneWorkoutStore(fileURL: journal)
        let sessionID = try unwrap(resumed.active?.id)
        let select = UUID()
        try resumed.configureEmptyWorkout(with: routine, library: library, commandId: select, now: start)
        try resumed.configureEmptyWorkout(with: routine, library: library, commandId: select, now: start)
        let performanceID = try unwrap(resumed.active?.exercises.first?.id)
        try resumed.substituteExercise(performanceID, with: substitute, now: start)
        let setCommand = UUID()
        for _ in 0..<2 {
            try resumed.recordSet(performanceId: performanceID, reps: 8, weight: nil, restSeconds: 90,
                                  commandId: setCommand, now: start)
        }

        let restored = PhoneWorkoutStore(fileURL: journal)
        try assert(restored.active?.id == sessionID, "Session identity changed")
        try assert(restored.active?.session.templateId == routine.id, "Routine selection was not restored")
        try assert(restored.active?.exercises.count == 1, "Routine selection replayed twice")
        try assert(restored.active?.exercises.first?.performance.exerciseId == substitute.id, "Substitution did not replay")
        try assert(restored.active?.plannedSetCount == 3, "Planned set count did not replay")
        try assert(restored.active?.confirmedSets.count == 1, "Set confirmation replayed twice")
        try assert(restored.active?.restEnd == start.addingTimeInterval(90), "Rest was not anchored to the set")
        let resumedSet = try unwrap(restored.active?.confirmedSets.first)
        try restored.editSetOptions(resumedSet.id, kind: .warmUp, repetitionsInReserve: 3)
        try restored.finish(notes: "Last set felt good", now: start.addingTimeInterval(100))
        let setID = try unwrap(restored.completed.first?.confirmedSets.first?.id)
        try restored.editSet(setID, reps: 9, weight: nil)

        let file = directory.appending(path: "import.json")
        let importedID = UUID()
        let contents = """
        {"version":1,"workouts":[
          {"id":"\(sessionID)","title":"Conflict","startedAt":"2025-01-01T12:00:00Z","endedAt":"2025-01-01T12:02:00Z",
           "exercises":[{"name":"Unknown exercise","sets":[{"reps":2}]}]},
          {"id":"\(importedID)","title":"Imported workout","startedAt":"2025-01-01T12:00:00Z","endedAt":"2025-01-01T12:02:00Z",
           "exercises":[{"name":"Unknown exercise","sets":[{"reps":7}]}]}
        ]}
        """
        try Data(contents.utf8).write(to: file)
        let history = try PhoneHistoryImport.read(file)
        do {
            try restored.importHistory(history, library: library,
                                       exerciseMatches: ["Unknown exercise": .exercise(UUID())])
            throw Failure(message: "An invalid exercise match was accepted")
        } catch is CocoaError {
            try assert(restored.completed.count == 1, "A failed match imported workouts")
        }
        try assert(try restored.importHistory(history, library: library,
                                              exerciseMatches: ["Unknown exercise": .keepImportedName]) == 1,
                   "Expected one new workout")
        try assert(try restored.importHistory(history, library: library) == 0, "Import replay added duplicates")

        let reopened = PhoneWorkoutStore(fileURL: journal)
        try assert(reopened.active == nil && reopened.completed.count == 2, "Workout projection did not replay")
        let completed = try unwrap(reopened.completed.first { $0.id == sessionID })
        try assert(completed.title == routine.name && completed.notes == "Last set felt good", "Import overwrote local data")
        try assert(completed.confirmedSets.first?.reps == 9, "Correction did not replay")
        let imported = try unwrap(reopened.completed.first { $0.id == importedID })
        try assert(imported.confirmedSets.first?.reps == 7 && imported.exercises.first?.name == "Unknown exercise",
                   "Import did not preserve an unmatched exercise")
        try assert(completed.confirmedSets.first?.kind == .warmUp &&
                   completed.confirmedSets.first?.repetitionsInReserve == 3, "Set options did not replay")
        let csv = directory.appending(path: "history.csv")
        let csvRows = """
        Date,Workout Name,Exercise Name,Set Order,Weight,Weight Unit,Reps
        2025-02-01 10:20:00,"Saturday, Upper","Bench Press",1,135,lb,8
        2025-02-01 10:20:00,"Saturday, Upper","Bench Press",2,135,lb,7
        """
        try Data(csvRows.utf8).write(to: csv)
        let csvImport = try PhoneHistoryImport.read(csv)
        let csvSession = try unwrap(csvImport.workouts.first)
        try assert(csvSession.title == "Saturday, Upper" &&
                   csvSession.exercises.first?.sets.count == 2 &&
                   csvSession.exercises.first?.sets.first?.weight?.displayUnit == .lb, "CSV fields did not map")
        try assert(try reopened.importHistory(csvImport, library: library,
                                              exerciseMatches: ["Bench Press": .exercise(substitute.id)]) == 1,
                   "CSV import did not save")
        let mapped = try unwrap(reopened.completed.first { $0.id == csvSession.id }?.exercises.first)
        try assert(mapped.name == substitute.name && mapped.performance.exerciseId == substitute.id,
                   "The confirmed exercise match did not persist")
        try assert(try reopened.importHistory(PhoneHistoryImport.read(csv), library: library) == 0,
                   "Re-importing CSV created a duplicate")
        print("Forge journal checks passed")
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw Failure(message: "Expected a value") }
        return value
    }

    private static func assert(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(message: message) }
    }

    private struct Failure: Error {
        let message: String
    }
}
