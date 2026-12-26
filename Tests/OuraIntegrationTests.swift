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

    func testOuraRingCoreUsesFormulaSpecV143() {
        XCTAssertEqual(MetricsSpecEngine.algorithmVersion, "spec-v1.4.3")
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

    func testUntrimmed0x5ADirectCommitBedUnlocksSleepScoreWithLargeTrailingPad() throws {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let nightStart = Date(timeIntervalSince1970: 1_797_917_640) // 2026-12-22 06:34 CET
        let baseRingDS: UInt32 = 17_000_000
        let baseUnix = UInt32(nightStart.timeIntervalSince1970)

        func le32(_ value: UInt32) -> [UInt8] {
            [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
        }
        func makeEvent(ringDS: UInt32, tag: UInt8, body: [UInt8], at date: Date) -> RawOuraEvent {
            var frame: [UInt8] = [tag, UInt8(body.count + 4)]
            frame.append(contentsOf: le32(ringDS))
            frame.append(contentsOf: body)
            return RawOuraEvent(
                receivedAt: date,
                ringTimestamp: ringDS,
                tag: tag,
                rawHex: frame.map { String(format: "%02X", $0) }.joined(separator: " "),
                bodyHex: body.map { String(format: "%02X", $0) }.joined(separator: " "),
                ringId: "RING-PEAKLOG"
            )
        }

        let bedDurationSec: UInt32 = 498 * 60
        let bedEndDS = baseRingDS + bedDurationSec * 10
        let commitDS = bedEndDS + 300
        let commitDate = nightStart.addingTimeInterval(Double(bedDurationSec) + 30)

        var events: [RawOuraEvent] = [
            makeEvent(ringDS: baseRingDS, tag: OuraEventDecoder.Tag.timeSync, body: le32(baseUnix), at: nightStart),
            makeEvent(ringDS: commitDS, tag: OuraEventDecoder.Tag.bedtimePeriod, body: le32(baseRingDS) + le32(bedEndDS), at: commitDate)
        ]

        // 19 pages = 494 min raw; last 3 pages (78 min = 15.8% > 12%) are trailing 0xFF pad
        for page in 0..<19 {
            let fill: UInt8 = page < 6 ? 0x55 : (page < 10 ? 0x00 : (page < 16 ? 0xAA : 0xFF))
            events.append(
                makeEvent(
                    ringDS: commitDS + 10 + UInt32(page),
                    tag: OuraEventDecoder.Tag.sleepPhaseData,
                    body: [UInt8(page)] + Array(repeating: fill, count: 13),
                    at: commitDate.addingTimeInterval(Double(page + 1))
                )
            )
        }

        let evals = MetricsSpecEngine.evaluateRawEvents(
            events,
            timeZone: berlin,
            referenceNow: commitDate.addingTimeInterval(3600)
        )
        let day = try XCTUnwrap(evals.first)
        XCTAssertTrue(day.sleepResult.hasVerifiedSessionBounds)
        XCTAssertNotNil(day.sleepResult.displayScore)
        XCTAssertEqual(day.sleepResult.tstMinutes, 416.0, accuracy: 2.0)
    }

    func testRingStartClockJumpIsolatesPreAndPostRebootActivity() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let preTime = Date(timeIntervalSince1970: 1_798_059_120) // 2026-12-23 21:52 CET
        let postTime = preTime.addingTimeInterval(39.3 * 3600.0) // 2026-12-25 ~13:10 CET
        let syncReceivedAt = postTime.addingTimeInterval(600)
        let sharedRTS: UInt32 = 18_852_495

        func le32(_ value: UInt32) -> [UInt8] {
            [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
        }
        func makeEvent(ringDS: UInt32, tag: UInt8, body: [UInt8]) -> RawOuraEvent {
            var frame: [UInt8] = [tag, UInt8(body.count + 4)]
            frame.append(contentsOf: le32(ringDS))
            frame.append(contentsOf: body)
            return RawOuraEvent(
                receivedAt: syncReceivedAt,
                ringTimestamp: ringDS,
                tag: tag,
                rawHex: frame.map { String(format: "%02X", $0) }.joined(separator: " "),
                bodyHex: body.map { String(format: "%02X", $0) }.joined(separator: " "),
                ringId: "RING-PEAKLOG"
            )
        }

        let events: [RawOuraEvent] = [
            makeEvent(ringDS: sharedRTS - 600, tag: OuraEventDecoder.Tag.timeSync, body: le32(UInt32(preTime.timeIntervalSince1970 - 60))),
            makeEvent(ringDS: sharedRTS - 100, tag: OuraEventDecoder.Tag.activityInfo, body: [12, 25, 25, 25, 25]),
            makeEvent(ringDS: sharedRTS, tag: OuraEventDecoder.Tag.ringStart, body: [0x01, 0x00, 0x00, 0x00]),
            makeEvent(ringDS: sharedRTS + 100, tag: OuraEventDecoder.Tag.timeSync, body: le32(UInt32(postTime.timeIntervalSince1970 + 10))),
            makeEvent(ringDS: sharedRTS + 700, tag: OuraEventDecoder.Tag.activityInfo, body: [34, 30, 30, 30, 30])
        ]

        let extracted = OuraEventDecoder.extractSessionInputs(from: events, timeZone: berlin, referenceNow: syncReceivedAt)
        XCTAssertEqual(extracted.activityByDay["2026-12-23"]?.steps, 12)
        XCTAssertEqual(extracted.activityByDay["2026-12-25"]?.steps, 34)
    }

    func testUnflagged0x60RestlessNightUses15PercentDiscardCeiling() {
        let start = Date(timeIntervalSince1970: 1_797_730_000)
        let end = start.addingTimeInterval(360 * 60)
        let sleepEpochs = (0..<720).map { idx in
            SleepEpoch(
                timestamp: start.addingTimeInterval(Double(idx) * 30.0),
                stage: .light,
                durationSeconds: 30,
                resolution: .fourPhase30s,
                sourceId: "0x5A"
            )
        }

        // Default strict 5% contract must stay untouched
        let strictQC = IBIAnalyzer.evaluateBlockQuality(
            rawSlotCountN: 340,
            discardedSlotCountD: 34,
            validIntervalSeconds: 265.0,
            validPairCountK: 260
        )
        XCTAssertFalse(strictQC.isValid)

        var slots: [RawIBISlot] = []
        var globalSlot = 0
        for blockIdx in 0..<60 {
            let blockStart = start.addingTimeInterval(Double(blockIdx * 300) + 1.0)
            var t = blockStart
            for beatIdx in 0..<360 {
                let isOutlier = (beatIdx % 10 == 5)
                let ibiMs: Int = isOutlier ? 1200 : (beatIdx % 2 == 0 ? 790 : 810)
                t = t.addingTimeInterval(Double(ibiMs) / 1000.0)
                if t >= blockStart.addingTimeInterval(298.0) { break }
                slots.append(
                    RawIBISlot(
                        slotIndex: globalSlot,
                        ibiMs: ibiMs,
                        deviceQualityValid: nil,
                        rawQualityCode: nil,
                        endTimestamp: t,
                        sequenceId: "seq-\(blockIdx)",
                        source: .ibiAmplitude0x60,
                        hasVerifiedQualitySemantics: false,
                        hasVerifiedTiming: true,
                        timeResolutionMs: 1.0
                    )
                )
                globalSlot += 1
            }
        }

        let result = IBIAnalyzer.evaluateNightFromRawSlots(
            sessionStart: start,
            sessionEnd: end,
            sleepEpochs: sleepEpochs,
            rawSlots: slots,
            source: .ibiAmplitude0x60,
            sourceVersionTag: "0x60",
            requiresDeviceQuality: false
        )
        XCTAssertTrue(result.isQualifiedForBaselines)
        XCTAssertNotNil(result.medianRMSSDMs)
        XCTAssertTrue(result.allThirdsCovered)
    }

    func testNapMinimum15MinConfirmDismissScoreBoostAndSharedPersistence() throws {
        let utc = TimeZone(secondsFromGMT: 0)!
        let mainStart = Date(timeIntervalSince1970: 1_797_811_200)
        let mainEnd = mainStart.addingTimeInterval(330 * 60) // 5h30m

        func makeEpochs(from start: Date, minutes: Int) -> [SleepEpoch] {
            (0..<(minutes * 2)).map { idx in
                SleepEpoch(
                    timestamp: start.addingTimeInterval(Double(idx) * 30.0),
                    stage: .light,
                    durationSeconds: 30,
                    resolution: .fourPhase30s,
                    sourceId: "0x5A"
                )
            }
        }

        let mainSession = SleepSessionInput(
            sessionId: "main-1",
            start: mainStart,
            end: mainEnd,
            timeZone: utc,
            epochs: makeEpochs(from: mainStart, minutes: 330),
            hasVerifiedSessionBounds: true,
            hasConfirmedBedtime: false,
            confirmedBedtimeStart: nil,
            confirmedBedtimeEnd: nil,
            isExplicitMainSleep: true,
            isExplicitNap: false,
            isTruncated: false,
            stageSourceTag: "oura_30s_4phase",
            hrSourceTag: nil,
            preSleepQuietMinuteHRs: nil,
            rawIBISlotsBySource: [:],
            verifiedRingRMSSDBlocks: [],
            hr30sSamples: [],
            verified5MinHRBlocks: [],
            temperatureSamples: [],
            respiration30sSamples: [],
            explicitSessionTags: nil,
            descriptiveHRSeries: [],
            descriptiveHRVSeries: [],
            descriptiveSkinTempC: nil,
            ringId: "RING-PEAKLOG"
        )
        let shortNapStart = mainEnd.addingTimeInterval(3 * 3600)
        let shortNap = SleepSessionInput(
            sessionId: "nap-short",
            start: shortNapStart,
            end: shortNapStart.addingTimeInterval(8 * 60),
            timeZone: utc,
            epochs: makeEpochs(from: shortNapStart, minutes: 8),
            hasVerifiedSessionBounds: true,
            hasConfirmedBedtime: false,
            confirmedBedtimeStart: nil,
            confirmedBedtimeEnd: nil,
            isExplicitMainSleep: false,
            isExplicitNap: true,
            isTruncated: false,
            stageSourceTag: "oura_30s_4phase",
            hrSourceTag: nil,
            preSleepQuietMinuteHRs: nil,
            rawIBISlotsBySource: [:],
            verifiedRingRMSSDBlocks: [],
            hr30sSamples: [],
            verified5MinHRBlocks: [],
            temperatureSamples: [],
            respiration30sSamples: [],
            explicitSessionTags: nil,
            descriptiveHRSeries: [],
            descriptiveHRVSeries: [],
            descriptiveSkinTempC: nil,
            ringId: "RING-PEAKLOG"
        )
        let realNapStart = mainEnd.addingTimeInterval(5 * 3600)
        let realNap = SleepSessionInput(
            sessionId: "nap-real",
            start: realNapStart,
            end: realNapStart.addingTimeInterval(45 * 60),
            timeZone: utc,
            epochs: makeEpochs(from: realNapStart, minutes: 45),
            hasVerifiedSessionBounds: true,
            hasConfirmedBedtime: false,
            confirmedBedtimeStart: nil,
            confirmedBedtimeEnd: nil,
            isExplicitMainSleep: false,
            isExplicitNap: true,
            isTruncated: false,
            stageSourceTag: "oura_30s_4phase",
            hrSourceTag: nil,
            preSleepQuietMinuteHRs: nil,
            rawIBISlotsBySource: [:],
            verifiedRingRMSSDBlocks: [],
            hr30sSamples: [],
            verified5MinHRBlocks: [],
            temperatureSamples: [],
            respiration30sSamples: [],
            explicitSessionTags: nil,
            descriptiveHRSeries: [],
            descriptiveHRVSeries: [],
            descriptiveSkinTempC: nil,
            ringId: "RING-PEAKLOG"
        )

        let pendingEval = try XCTUnwrap(
            MetricsSpecEngine.evaluateSessions(sessions: [mainSession, shortNap, realNap], sleepGoalHours: 8.0, timeZone: utc).first
        )
        XCTAssertEqual(pendingEval.naps.count, 1)
        XCTAssertEqual(pendingEval.naps[0].decision, .pending)
        let baseScore = try XCTUnwrap(pendingEval.sleepResult.displayScore)

        let napKey = pendingEval.naps[0].napKey
        let confirmedEval = try XCTUnwrap(
            MetricsSpecEngine.evaluateSessions(
                sessions: [mainSession, shortNap, realNap],
                napDecisions: [napKey: .confirmed],
                sleepGoalHours: 8.0,
                timeZone: utc
            ).first
        )
        XCTAssertEqual(confirmedEval.naps[0].decision, .confirmed)
        XCTAssertEqual(confirmedEval.confirmedNapSleepMinutes, 45)
        XCTAssertGreaterThan(try XCTUnwrap(confirmedEval.sleepResult.displayScore), baseScore)

        let dismissedEval = try XCTUnwrap(
            MetricsSpecEngine.evaluateSessions(
                sessions: [mainSession, shortNap, realNap],
                napDecisions: [napKey: .dismissed],
                sleepGoalHours: 8.0,
                timeZone: utc
            ).first
        )
        XCTAssertTrue(dismissedEval.naps.isEmpty)

        // Verify shared defaults persistence across two HealthStore instances
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("PeakLogNapShare_\(UUID().uuidString)", isDirectory: true)
        let suite = "test.peaklog.napshare.\(UUID().uuidString)"
        let sharedDefaults = UserDefaults(suiteName: suite)!
        defer {
            try? fm.removeItem(at: dir)
            sharedDefaults.removePersistentDomain(forName: suite)
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let binURL = dir.appendingPathComponent("raw_events.obcbin")

        let storeA = HealthStore(fileURL: binURL, syncDefaults: sharedDefaults, loadAsync: false)
        let storeB = HealthStore(fileURL: binURL, syncDefaults: sharedDefaults, loadAsync: false)
        storeA.setNapDecision(.confirmed, for: napKey, immediate: true)
        XCTAssertEqual(storeA.napDecisions[napKey], .confirmed)
        XCTAssertTrue(storeB.reloadFromDiskIfChanged(loadAsync: false))
        XCTAssertEqual(storeB.napDecisions[napKey], .confirmed)
    }
}
