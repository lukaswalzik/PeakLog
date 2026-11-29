import Combine
import Foundation
import UIKit

/// Global manager for an active live cardio session.
/// Survives minimizing inside the app (floating banner) and leaving the app (wall-clock timestamps,
/// UserDefaults persistence, HealthKit HR backfill, and Dynamic Island / Lock Screen Live Activity).
final class ActiveCardioManager: ObservableObject {
    private static let persistenceKey = "strongtracker.active_cardio.v1"

    private struct PersistedState: Codable {
        var sessionId: String
        var activityType: CardioActivityType
        var currentZone: HeartRateZone
        var autoZoneEnabled: Bool
        var isRunning: Bool
        var startedAt: Date
        var accumulatedPausedSeconds: TimeInterval
        var pausedAt: Date?
        var lastTickDate: Date
        var zone1Seconds: Int
        var zone2Seconds: Int
        var zone3Seconds: Int
        var zone4Seconds: Int
        var zone5Seconds: Int
        var hrSampleCount: Int
        var hrBpmSum: Int
        var hrMaxBpm: Int?
        var plannedSession: CardioPlanSession?
        var hasTriggeredGoalHaptic: Bool
        var linkedWorkoutId: String?
        var heartRateGaps: [DateInterval]?
    }

    @Published private(set) var sessionId: String? = nil
    @Published var isPresentingSheet: Bool = false
    @Published private(set) var isSaving = false
    @Published var saveError: String?

    @Published var activityType: CardioActivityType = .walking {
        didSet { persist() }
    }
    @Published var currentZone: HeartRateZone = .z2 {
        didSet { persist() }
    }
    @Published private(set) var autoZoneEnabled: Bool = true {
        didSet { persist() }
    }
    @Published var linkedWorkoutId: String? = nil {
        didSet { persist() }
    }
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var startedAt: Date = Date()
    @Published private(set) var accumulatedPausedSeconds: TimeInterval = 0
    @Published private(set) var pausedAt: Date? = nil
    @Published private(set) var elapsedSeconds: Int = 0
    @Published private(set) var zoneSeconds: [HeartRateZone: Int] = [
        .z1: 0, .z2: 0, .z3: 0, .z4: 0, .z5: 0
    ]
    @Published private(set) var plannedSession: CardioPlanSession? = nil
    @Published private(set) var hrSampleCount: Int = 0
    @Published private(set) var hrBpmSum: Int = 0
    @Published private(set) var hrMaxBpm: Int? = nil

    private var lastTickDate: Date = Date()
    private var liveZoneValidUntil: Date?
    private var heartRateGaps: [DateInterval] = []
    private var pendingSaveTimeout: DispatchWorkItem?
    private var hasTriggeredGoalHaptic: Bool = false
    private var ticker: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var foregroundObserver: NSObjectProtocol?
    private var backgroundObserver: NSObjectProtocol?

    private weak var cardioStore: CardioStore?
    private weak var heartRateReceiver: HeartRateReceiver?
    private weak var healthKitService: HealthKitService?
    private weak var activeWorkoutManager: ActiveWorkoutManager?
    private weak var historyStore: HistoryStore?

    var hasActiveSession: Bool {
        sessionId != nil
    }

    var sessionTitle: String {
        plannedSession?.title ?? activityType.displayName
    }

    var isAutoZoneActive: Bool {
        autoZoneEnabled && (liveZoneValidUntil ?? .distantPast) > Date()
    }

    var displayedZone: HeartRateZone? {
        !autoZoneEnabled || isAutoZoneActive ? currentZone : nil
    }

    var avgRecordedHeartRate: Int? {
        guard hrSampleCount > 0 else { return nil }
        return Int((Double(hrBpmSum) / Double(hrSampleCount)).rounded())
    }

