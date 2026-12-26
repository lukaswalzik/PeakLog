import Combine
import Foundation
import OuraRingCore
import UIKit

/// Snapshot of a calendar day's Oura recovery context shown on Strength/Cardio workout details.
struct OuraDayWorkoutContext: Equatable {
    let dayKey: String
    let readinessScore: Int?
    let sleepScore: Int?
    let sleepDurationMinutes: Int?
    let averageHRVms: Double?
    let restingHeartRateBPM: Double?
    let skinTempDeviationC: Double?
    let steps: Int?
    let activeCalories: Int?
    let warningLevel: EarlyWarningLevel?
}

/// An automatically detected Oura walk/activity bout evaluated against PeakLog workouts.
struct OuraWalkProposal: Identifiable, Equatable {
    let dayKey: String
    let workout: DetectedWorkout
    /// Non-nil when an existing PeakLog Strength, Cardio, or Sauna session overlaps within ±10 minutes.
    let overlapReason: String?

    var id: String { workout.id }
    var isSuppressed: Bool { overlapReason != nil }
}

/// Pure, unit-testable overlap & proposal filter for Oura AAD bouts against PeakLog sessions.
enum OuraWalkOverlapFilter {
    static let defaultOverlapBufferSeconds: TimeInterval = 10 * 60

    static func evaluate(
        summaries: [DailyHealthSummary],
        workouts: [WorkoutDetail],
        cardioSessions: [CardioSession],
        saunaSessions: [SaunaSession],
        dismissedIds: Set<String>,
        weightKg: Double,
        ageYears: Int,
        overlapBufferSeconds: TimeInterval = defaultOverlapBufferSeconds,
        lookbackDays: Int = 7,
        now: Date = Date()
    ) -> (pending: [OuraWalkProposal], suppressed: [OuraWalkProposal]) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -max(1, lookbackDays), to: now) ?? now
        let confirmedCardioIds = Set(cardioSessions.map(\.id))

        // Precompute buffered PeakLog intervals
        let strengthWindows: [(interval: DateInterval, label: String)] = workouts.compactMap { detail in
            let start = detail.workout.startedAt
            let rawEnd = detail.workout.finishedAt ?? start.addingTimeInterval(3600)
            let end = max(rawEnd, start.addingTimeInterval(600))
            let buffered = DateInterval(
                start: start.addingTimeInterval(-overlapBufferSeconds),
                end: end.addingTimeInterval(overlapBufferSeconds)
            )
            return (buffered, "Krafttraining: \(detail.workout.name)")
        }

        let cardioWindows: [(interval: DateInterval, label: String)] = cardioSessions.map { session in
            let start = session.startedAt
            let end = start.addingTimeInterval(TimeInterval(max(60, session.durationSeconds)))
            let buffered = DateInterval(
                start: start.addingTimeInterval(-overlapBufferSeconds),
                end: end.addingTimeInterval(overlapBufferSeconds)
            )
            return (buffered, "Cardio: \(session.activityType.displayName)")
        }

        let saunaWindows: [(interval: DateInterval, label: String)] = saunaSessions.map { session in
            let start = session.startedAt
            let end = start.addingTimeInterval(TimeInterval(max(10, session.totalDurationMinutes) * 60))
            let buffered = DateInterval(
                start: start.addingTimeInterval(-overlapBufferSeconds),
                end: end.addingTimeInterval(overlapBufferSeconds)
            )
            return (buffered, "Sauna: \(session.saunaType.shortName)")
        }

        var pending: [OuraWalkProposal] = []
        var suppressed: [OuraWalkProposal] = []

        let recentSummaries = summaries
            .filter { $0.date >= Calendar.current.startOfDay(for: cutoff) }
            .sorted { $0.date > $1.date }

        for summary in recentSummaries {
            let detected = summary.detectedWorkouts(weightKg: weightKg, ageYears: ageYears)
                .sorted { $0.start > $1.start }

            for bout in detected {
                let confirmedId = "oura-aad-\(bout.id)"
                if dismissedIds.contains(bout.id) || confirmedCardioIds.contains(confirmedId) {
                    continue
                }

                let boutInterval = DateInterval(start: bout.start, end: max(bout.end, bout.start.addingTimeInterval(60)))
                let overlap: String? = {
                    if let match = strengthWindows.first(where: { $0.interval.intersects(boutInterval) }) {
                        return "Abgedeckt durch \(match.label)"
                    }
                    if let match = cardioWindows.first(where: { $0.interval.intersects(boutInterval) }) {
                        return "Abgedeckt durch \(match.label)"
                    }
                    if let match = saunaWindows.first(where: { $0.interval.intersects(boutInterval) }) {
                        return "Abgedeckt durch \(match.label)"
                    }
                    return nil
                }()

                let proposal = OuraWalkProposal(dayKey: summary.id, workout: bout, overlapReason: overlap)
                if proposal.isSuppressed {
                    suppressed.append(proposal)
                } else {
                    pending.append(proposal)
                }
            }
        }

        return (pending, suppressed)
    }
}

