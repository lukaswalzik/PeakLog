import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct EmbeddedMediaFile: Codable {
    var folder: String
    var filename: String
    var base64Data: String
}

struct BackupPayload: Codable {
    static let currentSchemaVersion = 11

    var schemaVersion: Int
    var exportedAt: Date
    var exercises: [Exercise]
    var routines: [Routine]
    var routineExercises: [RoutineExercise]
    var workouts: [Workout]
    var workoutExercises: [WorkoutExercise]
    var workoutSets: [WorkoutSet]
    var bodyweightEntries: [BodyweightEntry]?
    var bodyweightPhotos: [BodyweightPhoto]?
    var cardioSessions: [CardioSession]?
    var gyms: [Gym]?
    var foodItems: [FoodItem]?
    var foodLogEntries: [FoodLogEntry]?
    var savedMeals: [SavedMeal]?
    var savedMealItems: [SavedMealItem]?
    var dailyWaterLogs: [DailyWaterLog]?
    var supplements: [Supplement]?
    var supplementLogs: [SupplementLog]?
    var bodyMeasurements: [BodyMeasurement]?
    var readinessLogs: [ReadinessLog]?
    var exerciseGymNotes: [ExerciseGymNote]?
    var dayTemplates: [DayTemplate]?
    var dayTemplateItems: [DayTemplateItem]?
    var workoutHeartRateSamples: [WorkoutHeartRateSample]?
    var saunaSessions: [SaunaSession]?
    var embeddedMedia: [EmbeddedMediaFile]?
    var settings: BackupSettings?

    init(
        schemaVersion: Int = BackupPayload.currentSchemaVersion,
        exportedAt: Date = Date(),
        exercises: [Exercise],
        routines: [Routine],
        routineExercises: [RoutineExercise],
        workouts: [Workout],
        workoutExercises: [WorkoutExercise],
        workoutSets: [WorkoutSet],
        bodyweightEntries: [BodyweightEntry]? = nil,
        bodyweightPhotos: [BodyweightPhoto]? = nil,
        cardioSessions: [CardioSession]? = nil,
        gyms: [Gym]? = nil,
        foodItems: [FoodItem]? = nil,
        foodLogEntries: [FoodLogEntry]? = nil,
        savedMeals: [SavedMeal]? = nil,
        savedMealItems: [SavedMealItem]? = nil,
        dailyWaterLogs: [DailyWaterLog]? = nil,
        supplements: [Supplement]? = nil,
        supplementLogs: [SupplementLog]? = nil,
        bodyMeasurements: [BodyMeasurement]? = nil,
        readinessLogs: [ReadinessLog]? = nil,
        exerciseGymNotes: [ExerciseGymNote]? = nil,
        dayTemplates: [DayTemplate]? = nil,
        dayTemplateItems: [DayTemplateItem]? = nil,
        workoutHeartRateSamples: [WorkoutHeartRateSample]? = nil,
        saunaSessions: [SaunaSession]? = nil,
        embeddedMedia: [EmbeddedMediaFile]? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.exercises = exercises
        self.routines = routines
        self.routineExercises = routineExercises
        self.workouts = workouts
        self.workoutExercises = workoutExercises
        self.workoutSets = workoutSets
        self.bodyweightEntries = bodyweightEntries
        self.bodyweightPhotos = bodyweightPhotos
        self.cardioSessions = cardioSessions
        self.gyms = gyms
        self.foodItems = foodItems
        self.foodLogEntries = foodLogEntries
        self.savedMeals = savedMeals
        self.savedMealItems = savedMealItems
        self.dailyWaterLogs = dailyWaterLogs
        self.supplements = supplements
        self.supplementLogs = supplementLogs
        self.bodyMeasurements = bodyMeasurements
        self.readinessLogs = readinessLogs
        self.exerciseGymNotes = exerciseGymNotes
        self.dayTemplates = dayTemplates
        self.dayTemplateItems = dayTemplateItems
        self.workoutHeartRateSamples = workoutHeartRateSamples
        self.saunaSessions = saunaSessions
        self.embeddedMedia = embeddedMedia
    }
}

struct BackupSettings: Codable {
    var cardioPlans: [CardioPlan]?
    var cardioMaxHeartRate: Int?
    var nutritionGoals: NutritionGoals?
    var trainingWeek: TrainingWeekPlan?
}

struct BackupImportSummary: Equatable {
    let exerciseCount: Int
    let routineCount: Int
    let workoutCount: Int
    let mediaCount: Int
}

struct StrongTrackerBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let fileData = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = fileData
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
