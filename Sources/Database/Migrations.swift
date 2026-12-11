import Foundation
import GRDB

enum Migrations {
    static func makeMigrator() -> DatabaseMigrator {
        var migrator = DatabaseMigrator()

        migrator.registerMigration("v1_initial") { db in
            try db.create(table: "exercises") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("muscleGroup", .text).notNull()
                t.column("equipment", .text).notNull()
                t.column("defaultRestSeconds", .integer).notNull().defaults(to: 90)
                t.column("isCustom", .boolean).notNull().defaults(to: false)
                t.column("isArchived", .boolean).notNull().defaults(to: false)
                t.column("notes", .text)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "routines") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("notes", .text)
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            try db.create(table: "routine_exercises") { t in
                t.column("id", .text).primaryKey()
                t.column("routineId", .text).notNull().references("routines", onDelete: .cascade)
                t.column("exerciseId", .text).notNull().references("exercises", onDelete: .restrict)
                t.column("sortOrder", .integer).notNull()
                t.column("targetSets", .integer).notNull().defaults(to: 3)
                t.column("targetReps", .integer)
                t.column("restSeconds", .integer)
                t.column("notes", .text)
            }

            try db.create(table: "workouts") { t in
                t.column("id", .text).primaryKey()
                t.column("routineId", .text).references("routines", onDelete: .setNull)
                t.column("name", .text).notNull()
                t.column("startedAt", .datetime).notNull()
                t.column("finishedAt", .datetime)
                t.column("notes", .text)
            }

            try db.create(table: "workout_exercises") { t in
                t.column("id", .text).primaryKey()
                t.column("workoutId", .text).notNull().references("workouts", onDelete: .cascade)
                t.column("exerciseId", .text).notNull().references("exercises", onDelete: .restrict)
                t.column("sortOrder", .integer).notNull()
                t.column("restSeconds", .integer).notNull().defaults(to: 90)
                t.column("notes", .text)
            }

            try db.create(table: "workout_sets") { t in
                t.column("id", .text).primaryKey()
                t.column("workoutExerciseId", .text).notNull().references("workout_exercises", onDelete: .cascade)
                t.column("setOrder", .integer).notNull()
                t.column("setType", .text).notNull().defaults(to: "normal")
                t.column("weightKg", .double)
                t.column("reps", .integer)
                t.column("isCompleted", .boolean).notNull().defaults(to: false)
                t.column("completedAt", .datetime)
            }

            try db.create(
                index: "idx_routine_exercises_routineId",
                on: "routine_exercises",
                columns: ["routineId", "sortOrder"]
            )
            try db.create(
                index: "idx_workout_exercises_workoutId",
                on: "workout_exercises",
                columns: ["workoutId", "sortOrder"]
            )
            try db.create(
                index: "idx_workout_exercises_exerciseId",
                on: "workout_exercises",
                columns: ["exerciseId"]
            )
            try db.create(
                index: "idx_workout_sets_workoutExerciseId",
                on: "workout_sets",
                columns: ["workoutExerciseId", "setOrder"]
            )
            try db.create(
                index: "idx_workouts_startedAt",
                on: "workouts",
                columns: ["startedAt"]
            )
        }

        migrator.registerMigration("v1_seed_exercises") { db in
            try SeedData.insertDefaultExercises(in: db)
        }

        migrator.registerMigration("v2_exercise_images") { db in
            try db.alter(table: "exercises") { t in
                t.add(column: "imageFilename", .text)
            }
        }