/// Central PeakLog coordinator wrapping `OuraRingCore` (100% local BLE sync, Formula Spec v1.4.2,
/// `.obcbin` / JSON backup migration, battery-friendly foreground cooldown sync, cross-source HealthKit guard,
/// and AAD walk proposals with PeakLog workout overlap suppression).
final class OuraRingManager: ObservableObject {
    private static let autoSyncDefaultsKey = "peaklog.oura.auto_sync_on_launch.v1"
    private static let dismissedAADDefaultsKey = "peaklog.oura.dismissed_aad_ids.v1"
    static let autoSyncCooldownSeconds: TimeInterval = 30 * 60

    // MARK: - Owned OuraRingCore Stack

    let profileStore: UserProfileStore
    let tagStore: TagStore
    let ringRegistry: RingRegistryStore
    let sharedRingSyncStore: SharedRingSyncStore
    let healthStore: HealthStore
    let healthKitManager: HealthKitManager
    let bleManager: OuraBLEManager
    let isSharedAppGroupActive: Bool

    // MARK: - Published PeakLog State

    @Published var autoSyncOnLaunchEnabled: Bool {
        didSet {
            userDefaults.set(autoSyncOnLaunchEnabled, forKey: Self.autoSyncDefaultsKey)
        }
    }

    @Published private(set) var pendingWalkProposals: [OuraWalkProposal] = []
    @Published private(set) var suppressedWalkProposals: [OuraWalkProposal] = []
    @Published private(set) var dismissedProposalIds: Set<String>
    @Published var lastImportMessage: String?

    // MARK: - Private Wiring

    private let userDefaults: UserDefaults
    private weak var wellnessStore: WellnessStore?
    private weak var historyStore: HistoryStore?
    private weak var cardioStore: CardioStore?
    private weak var bodyweightStore: BodyweightStore?
    private weak var nutritionStore: NutritionStore?

    private var cancellables: Set<AnyCancellable> = []
    private var foregroundObserver: NSObjectProtocol?
    private var lastAutoSyncAttemptAt: Date?
    private var isBound: Bool = false

    // MARK: - Lifecycle

