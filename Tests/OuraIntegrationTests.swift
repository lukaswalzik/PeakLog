import Foundation
import OuraRingCore
import XCTest
@testable import StrongTracker

final class OuraIntegrationTests: XCTestCase {
    private var database: AppDatabase!

    override func setUpWithError() throws {
        try super.setUpWithError()
        database = AppDatabase.makeInMemory()
    }

    override func tearDownWithError() throws {
        database = nil
        try super.tearDownWithError()
    }

    func testCardioSessionSourcePersistsAndDecodesBackwardsCompatibly() throws {
        let now = Date(timeIntervalSince1970: 1_764_669_600)
        let manual = CardioSession(id: "manual-1", activityType: .running, startedAt: now, durationSeconds: 1800, source: .manual)
        let walk = CardioSession(id: "oura-aad-walk-1", activityType: .walking, startedAt: now.addingTimeInterval(3600), durationSeconds: 1200, source: .ouraAutoDetected)

        try database.saveCardioSession(manual)
        try database.saveCardioSession(walk)

        let loaded = try database.dbWriter.read { db in
            try AppDatabase.fetchCardioSessions(in: db)
        }
        let loadedManual = loaded.first { $0.id == "manual-1" }
        let loadedWalk = loaded.first { $0.id == "oura-aad-walk-1" }

        XCTAssertEqual(loadedManual?.source, .manual)
        XCTAssertEqual(loadedWalk?.source, .ouraAutoDetected)
        XCTAssertTrue(loadedWalk?.isAutoDetectedWalk == true)

        // Backwards compatibility: JSON payload without `source` decodes as `.manual`
        let legacyJSON = """
        {
          "id": "legacy-1",
          "activityType": "running",
          "startedAt": 1764669600,
          "durationSeconds": 1800
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(CardioSession.self, from: legacyJSON)
        XCTAssertEqual(decoded.source, .manual)
    }

    func testWalkOverlapFilterSuppressesStrengthCardioAndSaunaWithinTenMinutes() {
        let base = Date(timeIntervalSince1970: 1_764_669_600) // 10:00
        let startMin = Int(floor(base.timeIntervalSince1970 / 60.0))

        // Build 4 distinct 15-min walks on the same day:
        // 1) 10:00-10:15 -> overlaps Strength (09:30-10:05, within 10-min buffer)
        // 2) 12:00-12:15 -> overlaps Cardio (12:20-12:50, within 10-min buffer)
        // 3) 15:00-15:15 -> overlaps Sauna (14:30-15:05, within 10-min buffer)
        // 4) 18:00-18:15 -> NO overlap -> pending proposal!
        var samples: [ActivitySample] = []
        var stepsByMinute: [Int: Int] = [:]
        let walkStartOffsets = [0, 120, 300, 480] // minutes from 10:00

        for blockOffset in walkStartOffsets {
            for m in 0..<15 {
                let ts = base.addingTimeInterval(Double((blockOffset + m) * 60))
                samples.append(ActivitySample(timestamp: ts, met: 2.4, activeMinutes: 1.0))
                stepsByMinute[startMin + blockOffset + m] = 95
            }
        }

        let summary = DailyHealthSummary(
            id: DayKeyFormatter.string(from: base),
            date: Calendar.current.startOfDay(for: base),
            restingHeartRateBPM: 52,
            lowestHeartRateBPM: 49,
            averageHRVms: 60,
            averageSkinTempC: 36.2,
            skinTempDeviationC: 0.0,
            sleepDurationMinutes: 460,
            timeInBedMinutes: 490,
            sleepEfficiencyPercent: 93,
            bedtimeStart: nil,
            bedtimeEnd: nil,
            deepSleepMinutes: 90,
            remSleepMinutes: 100,
            lightSleepMinutes: 270,
            awakeSleepMinutes: 30,
            sleepEpochs: [],
            activityPoints: 50,
            activeMinutes: 60,
            sleepScore: 86,
            readinessScore: 85,
            activityScore: 84,
            heartRateSeries: [],
            nightlyHeartRateSeries: [],
            nightlyHRVSeries: [],
            activitySeries: samples,
            eventCount: 60,
            steps: 5700,
            hasStepMeasurements: true,
            stepsByEventMinute: stepsByMinute
        )

        let strength = WorkoutDetail(
            workout: Workout(
                id: "w-1",
                name: "Push A",
                startedAt: base.addingTimeInterval(-30 * 60),
                finishedAt: base.addingTimeInterval(5 * 60)
            ),
            gymName: nil,
            exercises: []
        )
        let cardio = CardioSession(
            id: "c-1",
            activityType: .running,
            startedAt: base.addingTimeInterval(140 * 60), // 12:20 (5 min after 12:15 walk end)
            durationSeconds: 1800
        )
        let sauna = SaunaSession(
            id: "s-1",
            startedAt: base.addingTimeInterval(270 * 60), // 14:30
            saunaType: .finnish,
            totalDurationMinutes: 35 // ends 15:05
        )

        let result = OuraWalkOverlapFilter.evaluate(
            summaries: [summary],
            workouts: [strength],
            cardioSessions: [cardio],
            saunaSessions: [sauna],
            dismissedIds: [],
            weightKg: 80.0,
            ageYears: 30,
            now: base.addingTimeInterval(9 * 3600)
        )

        XCTAssertEqual(result.suppressed.count, 3, "Walks overlapping Strength, Cardio, and Sauna within ±10 min must be suppressed")
        XCTAssertEqual(result.pending.count, 1, "Unrelated evening walk must remain pending")
        XCTAssertTrue(result.suppressed.contains { $0.overlapReason?.contains("Push A") == true })
        XCTAssertTrue(result.suppressed.contains { $0.overlapReason?.contains("Cardio") == true })
        XCTAssertTrue(result.suppressed.contains { $0.overlapReason?.contains("Sauna") == true })
    }

    func testUpsertOuraReadinessPreservesManualSorenessAndCustomNotes() throws {
        let day = "2026-12-02"
        let date = Date(timeIntervalSince1970: 1_764_669_600)

        let manual = ReadinessLog(
            dayKey: day,
            recordedAt: date,
            readinessScore: 70,
            sleepHours: 7.0,
            soreness: 4,
            notes: "Beine schwer nach Kniebeugen"
        )
        try database.saveReadinessLog(manual)

        try database.upsertOuraReadinessLog(
            dayKey: day,
            recordedAt: date,
            readinessScore: 84,
            sleepHours: 7.8,
            ouraNote: "Oura: HRV 62 ms · RHR 51 bpm"
        )

        let logs = try database.dbWriter.read { db in
            try AppDatabase.fetchReadinessLogs(in: db)
        }
        XCTAssertEqual(logs.count, 1)
        XCTAssertEqual(logs[0].readinessScore, 84)
        XCTAssertEqual(logs[0].sleepHours, 7.8, accuracy: 0.01)
        XCTAssertEqual(logs[0].soreness, 4, "Manual soreness must be preserved")
        XCTAssertEqual(logs[0].notes, "Beine schwer nach Kniebeugen", "Custom user notes must not be overwritten")
    }

    func testProgressEngineExcludesAutoDetectedWalksFromConsciousStats() {
        let now = Date()
        let walk = CardioSession(
            id: "oura-aad-1",
            activityType: .walking,
            startedAt: now,
            durationSeconds: 1800,
            source: .ouraAutoDetected
        )
        let summary = ProgressEngine.compute(
            workouts: [],
            cardioSessions: [walk],
            bodyweightEntries: [],
            now: now
        )
        XCTAssertEqual(summary.weeklyStreak, 0)
        XCTAssertEqual(summary.sessionsThisWeek, 0)
    }

    func testOuraRingCoreUsesFormulaSpecV142() {
        XCTAssertEqual(MetricsSpecEngine.algorithmVersion, "spec-v1.4.2")
    }

    func testDiagnosticSevenDayZipExportAndImportViaOuraRingManager() throws {
        let fm = FileManager.default
        let dirA = fm.temporaryDirectory.appendingPathComponent("PeakLogDiagA_\(UUID().uuidString)", isDirectory: true)
        let dirB = fm.temporaryDirectory.appendingPathComponent("PeakLogDiagB_\(UUID().uuidString)", isDirectory: true)
        let suiteA = "test.peaklog.diagA.\(UUID().uuidString)"
        let suiteB = "test.peaklog.diagB.\(UUID().uuidString)"
        let defaultsA = UserDefaults(suiteName: suiteA)!
        let defaultsB = UserDefaults(suiteName: suiteB)!
        defer {
            try? fm.removeItem(at: dirA)
            try? fm.removeItem(at: dirB)
            defaultsA.removePersistentDomain(forName: suiteA)
            defaultsB.removePersistentDomain(forName: suiteB)
        }

        let managerA = OuraRingManager(storageDirectory: dirA, userDefaults: defaultsA, enableBLE: false)
        // Truncate to whole seconds so Date <-> timeIntervalSince1970 binary round-trip is bit-exact (avoids 1-ULP refDate rounding).
        let now = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970))
        let oldUnix = UInt32(now.addingTimeInterval(-15 * 86400).timeIntervalSince1970)
        let b0 = UInt8(oldUnix & 0xFF)
        let b1 = UInt8((oldUnix >> 8) & 0xFF)
        let b2 = UInt8((oldUnix >> 16) & 0xFF)
        let b3 = UInt8((oldUnix >> 24) & 0xFF)
        let anchorBody = String(format: "%02X %02X %02X %02X", b0, b1, b2, b3)
        let baseDS: UInt32 = 1_000_000

        let oldAnchor = RawOuraEvent(
            receivedAt: now.addingTimeInterval(-15 * 86400),
            ringTimestamp: baseDS,
            tag: OuraEventDecoder.Tag.timeSync,
            rawHex: "42 08 00 00 00 00 \(anchorBody)",
            bodyHex: anchorBody,
            ringId: "RING-PEAKLOG"
        )
        let oldEvent = RawOuraEvent(
            receivedAt: now,
            ringTimestamp: baseDS + 2 * 86400 * 10,
            tag: 0x50,
            rawHex: "50 08 00 00 00 00 11 00 00 00",
            bodyHex: "11 00 00 00",
            ringId: "RING-PEAKLOG"
        )
        let recentEvent = RawOuraEvent(
            receivedAt: now,
            ringTimestamp: baseDS + 14 * 86400 * 10,
            tag: 0x50,
            rawHex: "50 08 00 00 00 00 22 00 00 00",
            bodyHex: "22 00 00 00",
            ringId: "RING-PEAKLOG"
        )

        try managerA.healthStore.appendEvents([oldAnchor, oldEvent, recentEvent])
        let zipURL = try XCTUnwrap(managerA.exportDiagnosticZip(days: 7))
        defer { try? fm.removeItem(at: zipURL) }

        let zipData = try Data(contentsOf: zipURL)
        XCTAssertTrue(ZipArchive.isZipData(zipData))
        let entries = try ZipArchive.extractEntries(from: zipData)
        XCTAssertNotNil(entries["raw_events_7d.obcbin"])
        XCTAssertNotNil(entries["metadata.json"])

        let managerB = OuraRingManager(storageDirectory: dirB, userDefaults: defaultsB, enableBLE: false)
        let summary = try managerB.importBackup(from: zipURL)
        // Must contain oldAnchor (always retained) + recentEvent, while excluding 13-day-old oldEvent
        XCTAssertEqual(summary.addedRawEvents, 2)
        XCTAssertTrue(summary.importedBinaryFormat)
        XCTAssertTrue(managerB.healthStore.rawEvents.contains(oldAnchor))
        XCTAssertTrue(managerB.healthStore.rawEvents.contains(recentEvent))
        XCTAssertFalse(managerB.healthStore.rawEvents.contains(oldEvent))
    }

    func testSharedAppGroupMigrationReconcilesPerAppPeripheralUUIDsAndReloads() throws {
        let fm = FileManager.default
        let groupDir = fm.temporaryDirectory.appendingPathComponent("PeakLogGroup_\(UUID().uuidString)", isDirectory: true)
        let peakDir = fm.temporaryDirectory.appendingPathComponent("PeakLogLegacy_\(UUID().uuidString)", isDirectory: true)
        let consoleDir = fm.temporaryDirectory.appendingPathComponent("ConsoleLegacy_\(UUID().uuidString)", isDirectory: true)
        let sharedSuite = "test.peaklog.shared.\(UUID().uuidString)"
        let peakSuite = "test.peaklog.legacyA.\(UUID().uuidString)"
        let consoleSuite = "test.peaklog.legacyB.\(UUID().uuidString)"
        let sharedDefaults = UserDefaults(suiteName: sharedSuite)!
        let peakDefaults = UserDefaults(suiteName: peakSuite)!
        let consoleDefaults = UserDefaults(suiteName: consoleSuite)!
        defer {
            try? fm.removeItem(at: groupDir)
            try? fm.removeItem(at: peakDir)
            try? fm.removeItem(at: consoleDir)
            sharedDefaults.removePersistentDomain(forName: sharedSuite)
            peakDefaults.removePersistentDomain(forName: peakSuite)
            consoleDefaults.removePersistentDomain(forName: consoleSuite)
        }
        try fm.createDirectory(at: groupDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: peakDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: consoleDir, withIntermediateDirectories: true)

        let now = Date(timeIntervalSince1970: 1_766_750_400)
        let evPeak1 = RawOuraEvent(
            receivedAt: now,
            ringTimestamp: 2_000_000,
            tag: 0x50,
            rawHex: "50 08 00 00 00 00 AA 00 00 00",
            bodyHex: "AA 00 00 00",
            ringId: "UUID-PEAKLOG"
        )
        let evConsoleDup = RawOuraEvent(
            receivedAt: now,
            ringTimestamp: 2_000_000,
            tag: 0x50,
            rawHex: "50 08 00 00 00 00 AA 00 00 00",
            bodyHex: "AA 00 00 00",
            ringId: "UUID-CONSOLE"
        )
        let evConsoleUnique = RawOuraEvent(
            receivedAt: now,
            ringTimestamp: 1_999_000,
            tag: 0x50,
            rawHex: "50 08 00 00 00 00 BB 00 00 00",
            bodyHex: "BB 00 00 00",
            ringId: "UUID-CONSOLE"
        )

        try RawEventBinaryStore.encode([evPeak1]).write(to: peakDir.appendingPathComponent("raw_events.obcbin"))
        try RawEventBinaryStore.encode([evConsoleDup, evConsoleUnique]).write(to: consoleDir.appendingPathComponent("raw_events.obcbin"))

        let storagePeak = OuraSharedStorage.resolveAndMigrate(
            legacyDirectory: peakDir,
            legacyDefaults: peakDefaults,
            customAppGroupContainerURL: groupDir,
            customSharedDefaults: sharedDefaults
        )
        let storePeak = HealthStore(fileURL: storagePeak.rawEventsURL, syncDefaults: storagePeak.sharedDefaults, loadAsync: false)
        XCTAssertEqual(storePeak.rawEvents.count, 1)

        let storageConsole = OuraSharedStorage.resolveAndMigrate(
            legacyDirectory: consoleDir,
            legacyDefaults: consoleDefaults,
            customAppGroupContainerURL: groupDir,
            customSharedDefaults: sharedDefaults
        )
        let storeConsole = HealthStore(
            fileURL: storageConsole.rawEventsURL,
            syncDefaults: storageConsole.sharedDefaults,
            loadAsync: false,
            pendingLegacyMergeURL: storageConsole.pendingLegacyRawEventsURL,
            onLegacyMerged: storageConsole.onLegacyRawEventsMerged
        )
        XCTAssertEqual(storeConsole.rawEvents.count, 2, "Duplicate packet under different per-app UUID must be deduplicated")
        XCTAssertEqual(Set(storeConsole.rawEvents.compactMap(\.ringId)), ["UUID-PEAKLOG"])

        // PeakLog foreground reload immediately picks up the merged event written by OuraBLEConsole
        XCTAssertTrue(storePeak.reloadFromDiskIfChanged(loadAsync: false))
        XCTAssertEqual(storePeak.rawEvents.count, 2)
    }
}
