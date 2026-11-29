import GRDB
import XCTest
@testable import StrongTracker

final class TrainingReliabilityTests: XCTestCase {
    func testExistingDatabaseKeepsCardioThroughMigrations() throws {
        let queue = try DatabaseQueue()
        try Migrations.makeMigrator().migrate(queue, upTo: "v16_cardio_workout_link")
        try queue.write { db in
            try db.execute(
                sql: "INSERT INTO cardio_sessions (id, activityType, startedAt, durationSeconds) VALUES (?, ?, ?, ?)",
                arguments: ["existing-cardio", "walking", Date(), 1200]
            )
        }

        let database = try AppDatabase(queue)
        let payload = try database.exportBackupPayload()
        XCTAssertEqual(payload.exercises.count, SeedData.defaultExercises().count)
        XCTAssertFalse(payload.foodItems?.isEmpty ?? true)
        XCTAssertEqual(payload.cardioSessions?.first?.id, "existing-cardio")
        XCTAssertEqual(payload.cardioSessions?.first?.durationSeconds, 1200)
        XCTAssertNil(payload.cardioSessions?.first?.planSessionId)
    }

    func testBackupRestoresSaunaAndNewSettings() throws {
        let source = AppDatabase.makeInMemory()
        let sauna = SaunaSession(notes: "Zwei Gänge")
        try source.saveSaunaSession(sauna)

        var week = TrainingWeekPlan()
        week[.monday].routineID = "pull"
        let settings = BackupSettings(
            cardioPlans: [CardioPlan.defaultStarterPlan()],
            cardioMaxHeartRate: 182,
            nutritionGoals: NutritionGoals(),
            trainingWeek: week
        )
        let data = try BackupService.exportJSONData(from: source, settings: settings, includePhotos: true)
        let payload = try BackupService.decodePayload(from: data)
        XCTAssertEqual(payload.settings?.cardioPlans?.first?.id, settings.cardioPlans?.first?.id)
        XCTAssertEqual(payload.settings?.cardioMaxHeartRate, 182)
        XCTAssertEqual(payload.settings?.nutritionGoals, settings.nutritionGoals)
        XCTAssertEqual(payload.settings?.trainingWeek, week)

        let destination = AppDatabase.makeInMemory()
        _ = try BackupService.importPayload(payload, into: destination)
        XCTAssertEqual(try destination.exportBackupPayload().saunaSessions?.map(\.id), [sauna.id])

        var legacy = payload
        legacy.schemaVersion = 10
        legacy.saunaSessions = nil
        legacy.settings = nil
        let legacyData = try BackupService.makeEncoder().encode(legacy)
        _ = try BackupService.importPayload(BackupService.decodePayload(from: legacyData), into: destination)
        XCTAssertEqual(try destination.exportBackupPayload().saunaSessions?.map(\.id), [sauna.id])
    }

    func testInvalidEmbeddedPhotoLeavesExistingDatabaseIntact() throws {
        let destination = AppDatabase.makeInMemory()
        let originalWorkoutID = try destination.startEmptyWorkout(name: "Vorhandenes Training")

        var backup = try AppDatabase.makeInMemory().exportBackupPayload()
        backup.exercises[0].imageFilename = "corrupt.jpg"
        backup.embeddedMedia = [
            EmbeddedMediaFile(folder: "Exercises", filename: "corrupt.jpg", base64Data: "bm90IGEgcGhvdG8=")
        ]
        XCTAssertThrowsError(try BackupService.importPayload(backup, into: destination))
        XCTAssertEqual(try destination.exportBackupPayload().workouts.map(\.id), [originalWorkoutID])
    }

    func testFinishingCardioWithDiscardedStrengthWorkoutInsertsOnlyOnce() throws {
        let database = AppDatabase.makeInMemory()
        let workoutID = try database.startEmptyWorkout()
        try database.discardWorkout(id: workoutID)
        let cardio = CardioSession(durationSeconds: 120, workoutId: workoutID, planSessionId: "incline")

        let saved = try XCTUnwrap(database.insertFinishedCardioSession(cardio))
        XCTAssertNil(saved.workoutId)
        XCTAssertEqual(saved.planSessionId, "incline")
        XCTAssertNil(try database.insertFinishedCardioSession(cardio))
        XCTAssertEqual(try database.exportBackupPayload().cardioSessions?.map(\.id), [cardio.id])
    }

