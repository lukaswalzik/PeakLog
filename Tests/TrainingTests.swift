import GRDB
import XCTest
@testable import StrongTracker

final class TrainingTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let rowID = "seed-dumbbell-row"
    let squatID = "seed-goblet-squat"

    func testFreshMigrationsAndSeedFlags() throws {
        let queue = try DatabaseQueue()
        let migrator = Migrations.makeMigrator()
        try migrator.migrate(queue)
        try migrator.migrate(queue)
        try queue.read { db in
            let migrations = try String.fetchAll(db, sql: "SELECT identifier FROM grdb_migrations")
            XCTAssertEqual(Set(migrations.compactMap { Int($0.dropFirst().prefix(while: { $0.isNumber })) }), Set(1...17))
            let foods = try FoodItem.fetchAll(db)
            XCTAssertEqual(Set(foods.map(\.id)), Set(SeedFoods.defaultFoods().map(\.id)))
            XCTAssertFalse(foods.contains(where: \.isFavorite))
            let exercises = try Exercise.fetchAll(db)
            XCTAssertEqual(exercises.count, 100)
            XCTAssertEqual(Set(exercises.map(\.id)), Set(SeedData.defaultExercises().map(\.id)))
            XCTAssertEqual(Set(exercises.filter(\.isPerSide).map(\.id)), SeedData.defaultPerSideExerciseIds)
            XCTAssertEqual(try Exercise.fetchOne(db, key: rowID)?.isPerSide, true)
            XCTAssertEqual(try Exercise.fetchOne(db, key: squatID)?.isPerSide, false)
        }
    }

    func testUpgradeFromV1PreservesRowsAndRecognizesCustomExercise() throws {
        let queue = try DatabaseQueue()
        let migrator = Migrations.makeMigrator()
        try migrator.migrate(queue, upTo: "v1_seed_exercises")
        try queue.write { db in
            try db.execute(sql: """
                INSERT INTO exercises (id,name,muscleGroup,equipment,isCustom,createdAt)
                VALUES ('custom','Einarmiges Rudern','back','cable',1,'2020-04-04');
                INSERT INTO workouts (id,name,startedAt,finishedAt,notes)
                VALUES ('w','Rücken','2020-04-04','2020-04-05','Altbestand');
                INSERT INTO workout_exercises (id,workoutId,exerciseId,sortOrder)
                VALUES ('we','w','custom',1);
                INSERT INTO workout_sets (id,workoutExerciseId,setOrder,weightKg,reps,isCompleted)
                VALUES ('s','we',1,21.5,9,1), ('s2','we',2,19,7,0);
                """)
        }
        try migrator.migrate(queue)
        try queue.read { db in
            let workout = try XCTUnwrap(try Workout.fetchOne(db, key: "w"))
            let detail = try AppDatabase.fetchWorkoutDetail(for: workout, includePreviousSets: false, in: db)
            XCTAssertEqual(workout.notes, "Altbestand")
            XCTAssertEqual(detail.exercises.count, 1)
            let exercise = try XCTUnwrap(detail.exercises.first)
            XCTAssertEqual(exercise.exercise.id, "custom")
            XCTAssertTrue(exercise.exercise.isPerSide)
            XCTAssertEqual(exercise.sets.map(\.id), ["s", "s2"])
            XCTAssertEqual(exercise.sets.map(\.weightKg), [21.5, 19])
            XCTAssertEqual(exercise.sets.map(\.reps), [9, 7])
            XCTAssertEqual(exercise.sets.map(\.isCompleted), [true, false])
        }
    }

    func testWorkingVolumeBestWeightAndEpley() throws {
        let database = try AppDatabase(DatabaseQueue())
        let workout = Workout(id: "past", name: "Kraft", startedAt: date, finishedAt: date)
        try database.dbWriter.write { db in
            try workout.insert(db)
            for exerciseID in [rowID, squatID] {
                let exercise = WorkoutExercise(id: exerciseID, workoutId: workout.id, exerciseId: exerciseID, sortOrder: 1)
                try exercise.insert(db)
                for (i, set) in [(SetType.warmup, 90.0, true), (.normal, 30, true), (.normal, 100, false)].enumerated() {
                    try WorkoutSet(workoutExerciseId: exercise.id, setOrder: i + 1, setType: set.0,
                                   weightKg: set.1, reps: 10, isCompleted: set.2).insert(db)
                }
            }
        }
        try database.dbWriter.read { db in
            let detail = try AppDatabase.fetchWorkoutDetail(for: workout, includePreviousSets: false, in: db)
            XCTAssertEqual(detail.totalVolumeKg, 900)
            for (id, volume) in [(rowID, 600.0), (squatID, 300.0)] {
                let stats = try AppDatabase.fetchExerciseStats(exerciseId: id, in: db)
                XCTAssertEqual(stats.history.first?.totalVolumeKg, volume)
                XCTAssertEqual(stats.bestSetVolumeKg, volume)
                XCTAssertEqual(stats.bestWeightKg, 30)
                XCTAssertEqual(try XCTUnwrap(stats.bestEstimated1RM), 40, accuracy: 0.0001)
            }
        }
    }

    func testCalculatorAndPerSideHeuristic() {
        XCTAssertEqual(OneRepMaxCalculator.estimatedOneRepMax(weightKg: 50, reps: 1), 50)
        XCTAssertEqual(OneRepMaxCalculator.estimatedOneRepMax(weightKg: 50, reps: 6), 60, accuracy: 0.0001)
        XCTAssertEqual(OneRepMaxCalculator.estimatedOneRepMax(weightKg: 50, reps: 0), 0)
        XCTAssertEqual(OneRepMaxCalculator.setVolume(weightKg: nil, reps: 10, multiplier: 2), 0)
        XCTAssertTrue(Exercise.isLikelyPerSide(name: "Einarmiges Rudern", equipment: .cable))
        XCTAssertFalse(Exercise.isLikelyPerSide(name: "Goblet Squat", equipment: .dumbbell))
        XCTAssertFalse(Exercise.isLikelyPerSide(name: "Bankdrücken", equipment: .barbell))
    }

    func testPreviousValuesAlignWorkingSetsAndPreserveCompletedSets() throws {
        let database = try AppDatabase(DatabaseQueue())
        try database.dbWriter.write { db in
            for active in [false, true] {
                let id = active ? "current" : "past"
                let workout = Workout(id: id, name: id, startedAt: date, finishedAt: active ? nil : date)
                try workout.insert(db)
                try WorkoutExercise(id: id, workoutId: id, exerciseId: rowID, sortOrder: 0).insert(db)
                let types: [SetType] = active ? [.warmup, .warmup, .normal, .normal, .normal] : [.warmup, .normal, .normal]
                for (index, type) in types.enumerated() {
                    let weight = active ? 5.0 : Double(index + 1) * 10
                    try WorkoutSet(workoutExerciseId: id, setOrder: index + 1, setType: type,
                                   weightKg: weight, reps: active ? 3 : 10,
                                   isCompleted: !active || index == 2).insert(db)
                }
            }
        }
        try database.applyPreviousValues(to: "current")
        try database.dbWriter.read { db in
            let workout = try XCTUnwrap(try AppDatabase.fetchActiveWorkoutDetail(in: db))
            let exercise = try XCTUnwrap(workout.exercises.first)
            XCTAssertEqual(exercise.sets.map(\.weightKg), [5, 5, 5, 30, 5])
            XCTAssertEqual(exercise.sets.map(\.reps), [3, 3, 3, 10, 3])
            XCTAssertEqual(exercise.sets.map(\.isCompleted), [false, false, true, false, false])
            XCTAssertEqual(exercise.progressionSuggestion?.isWeightIncrease, true)
        }
    }
}
