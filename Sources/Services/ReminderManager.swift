import Combine
import Foundation
import UIKit
import UserNotifications

final class ReminderManager: ObservableObject {
    static let shared = ReminderManager()

    private static let supplementId = "strongtracker.reminder.supplements"
    private static let waterId = "strongtracker.reminder.water"
    private static let workoutId = "strongtracker.reminder.workout"

    @Published var supplementEnabled: Bool {
        didSet { persistAndReschedule() }
    }
    @Published var supplementTime: Date {
        didSet { persistAndReschedule() }
    }

    @Published var waterEnabled: Bool {
        didSet { persistAndReschedule() }
    }
    @Published var waterTime: Date {
        didSet { persistAndReschedule() }
    }

    @Published var workoutEnabled: Bool {
        didSet { persistAndReschedule() }
    }
    @Published var workoutTime: Date {
        didSet { persistAndReschedule() }
    }

    private var isInitializing = true
    private var workoutChanges: AnyCancellable?
    private var trainingOverview: (() -> TrainingWeekOverview?)?

    private init() {
        let d = UserDefaults.standard
        self.supplementEnabled = d.bool(forKey: "rem.supp.enabled")
        self.supplementTime = Self.loadTime(key: "rem.supp.time", defaultHour: 20, defaultMinute: 0)
        self.waterEnabled = d.bool(forKey: "rem.water.enabled")
        self.waterTime = Self.loadTime(key: "rem.water.time", defaultHour: 16, defaultMinute: 0)
        self.workoutEnabled = d.bool(forKey: "rem.workout.enabled")
        self.workoutTime = Self.loadTime(key: "rem.workout.time", defaultHour: 17, defaultMinute: 30)
        self.isInitializing = false
    }

    private static func loadTime(key: String, defaultHour: Int, defaultMinute: Int) -> Date {
        if let saved = UserDefaults.standard.object(forKey: key) as? Date {
            return saved
        }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = defaultHour
        comps.minute = defaultMinute
        return Calendar.current.date(from: comps) ?? Date()
    }

    func bindTrainingWeek(
        _ week: TrainingWeekStore,
        routines: RoutineStore,
        history: HistoryStore,
        cardio: CardioStore
    ) {
        trainingOverview = { [weak week, weak routines, weak history, weak cardio] in
            guard let week = week, let routines = routines, let history = history, let cardio = cardio else {
                return nil
            }
            return TrainingWeekOverview(
                plan: week.plan,
                routines: routines.routines,
                cardioPlans: cardio.plans,
                workouts: history.completedWorkouts,
                cardioSessions: cardio.sessions,
                now: Date()
            )
        }

        workoutChanges = Publishers.MergeMany([
            week.$plan.map { _ in () }.eraseToAnyPublisher(),
            routines.$routines.map { _ in () }.eraseToAnyPublisher(),
            history.$completedWorkouts.map { _ in () }.eraseToAnyPublisher(),
            cardio.$sessions.map { _ in () }.eraseToAnyPublisher(),
            cardio.$plans.map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
                .map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)
                .map { _ in () }.eraseToAnyPublisher()
        ])
        .debounce(for: .milliseconds(250), scheduler: RunLoop.main)
        .sink { [weak self] in self?.refreshWorkoutReminders() }
    }

    private func persistAndReschedule() {
        guard !isInitializing else { return }
        let d = UserDefaults.standard
        d.set(supplementEnabled, forKey: "rem.supp.enabled")
        d.set(supplementTime, forKey: "rem.supp.time")
        d.set(waterEnabled, forKey: "rem.water.enabled")
        d.set(waterTime, forKey: "rem.water.time")
        d.set(workoutEnabled, forKey: "rem.workout.enabled")
        d.set(workoutTime, forKey: "rem.workout.time")

        let center = UNUserNotificationCenter.current()
        refreshWorkoutReminders()
        guard supplementEnabled || waterEnabled || workoutEnabled else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.supplementId, Self.waterId])
            return
        }
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
                center.removePendingNotificationRequests(withIdentifiers: [Self.supplementId, Self.waterId])
                guard granted else { return }

                if self.supplementEnabled {
                    center.add(self.dailyRequest(
                        id: Self.supplementId,
                        time: self.supplementTime,
                        title: "Supplements-Check 💊",
                        body: "Kreatin & Tages-Supplements heute schon abgehakt?"
                    ))
                }
                if self.waterEnabled {
                    center.add(self.dailyRequest(
                        id: Self.waterId,
                        time: self.waterTime,
                        title: "Wasser-Erinnerung 💧",
                        body: "Kurzer Trink-Check – wie steht dein Tagesziel?"
                    ))
                }
                self.refreshWorkoutReminders()
            }
        }
    }

    private func refreshWorkoutReminders() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            let authorized = [UNAuthorizationStatus.authorized, .provisional, .ephemeral]
                .contains(settings.authorizationStatus)
            center.getPendingNotificationRequests { existing in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    let wanted = authorized && self.workoutEnabled ? self.workoutRequests() : []
                    let wantedIDs = Set(wanted.map(\.identifier))
                    let obsolete = existing.map(\.identifier).filter { id in
                        (id == Self.workoutId || id.hasPrefix(Self.workoutId + ".")) && !wantedIDs.contains(id)
                    }
                    center.removePendingNotificationRequests(withIdentifiers: obsolete)
                    for request in wanted {
                        center.add(request)
                    }
                }
            }
        }
    }

    private func workoutRequests() -> [UNNotificationRequest] {
        let title = "Zeit fürs Training"
        guard let overview = trainingOverview?(), overview.plan.hasScheduledDays else {
            return [dailyRequest(
                id: Self.workoutId, time: workoutTime, title: title,
                body: "Bereit für deine nächste PeakLog-Einheit?"
            )]
        }

        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: workoutTime)
        let minute = calendar.component(.minute, from: workoutTime)
        let today = calendar.startOfDay(for: overview.now)
        // Schedule dated reminders so logging today's session can cancel just today's reminder.
        return (0..<28).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fireDate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fireDate > overview.now else { return nil }
            let remaining = overview.status(on: day, calendar: calendar).remainingTitles
            guard !remaining.isEmpty else { return nil }

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            return UNNotificationRequest(
                identifier: "\(Self.workoutId).\(Int(day.timeIntervalSince1970))",
                content: notificationContent(title: title, body: remaining.joined(separator: " · ")),
                trigger: trigger
            )
        }
    }

    private func dailyRequest(id: String, time: Date, title: String, body: String) -> UNNotificationRequest {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: time)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        return UNNotificationRequest(identifier: id, content: notificationContent(title: title, body: body), trigger: trigger)
    }

    private func notificationContent(title: String, body: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        return content
    }
}
