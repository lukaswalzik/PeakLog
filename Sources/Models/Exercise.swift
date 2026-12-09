import Foundation
import GRDB
import SwiftUI

enum MuscleGroup: String, CaseIterable, Codable, Identifiable, Hashable, DatabaseValueConvertible {
    case chest
    case back
    case shoulders
    case legs
    case biceps
    case triceps
    case core
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chest: return "Brust"
        case .back: return "Rücken"
        case .shoulders: return "Schultern"
        case .legs: return "Beine"
        case .biceps: return "Bizeps"
        case .triceps: return "Trizeps"
        case .core: return "Core"
        case .other: return "Sonstiges"
        }
    }

    var accentColor: Color {
        switch self {
        case .chest: return .blue
        case .back: return .indigo
        case .shoulders: return .orange
        case .legs: return .green
        case .biceps: return .purple
        case .triceps: return .pink
        case .core: return .teal
        case .other: return .gray
        }
    }

    var systemImage: String {
        switch self {
        case .chest: return "figure.strengthtraining.traditional"
        case .back: return "figure.strengthtraining.functional"
        case .shoulders: return "dumbbell.fill"
        case .legs: return "figure.run"
        case .biceps: return "bolt.fill"
        case .triceps: return "flame.fill"
        case .core: return "figure.core.training"
        case .other: return "figure.flexibility"
        }
    }
}

enum Equipment: String, CaseIterable, Codable, Identifiable, Hashable, DatabaseValueConvertible {
    case barbell
    case dumbbell
    case machine
    case cable
    case bodyweight
    case kettlebell
    case other

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .barbell: return "Langhantel"
        case .dumbbell: return "Kurzhantel"
        case .machine: return "Maschine"
        case .cable: return "Kabelzug"
        case .bodyweight: return "Körpergewicht"
        case .kettlebell: return "Kettlebell"
        case .other: return "Sonstiges"
        }
    }
}

struct Exercise: Identifiable, Equatable, Hashable, Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "exercises"

    var id: String
    var name: String
    var muscleGroup: MuscleGroup
    var equipment: Equipment
    var defaultRestSeconds: Int
    var isCustom: Bool
    var isArchived: Bool
    var isPerSide: Bool
    var notes: String?
    var imageFilename: String?
    var createdAt: Date

    /// Multiplier applied when computing moved volume (2.0 for unilateral / per-side weights, 1.0 otherwise).
    var volumeMultiplier: Double {
        isPerSide ? 2.0 : 1.0
    }

    enum CodingKeys: String, CodingKey {
        case id, name, muscleGroup, equipment, defaultRestSeconds
        case isCustom, isArchived, isPerSide, notes, imageFilename, createdAt
    }

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let name = Column(CodingKeys.name)
        static let muscleGroup = Column(CodingKeys.muscleGroup)
        static let equipment = Column(CodingKeys.equipment)
        static let defaultRestSeconds = Column(CodingKeys.defaultRestSeconds)
        static let isCustom = Column(CodingKeys.isCustom)
        static let isArchived = Column(CodingKeys.isArchived)
        static let isPerSide = Column(CodingKeys.isPerSide)
        static let notes = Column(CodingKeys.notes)
        static let imageFilename = Column(CodingKeys.imageFilename)
        static let createdAt = Column(CodingKeys.createdAt)
    }

    init(
        id: String = UUID().uuidString,
        name: String,
        muscleGroup: MuscleGroup,
        equipment: Equipment,
        defaultRestSeconds: Int = 90,
        isCustom: Bool = true,
        isArchived: Bool = false,
        isPerSide: Bool = false,
        notes: String? = nil,
        imageFilename: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.muscleGroup = muscleGroup
        self.equipment = equipment
        self.defaultRestSeconds = defaultRestSeconds
        self.isCustom = isCustom
        self.isArchived = isArchived
        self.isPerSide = isPerSide
        self.notes = notes
        self.imageFilename = imageFilename
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        muscleGroup = try c.decode(MuscleGroup.self, forKey: .muscleGroup)
        equipment = try c.decode(Equipment.self, forKey: .equipment)
        defaultRestSeconds = try c.decode(Int.self, forKey: .defaultRestSeconds)
        isCustom = try c.decode(Bool.self, forKey: .isCustom)
        isArchived = try c.decode(Bool.self, forKey: .isArchived)
        if let storedFlag = try c.decodeIfPresent(Bool.self, forKey: .isPerSide) {
            isPerSide = storedFlag
        } else {
            isPerSide = isCustom
                ? Self.isLikelyPerSide(name: name, equipment: equipment)
                : SeedData.defaultPerSideExerciseIds.contains(id)
        }
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        imageFilename = try c.decodeIfPresent(String.self, forKey: .imageFilename)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
    }

    /// Heuristic for auto-detecting unilateral or dual-dumbbell exercises where users log the weight per side/hand.
    static func isLikelyPerSide(name: String, equipment: Equipment) -> Bool {
        let lower = name.lowercased()
        let explicitUnilateralKeywords = [
            "einarmig", "einbeinig", "single arm", "single-arm", "one arm", "one-arm",
            "single leg", "single-leg", "unilateral", "pro seite", "per side",
            "split squat", "bulgarian", "ausfallschritt", "lunge",
            "konzentrationscurl", "concentration curl", "kickback",
            "woodchopper", "bayesian"
        ]
        if explicitUnilateralKeywords.contains(where: { lower.contains($0) }) {
            return true
        }
        if equipment == .dumbbell {
            let singleDumbbellKeywords = [
                "goblet", "überzug", "überzüge", "pullover", "überkopf", "overhead triceps"
            ]
            return !singleDumbbellKeywords.contains(where: { lower.contains($0) })
        }
        return false
    }
}