        migrator.registerMigration("v3_bodyweight") { db in
            try db.create(table: "bodyweight_entries") { t in
                t.column("id", .text).primaryKey()
                t.column("recordedAt", .datetime).notNull()
                t.column("weightKg", .double).notNull()
                t.column("notes", .text)
            }

            try db.create(table: "bodyweight_photos") { t in
                t.column("id", .text).primaryKey()
                t.column("entryId", .text).notNull().references("bodyweight_entries", onDelete: .cascade)
                t.column("imageFilename", .text).notNull()
                t.column("caption", .text)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(
                index: "idx_bodyweight_entries_recordedAt",
                on: "bodyweight_entries",
                columns: ["recordedAt"]
            )
            try db.create(
                index: "idx_bodyweight_photos_entryId",
                on: "bodyweight_photos",
                columns: ["entryId"]
            )
        }

        migrator.registerMigration("v4_cardio") { db in
            try db.create(table: "cardio_sessions") { t in
                t.column("id", .text).primaryKey()
                t.column("activityType", .text).notNull()
                t.column("startedAt", .datetime).notNull()
                t.column("durationSeconds", .integer).notNull()
                t.column("distanceKm", .double)
                t.column("avgHeartRate", .integer)
                t.column("maxHeartRate", .integer)
                t.column("calories", .integer)
                t.column("zone1Seconds", .integer).notNull().defaults(to: 0)
                t.column("zone2Seconds", .integer).notNull().defaults(to: 0)
                t.column("zone3Seconds", .integer).notNull().defaults(to: 0)
                t.column("zone4Seconds", .integer).notNull().defaults(to: 0)
                t.column("zone5Seconds", .integer).notNull().defaults(to: 0)
                t.column("notes", .text)
            }

            try db.create(
                index: "idx_cardio_sessions_startedAt",
                on: "cardio_sessions",
                columns: ["startedAt"]
            )
        }

        migrator.registerMigration("v5_gyms") { db in
            try db.create(table: "gyms") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("notes", .text)
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
                t.column("createdAt", .datetime).notNull()
            }

            try db.alter(table: "workouts") { t in
                t.add(column: "gymId", .text).references("gyms", onDelete: .setNull)
            }

            try db.create(
                index: "idx_workouts_gymId",
                on: "workouts",
                columns: ["gymId"]
            )
        }

        migrator.registerMigration("v6_nutrition") { db in
            try db.create(table: "food_items") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("brand", .text)
                t.column("barcode", .text)
                t.column("servingSizeGrams", .double).notNull().defaults(to: 100)
                t.column("caloriesPer100g", .double).notNull()
                t.column("proteinPer100g", .double).notNull()
                t.column("carbsPer100g", .double).notNull()
                t.column("fatPer100g", .double).notNull()
                t.column("fiberPer100g", .double).notNull().defaults(to: 0)
                t.column("sugarPer100g", .double).notNull().defaults(to: 0)
                t.column("saltPer100g", .double).notNull().defaults(to: 0)
                t.column("vitaminCMgPer100g", .double).notNull().defaults(to: 0)
                t.column("calciumMgPer100g", .double).notNull().defaults(to: 0)
                t.column("ironMgPer100g", .double).notNull().defaults(to: 0)
                t.column("isCustom", .boolean).notNull().defaults(to: true)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "food_log_entries") { t in
                t.column("id", .text).primaryKey()
                t.column("foodItemId", .text).notNull().references("food_items", onDelete: .cascade)
                t.column("loggedAt", .datetime).notNull()
                t.column("mealType", .text).notNull()
                t.column("grams", .double).notNull()
            }

            try db.create(index: "idx_food_items_barcode", on: "food_items", columns: ["barcode"])
            try db.create(index: "idx_food_log_entries_loggedAt", on: "food_log_entries", columns: ["loggedAt"])