    init(storageDirectory: URL? = nil, userDefaults: UserDefaults = .standard, enableBLE: Bool = true) {
        self.userDefaults = userDefaults

        if userDefaults.object(forKey: Self.autoSyncDefaultsKey) == nil {
            self.autoSyncOnLaunchEnabled = true
        } else {
            self.autoSyncOnLaunchEnabled = userDefaults.bool(forKey: Self.autoSyncDefaultsKey)
        }
        self.dismissedProposalIds = Set(userDefaults.stringArray(forKey: Self.dismissedAADDefaultsKey) ?? [])

        let resolvedStorage: ResolvedOuraStorage
        if let custom = storageDirectory {
            try? FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
            resolvedStorage = ResolvedOuraStorage(
                directory: custom,
                sharedDefaults: userDefaults,
                isSharedAppGroup: false,
                rawEventsURL: custom.appendingPathComponent("raw_events.obcbin"),
                tagsURL: custom.appendingPathComponent("daily_tags.json"),
                sharedRingSyncURL: custom.appendingPathComponent("shared_ring_sync.json"),
                localRingsURL: custom.appendingPathComponent("known_rings.json"),
                pendingLegacyRawEventsURL: nil,
                onLegacyRawEventsMerged: nil
            )
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            let legacyDir = docs.appendingPathComponent("OuraRing", isDirectory: true)
            resolvedStorage = OuraSharedStorage.resolveAndMigrate(
                legacyDirectory: legacyDir,
                legacyDefaults: userDefaults
            )
        }

        self.isSharedAppGroupActive = resolvedStorage.isSharedAppGroup
        let sharedSync = SharedRingSyncStore(fileURL: resolvedStorage.sharedRingSyncURL)
        let profile = UserProfileStore(userDefaults: resolvedStorage.sharedDefaults)
        let tags = TagStore(fileURL: resolvedStorage.tagsURL, userDefaults: resolvedStorage.sharedDefaults)
        let registry = RingRegistryStore(fileURL: resolvedStorage.localRingsURL)
        let store = HealthStore(
            sleepGoalMinutes: profile.sleepGoalMinutes,
            initialTagsByDay: tags.entriesByDay.mapValues(\.tags),
            activityProfile: profile.activityScoreProfile,
            fileURL: resolvedStorage.rawEventsURL,
            syncDefaults: resolvedStorage.sharedDefaults,
            loadAsync: enableBLE,
            pendingLegacyMergeURL: resolvedStorage.pendingLegacyRawEventsURL,
            onLegacyMerged: resolvedStorage.onLegacyRawEventsMerged
        )
        // HealthKit export toggles stay per-app so PeakLog and OuraBLEConsole never accidentally both export.
        let hk = HealthKitManager(userDefaults: userDefaults)
        // PeakLog uses NO background BLE (battery-first): no restoreIdentifier, no blind auto-connect on power-on,
        // and power-saver auto-disconnect after 1.5s enabled by default.
        let ble = OuraBLEManager(
            healthStore: store,
            ringRegistry: registry,
            profileStore: profile,
            healthKitManager: hk,
            notificationManager: nil,
            restoreIdentifier: nil,
            autoConnectOnPowerOn: false,
            defaultPowerSaverDisconnect: true,
            sharedDefaults: resolvedStorage.sharedDefaults,
            sharedRingSyncStore: sharedSync
        )

        self.profileStore = profile
        self.tagStore = tags
        self.ringRegistry = registry
        self.sharedRingSyncStore = sharedSync
        self.healthStore = store
        self.healthKitManager = hk
        self.bleManager = ble

        setupCoreObservations(enableForegroundAutoSync: enableBLE)
    }

    deinit {
        if let obs = foregroundObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - PeakLog Store Binding

    func bind(
        wellnessStore: WellnessStore,
        historyStore: HistoryStore,
        cardioStore: CardioStore,
        bodyweightStore: BodyweightStore,
        nutritionStore: NutritionStore
    ) {
        self.wellnessStore = wellnessStore
        self.historyStore = historyStore
        self.cardioStore = cardioStore
        self.bodyweightStore = bodyweightStore
        self.nutritionStore = nutritionStore
        self.isBound = true

        // Sync PeakLog bodyweight & age into OuraRingCore profile automatically
        syncProfileFromPeakLog()

        bodyweightStore.$entries
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncProfileFromPeakLog() }
            .store(in: &cancellables)

        nutritionStore.$goals
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncProfileFromPeakLog() }
            .store(in: &cancellables)