    func testRoutineUpdateKeepsRepetitionTargetsByExercise() throws {
        let database = AppDatabase.makeInMemory()
        let initial = Array(SeedData.defaultExercises().prefix(2))
        let exercises = [initial[0], initial[1], initial[0]]
        let routine = Routine(name: "Ganzkörper")
        let rows = exercises.enumerated().map { index, exercise in
            RoutineExercise(
                routineId: routine.id, exerciseId: exercise.id, sortOrder: index,
                targetSets: 1, targetReps: 8 + index * 4
            )
        }
        try database.saveRoutine(routine, exercises: rows)
        let detail = RoutineWithExercises(
            routine: routine,
            exercises: zip(rows, exercises).map { RoutineExerciseDetail(routineExercise: $0.0, exercise: $0.1) }
        )
        let workoutID = try database.startWorkout(from: detail)
        let active = try XCTUnwrap(database.dbWriter.read { try AppDatabase.fetchActiveWorkoutDetail(in: $0) })
        try database.removeWorkoutExercise(id: active.exercises[0].id)
        for exercise in active.exercises.dropFirst() {
            var set = try XCTUnwrap(exercise.sets.first)
            set.isCompleted = true
            set.reps = 9
            try database.updateSet(set)
        }
        try database.moveWorkoutExercise(workoutId: workoutID, workoutExerciseId: active.exercises[2].id, direction: -1)
        try database.finishWorkout(id: workoutID, updateRoutine: true)

        let updated = try database.exportBackupPayload().routineExercises.sorted { $0.sortOrder < $1.sortOrder }
        XCTAssertEqual(updated.map(\.id), [rows[2].id, rows[1].id])
        XCTAssertEqual(updated.map(\.targetReps), [16, 12])
    }

    func testCardioPlanRequiresTargetDurationAndMatchesStableID() {
        let planned = CardioPlanSession(id: "incline", title: "Laufband", targetDurationMinutes: 20)
        let partial = CardioSession(activityType: .walking, durationSeconds: 60, planSessionId: "incline")
        let complete = CardioSession(activityType: .walking, durationSeconds: 1200, planSessionId: "incline")
        let legacy = CardioSession(activityType: .walking, durationSeconds: 1200, notes: "Laufband · 5 %")
        XCTAssertFalse(partial.completes(planned))
        XCTAssertTrue(complete.completes(planned))
        XCTAssertTrue(legacy.completes(planned))
    }

    func testSparseHealthKitReadingsOnlyFillCoveredTime() {
        let start = Date(timeIntervalSince1970: 10_000)
        let gap = DateInterval(start: start, duration: 120)
        let zones = CardioHeartRateCoverage.zoneSeconds(
            in: [gap],
            from: [(date: start.addingTimeInterval(50), bpm: 120)],
            maxHR: 190
        )
        XCTAssertEqual(zones, [.z2: 15])
    }

    func testScheduledCardioRemainsDueUntilTargetDuration() {
        let now = Date()
        let planned = CardioPlanSession(id: "incline", title: "Laufband", targetDurationMinutes: 20)
        let weekday = TrainingWeekday(rawValue: Calendar.current.component(.weekday, from: now))!
        var plan = TrainingWeekPlan()
        plan[weekday].cardioID = planned.id

        func overview(duration: Int) -> TrainingWeekOverview {
            TrainingWeekOverview(
                plan: plan, routines: [], cardioPlans: [CardioPlan(name: "Zone 2", sessions: [planned])],
                workouts: [],
                cardioSessions: [CardioSession(activityType: .walking, startedAt: now, durationSeconds: duration, planSessionId: planned.id)],
                now: now
            )
        }

        XCTAssertEqual(overview(duration: 60).status(on: now).remainingTitles, ["Laufband"])
        XCTAssertEqual(overview(duration: 60).weeklyTotals.cardio, 0)
        XCTAssertTrue(overview(duration: 1200).status(on: now).remainingTitles.isEmpty)
        XCTAssertEqual(overview(duration: 1200).weeklyTotals.cardio, 1)
    }
}
