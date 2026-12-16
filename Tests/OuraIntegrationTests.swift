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
}
