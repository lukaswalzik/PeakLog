import Combine
import GRDB
import XCTest
@testable import StrongTracker

final class ImportAndCardioTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func backupFixture() throws -> AppDatabase {
        let database = try AppDatabase(DatabaseQueue())
        let exercise = Exercise(id: "custom", name: "Einarmiger Zug", muscleGroup: .back,
                                equipment: .cable, isPerSide: true, createdAt: date)
        try database.saveExercise(exercise)
        let routine = Routine(id: "r", name: "Plan", createdAt: date, updatedAt: date)
        try database.saveRoutine(routine, exercises: [
            RoutineExercise(id: "re", routineId: routine.id, exerciseId: exercise.id, sortOrder: 0)
        ])
        try database.dbWriter.write { db in
            try Workout(id: "w", routineId: routine.id, name: "Training", startedAt: date, finishedAt: date).insert(db)
            try WorkoutExercise(id: "we", workoutId: "w", exerciseId: exercise.id, sortOrder: 0).insert(db)
            try WorkoutSet(id: "s", workoutExerciseId: "we", setOrder: 1, weightKg: 20,
                           reps: 12, rir: 2, isCompleted: true, completedAt: date).insert(db)
        }
        try database.saveCardioSession(CardioSession(id: "c", startedAt: date, durationSeconds: 640, workoutId: "w"))
        return database
    }

    func testJSONRoundTrip() throws {
        let source = try backupFixture()
        let json = try BackupService.exportJSONData(from: source)
        let payload = try BackupService.decodePayload(from: json)
        let restored = try AppDatabase(DatabaseQueue())
        _ = try BackupService.importPayload(payload, into: restored)
        let result = try restored.exportBackupPayload()
        XCTAssertEqual(result.workouts, payload.workouts)
        XCTAssertEqual(result.workoutExercises, payload.workoutExercises)
        XCTAssertEqual(result.workoutSets, payload.workoutSets)
        XCTAssertEqual(result.exercises.sorted { $0.id < $1.id }, payload.exercises.sorted { $0.id < $1.id })
        XCTAssertEqual(result.exercises.first { $0.id == "custom" }?.isPerSide, true)
        XCTAssertEqual(result.routines, payload.routines)
        XCTAssertEqual(result.routineExercises, payload.routineExercises)
        XCTAssertEqual(result.cardioSessions, payload.cardioSessions)
        XCTAssertEqual(result.cardioSessions?.first?.workoutId, "w")
    }

    func testLegacyJSONWithoutPerSideFlag() throws {
        let json = try BackupService.exportJSONData(from: backupFixture())
        var object = try XCTUnwrap(try JSONSerialization.jsonObject(with: json) as? [String: Any])
        var exercises = try XCTUnwrap(object["exercises"] as? [[String: Any]])
        for i in exercises.indices { exercises[i].removeValue(forKey: "isPerSide") }
        object["exercises"] = exercises
        let legacy = try JSONSerialization.data(withJSONObject: object)
        let restored = try AppDatabase(DatabaseQueue())
        _ = try BackupService.importPayload(BackupService.decodePayload(from: legacy), into: restored)
        let result = try restored.exportBackupPayload()
        XCTAssertEqual(result.exercises.count, 101)
        XCTAssertEqual(result.workoutSets.first?.reps, 12)
        XCTAssertEqual(result.exercises.first { $0.id == "custom" }?.isPerSide, true)
        XCTAssertEqual(result.exercises.first { $0.id == "seed-goblet-squat" }?.isPerSide, false)
    }

    func testStrongCSVEnglishPoundsAndGermanKilograms() throws {
        let cases = [
            ("Date,Workout Name,Exercise Name,Weight (lbs),Reps,RPE\r\n2024-01-02 12:00,\"Pull, A\",Row,100,10,8", 45.36, "Pull, A"),
            ("Datum;Workout-Name;Übungsname;Gewicht (kg);Wiederholungen;RPE\n02.01.2024 12:00;Zug;Rudern;42,5;10;8", 42.5, "Zug")
        ]
        for (csv, kg, name) in cases {
            let database = try AppDatabase(DatabaseQueue())
            let data = Data(csv.utf8)
            let preview = try StrongCSVImportService.parseAndPreview(data: data, database: database)
            XCTAssertEqual(preview.workouts.first?.name, name)
            let set = try XCTUnwrap(preview.workouts.first?.exercises.first?.sets.first)
            XCTAssertEqual(try XCTUnwrap(set.weightKg), kg, accuracy: 0.0001)
            XCTAssertEqual(set.reps, 10)
            XCTAssertEqual(set.rir, 2)
            let inserted = try StrongCSVImportService.performImport(preview: preview, into: database)
            XCTAssertEqual(inserted.importedSets, 1)
            let duplicate = try StrongCSVImportService.parseAndPreview(data: data, database: database)
            XCTAssertEqual(duplicate.duplicateWorkoutCount, 1)
            let repeated = try StrongCSVImportService.performImport(preview: duplicate, into: database)
            XCTAssertEqual(repeated.skippedDuplicates, 1)
            XCTAssertEqual(try database.exportBackupPayload().workouts.count, 1)
        }
    }

    @MainActor
    func testLinkAndUnlinkCardioWithoutDuplicatingSession() throws {
        let database = try backupFixture()
        let store = CardioStore(database: database)
        func waitForSession(linkedTo workoutID: String?, action: () -> Void) {
            let arrived = expectation(description: "Cardio link updated")
            let subscription = store.$sessions.first { sessions in
                sessions.count == 1 && sessions[0].workoutId == workoutID
            }.sink { _ in arrived.fulfill() }
            action()
            wait(for: [arrived], timeout: 5)
            subscription.cancel()
        }

        waitForSession(linkedTo: "w") {}
        let original = try XCTUnwrap(store.sessions(forWorkoutId: "w").first)
        XCTAssertTrue(store.standaloneSessions.isEmpty)
        waitForSession(linkedTo: nil) { store.linkSession(original, toWorkoutId: nil) }
        XCTAssertEqual(store.standaloneSessions.map(\.id), ["c"])
        XCTAssertTrue(store.sessions(forWorkoutId: "w").isEmpty)
        waitForSession(linkedTo: "w") { store.linkSession(original, toWorkoutId: "w") }
        XCTAssertEqual(store.sessions(forWorkoutId: "w").map(\.id), ["c"])
        XCTAssertEqual(store.totalSessionsCount, 1)
        XCTAssertEqual(store.totalDurationMinutes, 10)
        XCTAssertTrue(store.standaloneSessions.isEmpty)
        XCTAssertEqual(try database.exportBackupPayload().cardioSessions?.count, 1)
    }
}
