import Foundation

enum TrainingWeekday: Int, CaseIterable, Identifiable {
    case monday = 2, tuesday, wednesday, thursday, friday, saturday, sunday = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .monday: return "Montag"
        case .tuesday: return "Dienstag"
        case .wednesday: return "Mittwoch"
        case .thursday: return "Donnerstag"
        case .friday: return "Freitag"
        case .saturday: return "Samstag"
        case .sunday: return "Sonntag"
        }
    }
}

struct TrainingWeekPlan: Codable, Equatable {
    struct Day: Codable, Equatable {
        var routineID: String?
        var cardioID: String?
    }

    var days: [Int: Day] = [:]
    var strengthGoal = 3
    var cardioGoal = 2

    var hasScheduledDays: Bool {
        days.values.contains { $0.routineID != nil || $0.cardioID != nil }
    }

    subscript(weekday: TrainingWeekday) -> Day {
        get { days[weekday.rawValue] ?? Day() }
        set { days[weekday.rawValue] = newValue }
    }
}

struct TrainingWeekOverview {
    struct DayStatus {
        var routine: RoutineWithExercises?
        var cardio: CardioPlanSession?
        var strengthDone = false
        var cardioDone = false

        var remainingTitles: [String] {
            [strengthDone ? nil : routine?.routine.name, cardioDone ? nil : cardio?.title].compactMap { $0 }
        }
    }

    let plan: TrainingWeekPlan
    let routines: [RoutineWithExercises]
    let cardioPlans: [CardioPlan]
    let workouts: [WorkoutDetail]
    let cardioSessions: [CardioSession]
    let now: Date

    func status(on date: Date, calendar: Calendar = .current) -> DayStatus {
        guard let weekday = TrainingWeekday(rawValue: calendar.component(.weekday, from: date)) else {
            return DayStatus()
        }
        let day = plan[weekday]
        let routine = routines.first { $0.id == day.routineID }
        let cardio = cardioPlans.lazy.flatMap(\.sessions).first { $0.id == day.cardioID }
        let strengthDone = routine.map { selected in
            workouts.contains { item in
                item.workout.routineId == selected.id
                    && item.completedSetCount > 0
                    && item.workout.startedAt <= now
                    && calendar.isDate(item.workout.startedAt, inSameDayAs: date)
            }
        } ?? false
        let cardioDone = cardio.map { selected in
            cardioSessions.contains { item in
                item.startedAt <= now
                    && calendar.isDate(item.startedAt, inSameDayAs: date)
                    && item.completes(selected)
            }
        } ?? false
        return DayStatus(routine: routine, cardio: cardio, strengthDone: strengthDone, cardioDone: cardioDone)
    }

    var weeklyTotals: (strength: Int, cardio: Int) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return (0, 0) }

        let strength = workouts.filter {
            $0.completedSetCount > 0 && $0.workout.startedAt >= week.start && $0.workout.startedAt <= now
        }.count
        let plannedSessions = cardioPlans.flatMap(\.sessions)
        let cardio = cardioSessions.filter { session in
            guard session.durationSeconds >= 60, session.startedAt >= week.start, session.startedAt <= now else {
                return false
            }
            if let id = session.planSessionId, let planned = plannedSessions.first(where: { $0.id == id }) {
                return session.completes(planned)
            }
            return true
        }.count
        return (strength, cardio)
    }
}
