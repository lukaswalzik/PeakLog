import SwiftUI

struct TodayTrainingCard: View {
    let overview: TrainingWeekOverview
    let editWeek: () -> Void
    let startRoutine: (RoutineWithExercises) -> Void
    let startCardio: (CardioPlanSession) -> Void

    var body: some View {
        let today = overview.status(on: overview.now)
        let totals = overview.weeklyTotals

        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Heute")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Woche planen", action: editWeek)
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }

            if let routine = today.routine {
                sessionRow(title: routine.routine.name, icon: "dumbbell", done: today.strengthDone) {
                    startRoutine(routine)
                }
            }
            if let cardio = today.cardio {
                sessionRow(
                    title: cardio.title,
                    detail: "\(cardio.targetDurationMinutes) Min. · \(cardio.targetZone.shortName)",
                    icon: cardio.activityType.systemImage,
                    done: today.cardioDone
                ) {
                    startCardio(cardio)
                }
            }
            if today.routine == nil, today.cardio == nil {
                Text(overview.plan.hasScheduledDays
                     ? "Für heute ist keine Einheit geplant."
                     : "Plane deine Kraft- und Cardio-Einheiten für die Woche.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Divider()

            HStack(alignment: .top, spacing: 18) {
                weeklyGoal("Kraft", count: totals.strength, goal: overview.plan.strengthGoal)
                weeklyGoal("Cardio", count: totals.cardio, goal: overview.plan.cardioGoal)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Diese Woche")
        }
        .strongCard()
    }

    private func sessionRow(
        title: String,
        detail: String? = nil,
        icon: String,
        done: Bool,
        start: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundColor(.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if let detail = detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
            Spacer(minLength: 4)
            if done {
                Label("Erledigt", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .labelStyle(.iconOnly)
                    .foregroundColor(.green)
            } else {
                Button("Starten", action: start)
                    .buttonStyle(.bordered)
                    .accessibilityLabel("\(title) starten")
            }
        }
    }

    private func weeklyGoal(_ title: String, count: Int, goal: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                Spacer(minLength: 4)
                Text(goal > 0 ? "\(count)/\(goal)" : "\(count)")
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            if goal > 0 {
                ProgressView(value: Double(min(count, goal)), total: Double(goal))
                    .tint(count >= goal ? .green : .accentColor)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
