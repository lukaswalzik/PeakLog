import Foundation
import GRDB

enum SeedData {
    /// Seed exercises where users typically log the weight of one dumbbell/arm/leg while working both sides (×2 volume).
    static let defaultPerSideExerciseIds: Set<String> = [
        // Brust (2 Kurzhanteln)
        "seed-bench-press-dumbbell",
        "seed-incline-bench-dumbbell",
        "seed-dumbbell-fly",
        // Rücken (einarmig / 2 Kurzhanteln)
        "seed-single-arm-cable-row",
        "seed-dumbbell-row",
        "seed-shrugs-dumbbell",
        // Schultern (2 Kurzhanteln / einarmig am Kabel)
        "seed-overhead-press-dumbbell",
        "seed-arnold-press",
        "seed-lateral-raise-dumbbell",
        "seed-lateral-raise-cable",
        "seed-front-raise-dumbbell",
        // Beine (2 Kurzhanteln / einbeinig)
        "seed-rdl-dumbbell",
        "seed-bulgarian-split-squat",
        "seed-lunges-dumbbell",
        // Bizeps (2 Kurzhanteln / einarmig)
        "seed-dumbbell-curl",
        "seed-incline-dumbbell-curl",
        "seed-hammer-curl",
        "seed-concentration-curl",
        "seed-bayesian-cable-curl",
        // Trizeps (einarmig)
        "seed-single-arm-triceps-cable",
        "seed-triceps-kickbacks",
        // Core (links & rechts)
        "seed-cable-woodchopper"
    ]