    /// Reference start date such that `Date() - effectiveTimerStartDate == elapsedSeconds` while running.
    var effectiveTimerStartDate: Date {
        if isRunning {
            return startedAt.addingTimeInterval(accumulatedPausedSeconds)
        }
        return Date().addingTimeInterval(-TimeInterval(elapsedSeconds))
    }

    init() {
        restoreIfPresent()

        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.hasActiveSession else { return }
            self.catchUpWallClock(now: Date())
            self.startTickerIfNeeded()
        }

        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.hasActiveSession else { return }
            self.catchUpWallClock(now: Date())
            self.persist()
        }
    }

    deinit {
        ticker?.invalidate()
        pendingSaveTimeout?.cancel()
        if let obs = foregroundObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = backgroundObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func bind(
        cardioStore: CardioStore,
        heartRateReceiver: HeartRateReceiver,
        healthKitService: HealthKitService,
        activeWorkoutManager: ActiveWorkoutManager? = nil,
        historyStore: HistoryStore? = nil
    ) {
        self.cardioStore = cardioStore
        self.heartRateReceiver = heartRateReceiver
        self.healthKitService = healthKitService
        self.activeWorkoutManager = activeWorkoutManager
        self.historyStore = historyStore

        cancellables.removeAll()

        heartRateReceiver.sampleSubject
            .receive(on: DispatchQueue.main)
            .sink { [weak self] reading in
                self?.handleIncomingHeartRate(reading)
            }
            .store(in: &cancellables)

        if hasActiveSession {
            catchUpWallClock(now: Date())
            startTickerIfNeeded()
        }
    }

    // MARK: - Lifecycle

    func start(
        plannedSession: CardioPlanSession? = nil,
        activityType: CardioActivityType? = nil,
        linkedWorkoutId: String? = nil
    ) {
        guard !hasActiveSession else { return }
        let now = Date()
        self.plannedSession = plannedSession
        self.activityType = plannedSession?.activityType ?? activityType ?? .walking
        self.autoZoneEnabled = true
        self.isRunning = true
        self.startedAt = now
        self.accumulatedPausedSeconds = 0
        self.pausedAt = nil
        self.lastTickDate = now
        self.elapsedSeconds = 0
        self.hasTriggeredGoalHaptic = false
        self.zoneSeconds = [.z1: 0, .z2: 0, .z3: 0, .z4: 0, .z5: 0]
        self.hrSampleCount = 0
        self.hrBpmSum = 0
        self.hrMaxBpm = nil
        self.heartRateGaps = []
        self.liveZoneValidUntil = nil
        self.saveError = nil

        if let explicitId = linkedWorkoutId {
            self.linkedWorkoutId = explicitId
        } else {
            self.linkedWorkoutId = resolveDefaultLinkedWorkoutId(now: now)
        }

        self.currentZone = plannedSession?.targetZone ?? .z2
        self.sessionId = UUID().uuidString
        if let receiver = heartRateReceiver,
           let bpm = receiver.currentBPM, let recordedAt = receiver.lastSampleAt {
            updateLiveZone(bpm: bpm, recordedAt: recordedAt, now: now)
        }

        self.isPresentingSheet = true
        startTickerIfNeeded()
        persist()
    }

    /// Automatically links a new cardio session to an active strength workout or one finished
    /// earlier today (within the last 4 hours) so "Kraft + danach Cardio" becomes a single combined training.
    private func resolveDefaultLinkedWorkoutId(now: Date) -> String? {
        if let activeId = activeWorkoutManager?.activeWorkout?.id {
            return activeId
        }
        guard let latest = historyStore?.completedWorkouts.first else { return nil }
        let refDate = latest.workout.finishedAt ?? latest.workout.startedAt
        let isSameDay = Calendar.current.isDate(refDate, inSameDayAs: now)
        let isRecent = abs(now.timeIntervalSince(refDate)) <= 4 * 3600
        return (isSameDay && isRecent) ? latest.id : nil
    }

    func togglePause() {
        guard hasActiveSession, !isSaving else { return }
        let now = Date()
        if isRunning {
            catchUpWallClock(now: now)
            isRunning = false
            pausedAt = now
            ticker?.invalidate()
            ticker = nil
        } else {
            if let paused = pausedAt {
                accumulatedPausedSeconds += max(0, now.timeIntervalSince(paused))
            }
            pausedAt = nil
            lastTickDate = now
            liveZoneValidUntil = nil
            isRunning = true
            startTickerIfNeeded()
        }
        persist()
    }

    func setAutoZoneEnabled(_ enabled: Bool) {
        guard autoZoneEnabled != enabled, !isSaving else { return }
        let now = Date()
        catchUpWallClock(now: now)
        lastTickDate = now
        autoZoneEnabled = enabled
        if enabled, let receiver = heartRateReceiver,
           let bpm = receiver.currentBPM, let recordedAt = receiver.lastSampleAt {
            updateLiveZone(bpm: bpm, recordedAt: recordedAt, now: now)
        }
    }

    func selectZoneManually(_ zone: HeartRateZone) {
        guard !isAutoZoneActive, !isSaving else { return }
        let now = Date()
        catchUpWallClock(now: now)
        lastTickDate = now
        autoZoneEnabled = false
        currentZone = zone
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func finish() {
        guard let id = sessionId, let cardioStore = cardioStore, !isSaving else { return }
        if isRunning { togglePause() }
        isSaving = true
        saveError = nil

        let finishDate = pausedAt ?? Date()
        let planned = plannedSession
        let notes = planned.map { $0.intensityGuide.isEmpty ? $0.title : "\($0.title) · \($0.intensityGuide)" }
        let draft = CardioSession(
            id: id,
            activityType: activityType,
            startedAt: startedAt,
            durationSeconds: max(1, elapsedSeconds),
            avgHeartRate: avgRecordedHeartRate,
            maxHeartRate: hrMaxBpm,
            zone1Seconds: zoneSeconds[.z1, default: 0],
            zone2Seconds: zoneSeconds[.z2, default: 0],
            zone3Seconds: zoneSeconds[.z3, default: 0],
            zone4Seconds: zoneSeconds[.z4, default: 0],
            zone5Seconds: zoneSeconds[.z5, default: 0],
            notes: notes,
            workoutId: linkedWorkoutId,
            planSessionId: planned?.id
        )

        guard let healthKit = healthKitService, healthKit.isConnected else {
            save(draft, to: cardioStore)
            return
        }

        let shortTimeout = DispatchWorkItem { [weak self] in
            self?.save(draft, to: cardioStore)
        }
        pendingSaveTimeout = shortTimeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: shortTimeout)
        healthKit.fetchHeartRateSamples(from: draft.startedAt, to: finishDate) { [weak self] samples in
            DispatchQueue.main.async {
                guard let self = self, self.pendingSaveTimeout === shortTimeout else { return }
                let enriched = self.backfillHeartRate(for: draft, with: samples, maxHR: cardioStore.maxHeartRate)
                self.save(enriched, to: cardioStore)
            }
        }
    }

    private func save(_ session: CardioSession, to store: CardioStore) {
        pendingSaveTimeout?.cancel()
        pendingSaveTimeout = nil
        do {
            try store.saveFinishedSession(session)
            clearActiveSession()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            saveError = "Die Einheit wurde noch nicht gespeichert. Du kannst es erneut versuchen. \(error.localizedDescription)"
        }
        isSaving = false
    }

    func discard() {
        guard !isSaving else { return }
        clearActiveSession()
    }

    // MARK: - Internal Clock & Heart Rate

    private func handleIncomingHeartRate(_ reading: HeartRateReading) {
        guard hasActiveSession, isRunning else { return }
        let now = Date()
        guard reading.recordedAt >= startedAt,
              reading.recordedAt.addingTimeInterval(signalTimeout) >= now else { return }

        catchUpWallClock(now: now)
        hrSampleCount += 1
        hrBpmSum += reading.bpm
        hrMaxBpm = hrMaxBpm.map { max($0, reading.bpm) } ?? reading.bpm
        if autoZoneEnabled {
            updateLiveZone(bpm: reading.bpm, recordedAt: reading.recordedAt, now: now)
        }
    }

    private var signalTimeout: TimeInterval {
        heartRateReceiver?.activeSource == .appleHealth
            ? HeartRateReceiver.appleHealthTimeoutSeconds : HeartRateReceiver.signalTimeoutSeconds
    }

    private func updateLiveZone(bpm: Int, recordedAt: Date, now: Date) {
        let validUntil = recordedAt.addingTimeInterval(signalTimeout)
        guard validUntil > now else { return }
        liveZoneValidUntil = validUntil
        let zone = HeartRateZone.clampedZone(for: bpm, maxHR: cardioStore?.maxHeartRate ?? 190)
        if zone != currentZone { currentZone = zone }
    }

    private func backfillHeartRate(
        for draft: CardioSession,
        with samples: [(date: Date, bpm: Int)],
        maxHR: Int
    ) -> CardioSession {
        guard !samples.isEmpty else { return draft }
        var session = draft
        let missingSamples = samples.filter { sample in
            heartRateGaps.contains { $0.start <= sample.date && sample.date < $0.end }
        }
        if !missingSamples.isEmpty {
            let sum = missingSamples.reduce(hrBpmSum) { $0 + $1.bpm }
            let count = hrSampleCount + missingSamples.count
            session.avgHeartRate = Int((Double(sum) / Double(count)).rounded())
            session.maxHeartRate = max(hrMaxBpm ?? 0, missingSamples.map(\.bpm).max() ?? 0)
        }
        let filled = CardioHeartRateCoverage.zoneSeconds(in: heartRateGaps, from: samples, maxHR: maxHR)
        session.zone1Seconds += filled[.z1, default: 0]
        session.zone2Seconds += filled[.z2, default: 0]
        session.zone3Seconds += filled[.z3, default: 0]
        session.zone4Seconds += filled[.z4, default: 0]
        session.zone5Seconds += filled[.z5, default: 0]
        return session
    }

    private func startTickerIfNeeded() {
        ticker?.invalidate()
        guard hasActiveSession && isRunning else {
            ticker = nil
            return
        }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.catchUpWallClock(now: Date())
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func catchUpWallClock(now: Date = Date()) {
        guard hasActiveSession else { return }

        let totalActive: TimeInterval
        if isRunning {
            totalActive = max(0, now.timeIntervalSince(startedAt) - accumulatedPausedSeconds)
            let delta = Int(floor(now.timeIntervalSince(lastTickDate)))
            if delta > 0 {
                let end = lastTickDate.addingTimeInterval(TimeInterval(delta))
                let measuredEnd = min(end, liveZoneValidUntil ?? lastTickDate)
                let covered = autoZoneEnabled
                    ? max(0, Int(measuredEnd.timeIntervalSince(lastTickDate))) : delta
                zoneSeconds[currentZone, default: 0] += covered
                if covered < delta {
                    recordHeartRateGap(from: lastTickDate.addingTimeInterval(TimeInterval(covered)), to: end)
                }
                lastTickDate = end
            }
        } else if let paused = pausedAt {
            totalActive = max(0, paused.timeIntervalSince(startedAt) - accumulatedPausedSeconds)
        } else {
            totalActive = TimeInterval(elapsedSeconds)
        }

        let newElapsed = Int(floor(totalActive))
        if newElapsed != elapsedSeconds {
            elapsedSeconds = newElapsed
        }

        if let targetMins = plannedSession?.targetDurationMinutes,
           !hasTriggeredGoalHaptic,
           elapsedSeconds >= targetMins * 60 {
            hasTriggeredGoalHaptic = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            persist()
        }
    }

    private func recordHeartRateGap(from start: Date, to end: Date) {
        if let last = heartRateGaps.last, last.end == start {
            heartRateGaps[heartRateGaps.count - 1] = DateInterval(start: last.start, end: end)
        } else {
            heartRateGaps.append(DateInterval(start: start, end: end))
        }
    }

    private func clearActiveSession() {
        ticker?.invalidate()
        ticker = nil
        sessionId = nil
        isPresentingSheet = false
        isRunning = false
        pausedAt = nil
        accumulatedPausedSeconds = 0
        elapsedSeconds = 0
        plannedSession = nil
        linkedWorkoutId = nil
        hrSampleCount = 0
        hrBpmSum = 0
        hrMaxBpm = nil
        heartRateGaps = []
        liveZoneValidUntil = nil
        saveError = nil
        hasTriggeredGoalHaptic = false
        zoneSeconds = [.z1: 0, .z2: 0, .z3: 0, .z4: 0, .z5: 0]
        UserDefaults.standard.removeObject(forKey: Self.persistenceKey)
    }

    // MARK: - Persistence

    private func persist() {
        guard let sessionId = sessionId else { return }
        let state = PersistedState(
            sessionId: sessionId,
            activityType: activityType,
            currentZone: currentZone,
            autoZoneEnabled: autoZoneEnabled,
            isRunning: isRunning,
            startedAt: startedAt,
            accumulatedPausedSeconds: accumulatedPausedSeconds,
            pausedAt: pausedAt,
            lastTickDate: lastTickDate,
            zone1Seconds: zoneSeconds[.z1] ?? 0,
            zone2Seconds: zoneSeconds[.z2] ?? 0,
            zone3Seconds: zoneSeconds[.z3] ?? 0,
            zone4Seconds: zoneSeconds[.z4] ?? 0,
            zone5Seconds: zoneSeconds[.z5] ?? 0,
            hrSampleCount: hrSampleCount,
            hrBpmSum: hrBpmSum,
            hrMaxBpm: hrMaxBpm,
            plannedSession: plannedSession,
            hasTriggeredGoalHaptic: hasTriggeredGoalHaptic,
            linkedWorkoutId: linkedWorkoutId,
            heartRateGaps: heartRateGaps
        )
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.persistenceKey)
        }
    }

    private func restoreIfPresent() {
        guard let data = UserDefaults.standard.data(forKey: Self.persistenceKey),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        // Keep paused drafts available for retry, even after a failed save on an earlier day.
        if state.isRunning, Date().timeIntervalSince(state.startedAt) > 12 * 3600 {
            UserDefaults.standard.removeObject(forKey: Self.persistenceKey)
            return
        }

        self.activityType = state.activityType
        self.currentZone = state.currentZone
        self.autoZoneEnabled = state.autoZoneEnabled
        self.isRunning = state.isRunning
        self.startedAt = state.startedAt
        self.accumulatedPausedSeconds = state.accumulatedPausedSeconds
        self.pausedAt = state.pausedAt
        self.lastTickDate = state.lastTickDate
        self.zoneSeconds = [
            .z1: state.zone1Seconds,
            .z2: state.zone2Seconds,
            .z3: state.zone3Seconds,
            .z4: state.zone4Seconds,
            .z5: state.zone5Seconds
        ]
        self.hrSampleCount = state.hrSampleCount
        self.hrBpmSum = state.hrBpmSum
        self.hrMaxBpm = state.hrMaxBpm
        self.plannedSession = state.plannedSession
        self.hasTriggeredGoalHaptic = state.hasTriggeredGoalHaptic
        self.linkedWorkoutId = state.linkedWorkoutId
        self.heartRateGaps = state.heartRateGaps ?? []
        self.sessionId = state.sessionId
        catchUpWallClock(now: Date())
    }
}
