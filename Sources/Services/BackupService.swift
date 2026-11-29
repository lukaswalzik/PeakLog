import Foundation

enum BackupService {
    private enum BackupError: LocalizedError {
        case unsupportedVersion(Int)
        case invalidPhoto
        case missingPhoto(String)

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let version):
                return "Diese PeakLog-Version kann das Backup-Format \(version) nicht lesen."
            case .invalidPhoto:
                return "Das Backup enthält ungültige oder unvollständige Fotodaten."
            case .missingPhoto(let filename):
                return "Das Foto \(filename) fehlt. Ein Export ohne Fotodateien ist weiterhin möglich."
            }
        }
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static func exportJSONData(
        from database: AppDatabase,
        settings: BackupSettings,
        includePhotos: Bool = false
    ) throws -> Data {
        var payload = try database.exportBackupPayload()
        payload.settings = settings
        if includePhotos {
            let exerciseFiles = try exportPhotos(payload.exercises.compactMap(\.imageFilename), from: .exercises)
            let progressFiles = try exportPhotos((payload.bodyweightPhotos ?? []).map(\.imageFilename), from: .bodyweight)
            payload.embeddedMedia = exerciseFiles + progressFiles
        }
        return try makeEncoder().encode(payload)
    }

    private static func exportPhotos(_ filenames: [String], from folder: MediaFolder) throws -> [EmbeddedMediaFile] {
        try Set(filenames).sorted().map { filename in
            guard isPhotoFilename(filename),
                  let data = MediaStorage.shared.loadRawData(filename: filename, in: folder) else {
                throw BackupError.missingPhoto(filename)
            }
            return EmbeddedMediaFile(folder: folder.rawValue, filename: filename, base64Data: data.base64EncodedString())
        }
    }

    static func decodePayload(from data: Data) throws -> BackupPayload {
        let payload = try makeDecoder().decode(BackupPayload.self, from: data)
        guard (1...BackupPayload.currentSchemaVersion).contains(payload.schemaVersion) else {
            throw BackupError.unsupportedVersion(payload.schemaVersion)
        }
        return payload
    }

    static func importPayload(_ backup: BackupPayload, into database: AppDatabase) throws -> BackupImportSummary {
        var payload = backup
        var restored: [MediaFolder: [String: String]] = [:]
        let exerciseFilenames = Set(payload.exercises.compactMap(\.imageFilename))
        let bodyweightFilenames = Set((payload.bodyweightPhotos ?? []).map(\.imageFilename))
        guard exerciseFilenames.allSatisfy(isPhotoFilename), bodyweightFilenames.allSatisfy(isPhotoFilename) else {
            throw BackupError.invalidPhoto
        }

        do {
            for media in payload.embeddedMedia ?? [] {
                guard let folder = MediaFolder(rawValue: media.folder),
                      (folder == .exercises ? exerciseFilenames : bodyweightFilenames).contains(media.filename),
                      let data = Data(base64Encoded: media.base64Data) else {
                    throw BackupError.invalidPhoto
                }
                // Earlier exports could include the same photo once for each record that used it.
                if restored[folder]?[media.filename] == nil {
                    let filename = try MediaStorage.shared.restoreImage(data, in: folder)
                    restored[folder, default: [:]][media.filename] = filename
                }
            }
            if payload.schemaVersion >= 11, payload.embeddedMedia != nil {
                guard restored[.exercises, default: [:]].count == exerciseFilenames.count,
                      restored[.bodyweight, default: [:]].count == bodyweightFilenames.count else {
                    throw BackupError.invalidPhoto
                }
            }
            payload.exercises = payload.exercises.map { exercise in
                var exercise = exercise
                if let filename = exercise.imageFilename {
                    exercise.imageFilename = restored[.exercises]?[filename] ?? filename
                }
                return exercise
            }
            payload.bodyweightPhotos = payload.bodyweightPhotos?.map { photo in
                var photo = photo
                photo.imageFilename = restored[.bodyweight]?[photo.imageFilename] ?? photo.imageFilename
                return photo
            }
            try database.importBackupPayload(payload)
        } catch {
            for (folder, filenames) in restored {
                for filename in filenames.values {
                    MediaStorage.shared.deleteImage(filename: filename, in: folder)
                }
            }
            throw error
        }

        return BackupImportSummary(
            exerciseCount: payload.exercises.count,
            routineCount: payload.routines.count,
            workoutCount: payload.workouts.count,
            mediaCount: restored.values.reduce(0) { $0 + $1.count }
        )
    }

    private static func isPhotoFilename(_ filename: String) -> Bool {
        !filename.isEmpty && filename != "." && filename != ".." &&
            !filename.contains("/") && !filename.contains("\\") && !filename.contains("\0")
    }

    static func defaultFilename(includePhotos: Bool = false, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let suffix = includePhotos ? "-Komplett-Mit-Fotos" : ""
        return "PeakLog-Backup\(suffix)-\(formatter.string(from: date)).json"
    }
}