    static func defaultExercises(createdAt: Date = Date()) -> [Exercise] {
        let items: [(String, String, MuscleGroup, Equipment, Int)] = [
            // Brust
            ("seed-bench-press-barbell", "Bankdrücken (Langhantel)", .chest, .barbell, 150),
            ("seed-bench-press-dumbbell", "Bankdrücken (Kurzhantel)", .chest, .dumbbell, 120),
            ("seed-smith-bench-press", "Bankdrücken (Multipresse)", .chest, .machine, 120),
            ("seed-incline-bench-barbell", "Schrägbankdrücken (Langhantel)", .chest, .barbell, 150),
            ("seed-incline-bench-dumbbell", "Schrägbankdrücken (Kurzhantel)", .chest, .dumbbell, 120),
            ("seed-smith-incline-bench", "Schrägbankdrücken (Multipresse)", .chest, .machine, 120),
            ("seed-chest-press-machine", "Brustpresse (Maschine)", .chest, .machine, 90),
            ("seed-chest-press-plate-loaded", "Brustpresse (Plate Loaded)", .chest, .machine, 90),
            ("seed-incline-chest-press-machine", "Schrägbankpresse (Maschine)", .chest, .machine, 90),
            ("seed-incline-press-plate-loaded", "Schrägbankpresse (Plate Loaded)", .chest, .machine, 90),
            ("seed-decline-press-plate-loaded", "Negativ-Brustpresse (Plate Loaded)", .chest, .machine, 90),
            ("seed-butterfly-machine", "Butterfly (Maschine / Pec Deck)", .chest, .machine, 60),
            ("seed-cable-fly", "Cable Flys", .chest, .cable, 60),
            ("seed-cable-fly-low-to-high", "Cable Flys von unten (Obere Brust)", .chest, .cable, 60),
            ("seed-dumbbell-fly", "Fliegende (Kurzhantel)", .chest, .dumbbell, 60),
            ("seed-dumbbell-pullover", "Überzüge (Kurzhantel)", .chest, .dumbbell, 60),
            ("seed-dips-chest", "Dips", .chest, .bodyweight, 120),
            ("seed-pushups", "Liegestütze", .chest, .bodyweight, 60),

            // Rücken
            ("seed-deadlift-barbell", "Kreuzheben (Langhantel)", .back, .barbell, 180),
            ("seed-pullups", "Klimmzüge", .back, .bodyweight, 120),
            ("seed-chinups", "Klimmzüge Untergriff (Chin-Ups)", .back, .bodyweight, 120),
            ("seed-assisted-pullups", "Klimmzüge (Maschine / Unterstützt)", .back, .machine, 90),
            ("seed-lat-pulldown", "Latzug", .back, .cable, 90),
            ("seed-lat-pulldown-close", "Enger Latzug (V-Griff)", .back, .cable, 90),
            ("seed-lat-pulldown-plate-loaded", "Latzug-Maschine (Plate Loaded)", .back, .machine, 90),
            ("seed-barbell-row", "Langhantelrudern", .back, .barbell, 120),
            ("seed-seated-cable-row", "Sitzendes Kabelrudern", .back, .cable, 90),
            ("seed-single-arm-cable-row", "Einarmiges Kabelrudern", .back, .cable, 60),
            ("seed-chest-supported-row-machine", "Rudermaschine (Brustgestützt)", .back, .machine, 90),
            ("seed-low-row-plate-loaded", "Low Row / Rudern (Plate Loaded)", .back, .machine, 90),
            ("seed-high-row-machine", "High Row (Maschine)", .back, .machine, 90),
            ("seed-t-bar-row", "T-Bar Rudern", .back, .machine, 120),
            ("seed-dumbbell-row", "Einarmiges Kurzhantelrudern", .back, .dumbbell, 90),
            ("seed-cable-pullover", "Überzüge am Kabelzug", .back, .cable, 60),
            ("seed-back-extension", "Rückenstrecker / Hyperextensions", .back, .bodyweight, 60),
            ("seed-shrugs-dumbbell", "Shrugs / Nackenheben (Kurzhantel)", .back, .dumbbell, 60),

            // Schultern
            ("seed-overhead-press-barbell", "Schulterdrücken (Langhantel)", .shoulders, .barbell, 120),
            ("seed-overhead-press-dumbbell", "Schulterdrücken (Kurzhantel)", .shoulders, .dumbbell, 120),
            ("seed-smith-overhead-press", "Schulterdrücken (Multipresse)", .shoulders, .machine, 120),
            ("seed-shoulder-press-machine", "Schulterpresse (Maschine)", .shoulders, .machine, 90),
            ("seed-shoulder-press-plate-loaded", "Schulterpresse (Plate Loaded)", .shoulders, .machine, 90),
            ("seed-arnold-press", "Arnold Press (Kurzhantel)", .shoulders, .dumbbell, 90),
            ("seed-lateral-raise-dumbbell", "Seitheben (Kurzhantel)", .shoulders, .dumbbell, 60),
            ("seed-lateral-raise-cable", "Seitheben (Kabelzug)", .shoulders, .cable, 60),
            ("seed-lateral-raise-machine", "Seitheben (Maschine)", .shoulders, .machine, 60),
            ("seed-front-raise-dumbbell", "Frontheben (Kurzhantel)", .shoulders, .dumbbell, 60),
            ("seed-upright-row-cable", "Aufrechtes Rudern (Kabelzug)", .shoulders, .cable, 60),
            ("seed-face-pulls", "Face Pulls", .shoulders, .cable, 60),
            ("seed-rear-delt-cable-fly", "Reverse Cable Flys (Hintere Schulter)", .shoulders, .cable, 60),
            ("seed-reverse-fly-machine", "Reverse Butterfly (Maschine)", .shoulders, .machine, 60),

            // Beine
            ("seed-squat-barbell", "Kniebeugen (Langhantel)", .legs, .barbell, 180),
            ("seed-smith-squat", "Kniebeugen (Multipresse)", .legs, .machine, 120),
            ("seed-hack-squat", "Hackenschmidt-Kniebeuge (Hack Squat)", .legs, .machine, 120),
            ("seed-pendulum-squat", "Pendulum Squat (Maschine)", .legs, .machine, 120),
            ("seed-goblet-squat", "Goblet Squat (Kurzhantel)", .legs, .dumbbell, 90),
            ("seed-romanian-deadlift", "Rumänisches Kreuzheben", .legs, .barbell, 150),
            ("seed-rdl-dumbbell", "Rumänisches Kreuzheben (Kurzhantel)", .legs, .dumbbell, 120),
            ("seed-hip-thrust", "Hip Thrust (Langhantel)", .legs, .barbell, 120),
            ("seed-hip-thrust-machine", "Hip Thrust / Booty Builder (Maschine)", .legs, .machine, 120),
            ("seed-leg-press", "Beinpresse", .legs, .machine, 120),
            ("seed-bulgarian-split-squat", "Bulgarian Split Squats", .legs, .dumbbell, 90),
            ("seed-lunges-dumbbell", "Ausfallschritte / Lunges (Kurzhantel)", .legs, .dumbbell, 90),
            ("seed-leg-extension", "Beinstrecker (Maschine)", .legs, .machine, 60),
            ("seed-leg-curl", "Beinbeuger liegend (Maschine)", .legs, .machine, 60),
            ("seed-seated-leg-curl", "Beinbeuger sitzend (Maschine)", .legs, .machine, 60),
            ("seed-hip-adduction-machine", "Adduktoren (Maschine)", .legs, .machine, 60),
            ("seed-hip-abduction-machine", "Abduktoren (Maschine)", .legs, .machine, 60),
            ("seed-standing-calf-raise", "Wadenheben stehend", .legs, .machine, 60),
            ("seed-seated-calf-raise", "Wadenheben sitzend (Maschine)", .legs, .machine, 60),

            // Bizeps
            ("seed-barbell-curl", "Bizepscurls (Langhantel)", .biceps, .barbell, 60),
            ("seed-ez-bar-curl", "SZ-Bizepscurls", .biceps, .barbell, 60),
            ("seed-reverse-curl-ez", "Reverse Curls (SZ / Unterarme)", .biceps, .barbell, 60),
            ("seed-dumbbell-curl", "Bizepscurls (Kurzhantel)", .biceps, .dumbbell, 60),
            ("seed-incline-dumbbell-curl", "Schrägbank-Curls (Kurzhantel)", .biceps, .dumbbell, 60),
            ("seed-hammer-curl", "Hammercurls", .biceps, .dumbbell, 60),
            ("seed-cable-hammer-curl", "Hammercurls am Kabelzug (Seil)", .biceps, .cable, 60),
            ("seed-preacher-curl", "Scottcurls / Preacher Curls (Maschine)", .biceps, .machine, 60),
            ("seed-bicep-curl-machine", "Bizeps-Maschine (Sitzend)", .biceps, .machine, 60),
            ("seed-concentration-curl", "Konzentrationscurls (Kurzhantel)", .biceps, .dumbbell, 60),
            ("seed-cable-curl", "Bizepscurls (Kabelzug)", .biceps, .cable, 60),
            ("seed-bayesian-cable-curl", "Bayesian Cable Curls", .biceps, .cable, 60),

            // Trizeps
            ("seed-triceps-pushdown", "Trizepsdrücken (Kabelzug)", .triceps, .cable, 60),
            ("seed-triceps-rope-pushdown", "Trizepsdrücken am Seil (Rope Pushdown)", .triceps, .cable, 60),
            ("seed-single-arm-triceps-cable", "Einarmiges Trizepsdrücken (Kabelzug)", .triceps, .cable, 60),
            ("seed-overhead-triceps-cable", "Überkopf-Trizepsdrücken (Kabelzug)", .triceps, .cable, 60),
            ("seed-overhead-triceps-dumbbell", "Überkopf-Trizepsdrücken (Kurzhantel)", .triceps, .dumbbell, 60),
            ("seed-skullcrushers", "French Press / Skullcrushers", .triceps, .barbell, 90),
            ("seed-triceps-extension-machine", "Trizeps-Maschine (Sitzend)", .triceps, .machine, 60),
            ("seed-triceps-dip-machine", "Dip-Maschine (Trizeps)", .triceps, .machine, 90),
            ("seed-close-grip-bench", "Enges Bankdrücken (Langhantel)", .triceps, .barbell, 120),
            ("seed-jm-press-smith", "JM Press / Enges Drücken (Multipresse)", .triceps, .machine, 90),
            ("seed-triceps-kickbacks", "Trizeps-Kickbacks (Kurzhantel)", .triceps, .dumbbell, 60),

            // Core
            ("seed-hanging-leg-raise", "Hängendes Beinheben", .core, .bodyweight, 60),
            ("seed-captain-chair-leg-raise", "Beinheben (Captain's Chair)", .core, .bodyweight, 60),
            ("seed-ab-crunch-machine", "Bauchpresse / Crunch-Maschine", .core, .machine, 60),
            ("seed-cable-crunch", "Cable Crunches", .core, .cable, 60),
            ("seed-cable-woodchopper", "Cable Woodchopper", .core, .cable, 60),
            ("seed-russian-twist", "Russian Twist", .core, .bodyweight, 60),
            ("seed-plank", "Plank", .core, .bodyweight, 60),
            ("seed-ab-wheel", "Ab-Wheel Rollouts", .core, .other, 60)
        ]

        return items.map { id, name, muscleGroup, equipment, rest in
            Exercise(
                id: id,
                name: name,
                muscleGroup: muscleGroup,
                equipment: equipment,
                defaultRestSeconds: rest,
                isCustom: false,
                isArchived: false,
                isPerSide: defaultPerSideExerciseIds.contains(id),
                notes: nil,
                createdAt: createdAt
            )
        }
    }