        // Recompute AAD overlap proposals whenever PeakLog sessions change
        historyStore.$completedWorkouts
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recomputeWalkProposals() }
            .store(in: &cancellables)

        cardioStore.$sessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recomputeWalkProposals() }
            .store(in: &cancellables)

        wellnessStore.$saunaSessions
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recomputeWalkProposals() }
            .store(in: &cancellables)

        mirrorEvaluationsToReadinessLogs()
        recomputeWalkProposals()
    }

    private func setupCoreObservations(enableForegroundAutoSync: Bool) {
        // Forward core state changes so views observing OuraRingManager update smoothly
        healthStore.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        bleManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        ringRegistry.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        healthKitManager.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        profileStore.$sleepGoalHours
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.healthStore.updateSleepGoalMinutes(
                    self.profileStore.sleepGoalMinutes,
                    activityProfile: self.profileStore.activityScoreProfile
                )
            }
            .store(in: &cancellables)

        profileStore.objectWillChange
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.healthStore.updateActivityProfile(self.profileStore.activityScoreProfile)
                self.recomputeWalkProposals()
            }
            .store(in: &cancellables)

        tagStore.$entriesByDay
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] entries in
                self?.healthStore.updateTags(from: entries)
            }
            .store(in: &cancellables)

        healthStore.$nightEvaluations
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.mirrorEvaluationsToReadinessLogs()
                self?.recomputeWalkProposals()
            }
            .store(in: &cancellables)

        if enableForegroundAutoSync {
            healthStore.$isLoadingFromDisk
                .removeDuplicates()
                .filter { !$0 }
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.triggerAutoSyncIfNeeded()
                }
                .store(in: &cancellables)

            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refreshFromSharedStorage()
                self?.triggerAutoSyncIfNeeded()
            }
        }
    }

    /// Reloads raw events, sync timestamps, confirmed bedtimes, tags, and ring cursors written by `OuraBLEConsole`
    /// when both apps share the same TrollStore App Group container.
    func refreshFromSharedStorage() {
        bleManager.refreshFromSharedStorage()
        if tagStore.reloadFromDiskIfChanged() {
            healthStore.updateTags(from: tagStore.entriesByDay)
        }
        if healthStore.reloadFromDiskIfChanged() {
            mirrorEvaluationsToReadinessLogs()
            recomputeWalkProposals()
        }
    }

    // MARK: - Computed Summaries

    var latestEvaluation: NightEvaluation? {
        healthStore.latestEvaluation
    }

    var latestSummary: DailyHealthSummary? {
        healthStore.latestSummary
    }

    var hasAnyRingOrData: Bool {
        !healthStore.dailySummaries.isEmpty || !ringRegistry.rings.isEmpty || bleManager.hasSavedPeripheral
    }

    var needsDeloadHint: Bool {
        let lastThree = healthStore.dailySummaries.suffix(3).compactMap(\.readinessScore)
        return lastThree.count == 3 && lastThree.allSatisfy { $0 < 65 }
    }

    var latestBatteryPercent: Int? {
        bleManager.batteryPercent ?? ringRegistry.rings.compactMap(\.lastBatteryPercent).first
    }

    /// Returns true if a CardioSession should be exported as an Apple Health workout.
    /// Confirmed Oura auto-detected walks are skipped when Oura daily Steps or Active Calories
    /// are exported to Apple Health, avoiding double-counting.
    func shouldExportCardioSessionToHealthKit(_ session: CardioSession) -> Bool {
        if session.isAutoDetectedWalk && (healthKitManager.exportSteps || healthKitManager.exportActiveCalories) {
            return false
        }
        return true
    }

    // MARK: - Battery-Friendly Foreground Sync (30-Min Cooldown)

    func triggerAutoSyncIfNeeded(now: Date = Date()) {
        guard autoSyncOnLaunchEnabled else { return }
        guard !healthStore.isLoadingFromDisk else { return }
        guard !bleManager.isSyncing else { return }
        guard bleManager.hasSavedPeripheral && bleManager.isAuthKeyValid else { return }

        if let lastSync = healthStore.lastSyncDate,
           now.timeIntervalSince(lastSync) < Self.autoSyncCooldownSeconds {
            return
        }
        if let lastAttempt = lastAutoSyncAttemptAt,
           now.timeIntervalSince(lastAttempt) < 5 * 60 {
            return
        }

        lastAutoSyncAttemptAt = now
        bleManager.syncRingData()
    }

    func syncNow() {
        bleManager.syncRingData()
    }

    // MARK: - Profile & Readiness Sync with PeakLog

    private func syncProfileFromPeakLog() {
        if let latestWeight = bodyweightStore?.latestEntry?.entry.weightKg,
           (35.0...200.0).contains(latestWeight),
           abs(profileStore.weightKg - latestWeight) >= 0.1 {
            profileStore.weightKg = latestWeight
        }
        if let age = nutritionStore?.goals.ageYears,
           (14...100).contains(age),
           profileStore.ageYears != age {
            profileStore.ageYears = age
        }
    }

    private func mirrorEvaluationsToReadinessLogs() {
        guard isBound, let wellnessStore else { return }
        let recent = healthStore.nightEvaluations.suffix(30)
        for evaluation in recent {
            let summary = evaluation.summary
            guard let rScore = summary.readinessScore else { continue }
            let sleepHours: Double? = summary.sleepDurationMinutes.map { Double($0) / 60.0 }

            let noteParts: [String] = [
                summary.averageHRVms.map { "HRV \(Int($0.rounded())) ms" },
                summary.restingHeartRateBPM.map { "RHR \(Int($0.rounded())) bpm" },
                summary.measuredSteps.map { "\($0) Schritte" }
            ].compactMap { $0 }

            wellnessStore.upsertOuraReadiness(
                dayKey: summary.id,
                recordedAt: summary.date,
                readinessScore: rScore,
                sleepHours: sleepHours,
                ouraNote: noteParts.isEmpty ? "Oura: Lokaler BLE-Sync" : "Oura: " + noteParts.joined(separator: " · ")
            )
        }
    }

    // MARK: - Workout & AI Coach Context

    func readinessContext(for date: Date) -> OuraDayWorkoutContext? {
        let dayKey = DayKeyFormatter.string(from: date)
        guard let eval = healthStore.evaluation(for: dayKey) else { return nil }
        let s = eval.summary
        let hasMetrics = s.readinessScore != nil || s.sleepDurationMinutes != nil || s.averageHRVms != nil || s.restingHeartRateBPM != nil
        guard hasMetrics else { return nil }

        return OuraDayWorkoutContext(
            dayKey: dayKey,
            readinessScore: s.readinessScore,
            sleepScore: s.sleepScore,
            sleepDurationMinutes: s.sleepDurationMinutes,
            averageHRVms: s.averageHRVms,
            restingHeartRateBPM: s.restingHeartRateBPM,
            skinTempDeviationC: s.skinTempDeviationC,
            steps: s.measuredSteps,
            activeCalories: s.estimatedActiveCalories(weightKg: profileStore.weightKg, ageYears: profileStore.ageYears),
            warningLevel: eval.warningResult.level
        )
    }

    func aiCoachSummaryLine() -> String? {
        guard let latest = latestSummary else { return nil }
        let parts: [String] = [
            latest.readinessScore.map { "Readiness \($0)/100" },
            latest.sleepDurationMinutes.map { String(format: "Schlaf %.1fh", Double($0) / 60.0) },
            latest.averageHRVms.map { "HRV \(Int($0.rounded()))ms" },
            latest.restingHeartRateBPM.map { "Ruhepuls \(Int($0.rounded()))bpm" },
            latest.measuredSteps.map { "\($0) Schritte" },
            latest.estimatedActiveCalories(weightKg: profileStore.weightKg, ageYears: profileStore.ageYears)
                .map { "\($0) Aktiv-kcal" }
        ].compactMap { $0 }

        guard !parts.isEmpty else { return nil }
        return "\n- Oura Ring (\(latest.id), lokal): " + parts.joined(separator: ", ")
    }

    // MARK: - AAD Walk Proposals (Confirm / Dismiss)

    func recomputeWalkProposals() {
        let evaluated = OuraWalkOverlapFilter.evaluate(
            summaries: healthStore.dailySummaries,
            workouts: historyStore?.completedWorkouts ?? [],
            cardioSessions: cardioStore?.sessions ?? [],
            saunaSessions: wellnessStore?.saunaSessions ?? [],
            dismissedIds: dismissedProposalIds,
            weightKg: profileStore.weightKg,
            ageYears: profileStore.ageYears
        )
        pendingWalkProposals = evaluated.pending
        suppressedWalkProposals = evaluated.suppressed
    }

    func confirmWalkProposal(_ proposal: OuraWalkProposal, activityType: CardioActivityType? = nil) {
        guard let cardioStore else { return }
        let w = proposal.workout
        let resolvedType: CardioActivityType = activityType ?? {
            switch w.kind {
            case .run: return .running
            case .walk, .briskWalk: return .walking
            case .cardio: return .other
            }
        }()

        var noteParts: [String] = ["Oura AAD (\(w.title))"]
        if let steps = w.steps {
            noteParts.append("\(steps) Schritte")
        }
        noteParts.append(String(format: "Ø %.1f MET", w.averageMET))

        let session = CardioSession(
            id: "oura-aad-\(w.id)",
            activityType: resolvedType,
            startedAt: w.start,
            durationSeconds: max(60, w.durationMinutes * 60),
            distanceKm: w.estimatedDistanceKm,
            avgHeartRate: w.averageHRBPM,
            maxHeartRate: w.maxHRBPM,
            calories: w.estimatedCalories,
            notes: noteParts.joined(separator: " · "),
            source: .ouraAutoDetected
        )
        cardioStore.save(session)
        recomputeWalkProposals()
    }

    func dismissWalkProposal(_ proposal: OuraWalkProposal) {
        dismissedProposalIds.insert(proposal.id)
        let bounded = Array(dismissedProposalIds.suffix(1000))
        userDefaults.set(bounded, forKey: Self.dismissedAADDefaultsKey)
        recomputeWalkProposals()
    }

    // MARK: - Backup Import & Export (JSON + .obcbin)

    func importBackup(from url: URL) throws -> OuraRingCore.BackupImportSummary {
        let summary = try LocalBackupManager.importBackup(
            from: url,
            healthStore: healthStore,
            tagStore: tagStore,
            ringRegistry: ringRegistry,
            profileStore: profileStore
        )
        // Re-apply PeakLog's live weight/age on top of imported profile defaults
        syncProfileFromPeakLog()
        mirrorEvaluationsToReadinessLogs()
        recomputeWalkProposals()
        lastImportMessage = summary.formattedMessage
        return summary
    }

    func exportDiagnosticZip(days: Int = 7) -> URL? {
        LocalBackupManager.exportDiagnosticZip(
            healthStore: healthStore,
            tagStore: tagStore,
            ringRegistry: ringRegistry,
            profileStore: profileStore,
            days: days,
            sharedAppGroupActive: isSharedAppGroupActive
        )
    }

    func exportCompactBackupZip() -> URL? {
        LocalBackupManager.exportCompactBackupZip(
            healthStore: healthStore,
            tagStore: tagStore,
            ringRegistry: ringRegistry,
            profileStore: profileStore,
            sharedAppGroupActive: isSharedAppGroupActive
        )
    }

    func exportBackupJSON() -> URL? {
        LocalBackupManager.exportBackupFile(
            healthStore: healthStore,
            tagStore: tagStore,
            ringRegistry: ringRegistry,
            profileStore: profileStore
        )
    }

    func exportBinaryDatabase() -> URL? {
        LocalBackupManager.exportBinaryFile(healthStore: healthStore)
    }
}