            // v6 predates favorites. A current FoodItem would also encode the v7 column.
            for food in SeedFoods.defaultFoods() {
                try db.execute(sql: """
                    INSERT INTO food_items (
                        id, name, brand, barcode, servingSizeGrams, caloriesPer100g,
                        proteinPer100g, carbsPer100g, fatPer100g, fiberPer100g, sugarPer100g,
                        saltPer100g, vitaminCMgPer100g, calciumMgPer100g, ironMgPer100g, isCustom, createdAt
                    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [
                        food.id, food.name, food.brand, food.barcode, food.servingSizeGrams, food.caloriesPer100g,
                        food.proteinPer100g, food.carbsPer100g, food.fatPer100g, food.fiberPer100g, food.sugarPer100g,
                        food.saltPer100g, food.vitaminCMgPer100g, food.calciumMgPer100g, food.ironMgPer100g,
                        food.isCustom, food.createdAt
                    ])
            }
        }

        migrator.registerMigration("v7_nutrition_meals_and_favorites") { db in
            try db.alter(table: "food_items") { t in
                t.add(column: "isFavorite", .boolean).notNull().defaults(to: false)
            }

            try db.create(table: "saved_meals") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("notes", .text)
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "saved_meal_items") { t in
                t.column("id", .text).primaryKey()
                t.column("mealId", .text).notNull().references("saved_meals", onDelete: .cascade)
                t.column("foodItemId", .text).notNull().references("food_items", onDelete: .cascade)
                t.column("grams", .double).notNull()
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
            }

            try db.create(
                index: "idx_saved_meal_items_mealId",
                on: "saved_meal_items",
                columns: ["mealId", "sortOrder"]
            )
        }

        migrator.registerMigration("v8_supersets") { db in
            try db.alter(table: "workout_exercises") { t in
                t.add(column: "supersetGroup", .integer)
            }
        }

        migrator.registerMigration("v9_wellness_and_tracking") { db in
            try db.create(table: "daily_water_logs") { t in
                t.column("dayKey", .text).primaryKey()
                t.column("milliliters", .integer).notNull().defaults(to: 0)
            }

            try db.create(table: "supplements") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("dosage", .text)
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
            }

            try db.create(table: "supplement_logs") { t in
                t.column("id", .text).primaryKey()
                t.column("supplementId", .text).notNull().references("supplements", onDelete: .cascade)
                t.column("dayKey", .text).notNull()
                t.column("takenAt", .datetime).notNull()
            }

            try db.create(table: "body_measurements") { t in
                t.column("id", .text).primaryKey()
                t.column("recordedAt", .datetime).notNull()
                t.column("chestCm", .double)
                t.column("waistCm", .double)
                t.column("armCm", .double)
                t.column("thighCm", .double)
                t.column("notes", .text)
            }

            try db.create(table: "readiness_logs") { t in
                t.column("id", .text).primaryKey()
                t.column("dayKey", .text).notNull().unique()
                t.column("recordedAt", .datetime).notNull()
                t.column("readinessScore", .integer).notNull()
                t.column("sleepHours", .double).notNull()
                t.column("soreness", .integer).notNull().defaults(to: 2)
                t.column("notes", .text)
            }

            try db.create(index: "idx_supplement_logs_dayKey", on: "supplement_logs", columns: ["dayKey"])
            try db.create(index: "idx_body_measurements_recordedAt", on: "body_measurements", columns: ["recordedAt"])
            try db.create(index: "idx_readiness_logs_recordedAt", on: "readiness_logs", columns: ["recordedAt"])

            let defaults = [
                Supplement(id: "supp-creatine", name: "Kreatin", dosage: "5 g", sortOrder: 0),
                Supplement(id: "supp-vitd3", name: "Vitamin D3 + K2", dosage: "1 Kapsel", sortOrder: 1),
                Supplement(id: "supp-omega3", name: "Omega-3", dosage: "2 Kapseln", sortOrder: 2),
                Supplement(id: "supp-magnesium", name: "Magnesium", dosage: "400 mg", sortOrder: 3)
            ]
            for supp in defaults {
                try supp.insert(db, onConflict: .ignore)
            }
        }

        migrator.registerMigration("v10_smart_training") { db in
            try db.alter(table: "workout_sets") { t in
                t.add(column: "rir", .integer)
            }

            try db.create(table: "exercise_gym_notes") { t in
                t.column("id", .text).primaryKey()
                t.column("exerciseId", .text).notNull().references("exercises", onDelete: .cascade)
                t.column("gymId", .text).references("gyms", onDelete: .cascade)
                t.column("note", .text).notNull()
                t.column("updatedAt", .datetime).notNull()
            }

            try db.create(
                index: "idx_exercise_gym_notes_lookup",
                on: "exercise_gym_notes",
                columns: ["exerciseId", "gymId"]
            )
        }

        migrator.registerMigration("v11_neck_and_day_templates") { db in
            try db.alter(table: "body_measurements") { t in
                t.add(column: "neckCm", .double)
            }

            try db.create(table: "day_templates") { t in
                t.column("id", .text).primaryKey()
                t.column("name", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }

            try db.create(table: "day_template_items") { t in
                t.column("id", .text).primaryKey()
                t.column("templateId", .text).notNull().references("day_templates", onDelete: .cascade)
                t.column("foodItemId", .text).notNull().references("food_items", onDelete: .cascade)
                t.column("mealType", .text).notNull()
                t.column("grams", .double).notNull()
                t.column("sortOrder", .integer).notNull().defaults(to: 0)
            }

            try db.create(
                index: "idx_day_template_items_templateId",
                on: "day_template_items",
                columns: ["templateId", "sortOrder"]
            )
        }

        migrator.registerMigration("v12_workout_heart_rate") { db in
            try db.alter(table: "workouts") { t in
                t.add(column: "avgHeartRate", .integer)
                t.add(column: "maxHeartRate", .integer)
                t.add(column: "minHeartRate", .integer)
            }

            try db.create(table: "workout_heart_rate_samples") { t in
                t.column("id", .text).primaryKey()
                t.column("workoutId", .text).notNull().references("workouts", onDelete: .cascade)
                t.column("recordedAt", .datetime).notNull()
                t.column("bpm", .integer).notNull()
            }

            try db.create(
                index: "idx_workout_hr_samples_workoutId",
                on: "workout_heart_rate_samples",
                columns: ["workoutId", "recordedAt"]
            )
        }

        migrator.registerMigration("v13_seed_more_exercises") { db in
            try SeedData.insertDefaultExercises(in: db)
        }

        migrator.registerMigration("v14_sauna_sessions") { db in
            try db.create(table: "sauna_sessions") { t in
                t.column("id", .text).primaryKey()
                t.column("startedAt", .datetime).notNull()
                t.column("saunaType", .text).notNull().defaults(to: "finnish")
                t.column("temperatureCelsius", .integer).notNull().defaults(to: 90)
                t.column("rounds", .integer).notNull().defaults(to: 3)
                t.column("totalDurationMinutes", .integer).notNull().defaults(to: 30)
                t.column("coldPlungeDone", .boolean).notNull().defaults(to: false)
                t.column("coldPlungeMinutes", .integer).notNull().defaults(to: 0)
                t.column("avgHeartRate", .integer)
                t.column("maxHeartRate", .integer)
                t.column("feeling", .integer).notNull().defaults(to: 4)
                t.column("notes", .text)
            }

            try db.create(
                index: "idx_sauna_sessions_startedAt",
                on: "sauna_sessions",
                columns: ["startedAt"]
            )
        }

        migrator.registerMigration("v15_seed_plate_loaded_and_smith_exercises") { db in
            try SeedData.insertDefaultExercises(in: db)
        }

        migrator.registerMigration("v16_cardio_workout_link") { db in
            try db.alter(table: "cardio_sessions") { t in
                t.add(column: "workoutId", .text).references("workouts", onDelete: .setNull)
            }
            try db.create(
                index: "idx_cardio_sessions_workoutId",
                on: "cardio_sessions",
                columns: ["workoutId"]
            )
        }

        migrator.registerMigration("v17_exercise_per_side") { db in
            try db.alter(table: "exercises") { t in
                t.add(column: "isPerSide", .boolean).notNull().defaults(to: false)
            }

            // Mark default unilateral / dual-dumbbell seed exercises as per-side (×2 volume)
            for id in SeedData.defaultPerSideExerciseIds {
                try db.execute(
                    sql: "UPDATE exercises SET isPerSide = 1 WHERE id = ?",
                    arguments: [id]
                )
            }

            // Auto-detect existing custom exercises (e.g. "Einarmiges ...", Kurzhantel exercises)
            let customRows = try Row.fetchAll(
                db,
                sql: "SELECT id, name, equipment FROM exercises WHERE isCustom = 1"
            )
            for row in customRows {
                let id: String = row["id"]
                let name: String = row["name"]
                let equipmentRaw: String = row["equipment"]
                let equipment = Equipment(rawValue: equipmentRaw) ?? .other
                if Exercise.isLikelyPerSide(name: name, equipment: equipment) {
                    try db.execute(
                        sql: "UPDATE exercises SET isPerSide = 1 WHERE id = ?",
                        arguments: [id]
                    )
                }
            }
        }

        migrator.registerMigration("v18_cardio_session_source") { db in
            try db.alter(table: "cardio_sessions") { t in
                t.add(column: "source", .text).notNull().defaults(to: "manual")
            }
        }

        return migrator
    }
}