    /// Schema-safe seeding compatible with early migrations (v1/v13/v15) as well as v17+ (`isPerSide`).
    static func insertDefaultExercises(in db: Database) throws {
        let hasIsPerSide = try db.columns(in: "exercises").contains { $0.name == "isPerSide" }
        for exercise in defaultExercises() {
            if hasIsPerSide {
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO exercises
                        (id, name, muscleGroup, equipment, defaultRestSeconds, isCustom, isArchived, isPerSide, notes, createdAt)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        exercise.id,
                        exercise.name,
                        exercise.muscleGroup.rawValue,
                        exercise.equipment.rawValue,
                        exercise.defaultRestSeconds,
                        exercise.isCustom,
                        exercise.isArchived,
                        exercise.isPerSide,
                        exercise.notes,
                        exercise.createdAt
                    ]
                )
            } else {
                try db.execute(
                    sql: """
                        INSERT OR IGNORE INTO exercises
                        (id, name, muscleGroup, equipment, defaultRestSeconds, isCustom, isArchived, notes, createdAt)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                    arguments: [
                        exercise.id,
                        exercise.name,
                        exercise.muscleGroup.rawValue,
                        exercise.equipment.rawValue,
                        exercise.defaultRestSeconds,
                        exercise.isCustom,
                        exercise.isArchived,
                        exercise.notes,
                        exercise.createdAt
                    ]
                )
            }
        }
    }
}
