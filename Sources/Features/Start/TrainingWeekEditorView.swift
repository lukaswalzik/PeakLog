import SwiftUI

struct TrainingWeekEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var routineStore: RoutineStore
    @EnvironmentObject private var cardioStore: CardioStore

    @State private var draft: TrainingWeekPlan
    let onSave: (TrainingWeekPlan) -> Void

    init(plan: TrainingWeekPlan, onSave: @escaping (TrainingWeekPlan) -> Void) {
        _draft = State(initialValue: plan)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Wochenziele") {
                    Stepper("Kraft · \(draft.strengthGoal) pro Woche", value: $draft.strengthGoal, in: 0...14)
                    Stepper("Cardio · \(draft.cardioGoal) pro Woche", value: $draft.cardioGoal, in: 0...14)
                }

                Section {
                    ForEach(TrainingWeekday.allCases) { weekday in
                        dayEditor(weekday)
                    }
                } header: {
                    Text("Trainingstage")
                } footer: {
                    Text("Lege für jeden Tag eine Kraftroutine, eine Cardio-Einheit oder beides fest. Routinen und Cardio-Pläne legst du im Start-Tab an.")
                }

                Section {
                    NavigationLink("Trainings-Erinnerungen") {
                        RemindersSettingsView()
                    }
                }
            }
            .navigationTitle("Trainingswoche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        onSave(draft)
                        dismiss()
                    }
                }
            }
        }
    }

    private func dayEditor(_ weekday: TrainingWeekday) -> some View {
        let day = draft[weekday]
        let routines = routineStore.routines
        let cardio = cardioStore.plans.flatMap(\.sessions)
        return DisclosureGroup {
            Picker("Kraft", selection: selection(for: weekday, field: \.routineID)) {
                Text("Kein Krafttraining").tag(nil as String?)
                if let id = day.routineID, !routines.contains(where: { $0.id == id }) {
                    Text("Routine gelöscht").tag(Optional(id))
                }
                ForEach(routines) { routine in
                    Text(routine.routine.name).tag(Optional(routine.id))
                }
            }
            Picker("Cardio", selection: selection(for: weekday, field: \.cardioID)) {
                Text("Kein Cardio").tag(nil as String?)
                if let id = day.cardioID, !cardio.contains(where: { $0.id == id }) {
                    Text("Einheit gelöscht").tag(Optional(id))
                }
                ForEach(cardio) { session in
                    Text(session.title).tag(Optional(session.id))
                }
            }
        } label: {
            let titles = [
                routines.first { $0.id == day.routineID }?.routine.name,
                cardio.first { $0.id == day.cardioID }?.title
            ].compactMap { $0 }
            VStack(alignment: .leading, spacing: 3) {
                Text(weekday.title)
                if !titles.isEmpty {
                    Text(titles.joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func selection(
        for weekday: TrainingWeekday,
        field: WritableKeyPath<TrainingWeekPlan.Day, String?>
    ) -> Binding<String?> {
        Binding {
            draft[weekday][keyPath: field]
        } set: { value in
            draft[weekday][keyPath: field] = value
        }
    }
}
