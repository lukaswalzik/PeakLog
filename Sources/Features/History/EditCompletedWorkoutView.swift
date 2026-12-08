import SwiftUI
import UIKit

struct EditCompletedWorkoutView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var historyStore: HistoryStore
    @EnvironmentObject private var gymStore: GymStore
    @EnvironmentObject private var routineStore: RoutineStore
    @EnvironmentObject private var themeManager: ThemeManager

    let detail: WorkoutDetail?

    private struct EditableSet: Identifiable, Equatable {
        let id: String
        var setType: SetType
        var weightText: String
        var repsText: String
        var rir: Int?
        var completedAt: Date?
    }

    private struct EditableExercise: Identifiable, Equatable {
        let id: String
        let exercise: Exercise
        var restSeconds: Int
        var notes: String?
        var supersetGroup: Int?
        var sets: [EditableSet]
    }

    @State private var workoutName: String
    @State private var selectedGymId: String?
    @State private var startedAt: Date
    @State private var durationMinutes: Int
    @State private var notes: String
    @State private var exercises: [EditableExercise]
    @State private var isShowingExercisePicker: Bool = false

    private var isCreatingNew: Bool {
        detail == nil
    }

    init(detail: WorkoutDetail? = nil, defaultGymId: String? = nil) {
        self.detail = detail

        if let existing = detail {
            let start = existing.workout.startedAt
            let end = existing.workout.finishedAt ?? start.addingTimeInterval(3600)
            let mins = max(1, Int(round(max(60, end.timeIntervalSince(start)) / 60.0)))

            _workoutName = State(initialValue: existing.workout.name)
            _selectedGymId = State(initialValue: existing.workout.gymId)
            _startedAt = State(initialValue: start)
            _durationMinutes = State(initialValue: mins)
            _notes = State(initialValue: existing.workout.notes ?? "")
            _exercises = State(initialValue: existing.exercises.map { exDetail in
                EditableExercise(
                    id: exDetail.id,
                    exercise: exDetail.exercise,
                    restSeconds: exDetail.workoutExercise.restSeconds,
                    notes: exDetail.workoutExercise.notes,
                    supersetGroup: exDetail.workoutExercise.supersetGroup,
                    sets: exDetail.sets.map { s in
                        EditableSet(
                            id: s.id,
                            setType: s.setType,
                            weightText: s.weightKg.map { Formatters.weight($0) } ?? "",
                            repsText: s.reps.map { "\($0)" } ?? "",
                            rir: s.rir,
                            completedAt: s.completedAt
                        )
                    }
                )
            })
        } else {
            _workoutName = State(initialValue: "")
            _selectedGymId = State(initialValue: defaultGymId)
            _startedAt = State(initialValue: Date().addingTimeInterval(-3600))
            _durationMinutes = State(initialValue: 60)
            _notes = State(initialValue: "")
            _exercises = State(initialValue: [])
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if isCreatingNew && !routineStore.routines.isEmpty {
                        prefillFromRoutineCard
                    }

                    metadataCard

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Übungen & Sätze (\(exercises.count))")
                                .font(.headline)
                            Spacer()
                            Button {
                                isShowingExercisePicker = true
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus.circle.fill")
                                    Text("Übung")
                                }
                                .font(.caption)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 4)

                        if exercises.isEmpty {
                            EmptyStateView(
                                systemImage: "dumbbell",
                                title: "Keine Übungen",
                                message: "Füge über „+ Übung“ eine oder mehrere Übungen hinzu."
                            )
                        } else {
                            ForEach(Array(exercises.enumerated()), id: \.element.id) { index, _ in
                                exerciseEditorCard(at: index)
                            }
                        }

                        Button {
                            isShowingExercisePicker = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus.circle.fill")
                                Text("Übung hinzufügen")
                            }
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(16)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(isCreatingNew ? "Workout nachtragen" : "Workout bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        saveChanges()
                    }
                    .fontWeight(.semibold)
                    .disabled(workoutName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && exercises.isEmpty)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") {
                        dismissKeyboard()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $isShowingExercisePicker) {
                ExercisePickerView { picked in
                    appendExercises(picked)
                }
                .tint(themeManager.preset.accentColor)
                .preferredColorScheme(themeManager.appearance.colorScheme)
            }
        }
    }

    private var prefillFromRoutineCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "list.bullet.clipboard")
                .font(.title3)
                .foregroundColor(.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text("Aus Routine vorbefüllen")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text("Übernimmt Name, Übungen & Sätze einer Vorlage")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 4)
            Menu {
                ForEach(routineStore.routines) { item in
                    Button {
                        applyRoutineTemplate(item)
                    } label: {
                        Text("\(item.routine.name) (\(item.exercises.count) Üb.)")
                    }
                }
            } label: {
                Text("Wählen")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Details")
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                Text("Name")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("Workout-Name", text: $workoutName)
                    .textFieldStyle(.roundedBorder)
            }

            DatePicker("Startzeit", selection: $startedAt, displayedComponents: [.date, .hourAndMinute])
                .font(.subheadline)

            Stepper(value: $durationMinutes, in: 1...480) {
                HStack {
                    Text("Dauer (Kraft)")
                        .font(.subheadline)
                    Spacer()
                    Text("\(durationMinutes) Min.")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                }
            }

            if !gymStore.gyms.isEmpty {
                HStack {
                    Text("Gym")
                        .font(.subheadline)
                    Spacer()
                    Picker("Gym", selection: $selectedGymId) {
                        Text("Kein Gym").tag(Optional<String>.none)
                        ForEach(gymStore.gyms) { gym in
                            Text(gym.name).tag(Optional(gym.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Notizen")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("Optionale Notiz zum Training...", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func exerciseEditorCard(at exIndex: Int) -> some View {
        let exItem = exercises[exIndex]

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ExerciseThumbnailView(exercise: exItem.exercise, size: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(exItem.exercise.name)
                        .font(.headline)
                        .foregroundColor(.accentColor)
                        .lineLimit(2)
                    Text("\(exItem.exercise.muscleGroup.displayName) · \(exItem.exercise.equipment.displayName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 4)

                Menu {
                    if exIndex > 0 {
                        Button {
                            exercises.swapAt(exIndex, exIndex - 1)
                        } label: {
                            Label("Nach oben", systemImage: "arrow.up")
                        }
                    }
                    if exIndex < exercises.count - 1 {
                        Button {
                            exercises.swapAt(exIndex, exIndex + 1)
                        } label: {
                            Label("Nach unten", systemImage: "arrow.down")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        exercises.remove(at: exIndex)
                    } label: {
                        Label("Übung entfernen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 8) {
                Text("Satz")
                    .frame(width: 34, alignment: .center)
                Text(exercises[exIndex].exercise.isPerSide ? "kg/Seite" : "kg")
                    .frame(maxWidth: .infinity, alignment: .center)
                Text("Wdh.")
                    .frame(maxWidth: .infinity, alignment: .center)
                Text("RIR")
                    .frame(width: 48, alignment: .center)
                Spacer()
                    .frame(width: 28)
            }
            .font(.caption2)
            .fontWeight(.semibold)
            .foregroundColor(.secondary)

            ForEach(Array(exercises[exIndex].sets.enumerated()), id: \.element.id) { setIndex, _ in
                editableSetRow(exIndex: exIndex, setIndex: setIndex)
            }

            Button {
                addSet(toExerciseAt: exIndex)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                    Text("Satz hinzufügen")
                }
                .font(.caption)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(Color(uiColor: .tertiarySystemFill))
                .foregroundColor(.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func editableSetRow(exIndex: Int, setIndex: Int) -> some View {
        let currentSet = exercises[exIndex].sets[setIndex]

        return HStack(spacing: 8) {
            Menu {
                ForEach(SetType.allCases) { type in
                    Button {
                        exercises[exIndex].sets[setIndex].setType = type
                    } label: {
                        if currentSet.setType == type {
                            Label(type.displayName, systemImage: "checkmark")
                        } else {
                            Text(type.displayName)
                        }
                    }
                }
            } label: {
                Text(currentSet.setType.shortBadge ?? "\(setIndex + 1)")
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundColor(badgeColor(for: currentSet.setType))
                    .frame(width: 34, height: 32)
                    .background(badgeBackground(for: currentSet.setType))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            TextField("0", text: $exercises[exIndex].sets[setIndex].weightText)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .padding(.vertical, 6)
                .background(Color(uiColor: .tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            TextField("0", text: $exercises[exIndex].sets[setIndex].repsText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .padding(.vertical, 6)
                .background(Color(uiColor: .tertiarySystemGroupedBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            Menu {
                Button("Kein RIR") {
                    exercises[exIndex].sets[setIndex].rir = nil
                }
                ForEach(0...5, id: \.self) { val in
                    Button("RIR \(val)") {
                        exercises[exIndex].sets[setIndex].rir = val
                    }
                }
            } label: {
                Text(currentSet.rir.map { "\($0)" } ?? "–")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(currentSet.rir != nil ? .accentColor : .secondary)
                    .frame(width: 48, height: 32)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Button {
                exercises[exIndex].sets.remove(at: setIndex)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.body)
                    .foregroundColor(.red.opacity(0.8))
                    .frame(width: 28, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Satz entfernen")
        }
    }

    private func badgeColor(for type: SetType) -> Color {
        switch type {
        case .normal: return .primary
        case .warmup: return .orange
        case .dropset: return .purple
        case .failure: return .red
        }
    }

    private func badgeBackground(for type: SetType) -> Color {
        switch type {
        case .normal: return Color(uiColor: .tertiarySystemFill)
        case .warmup: return Color.orange.opacity(0.18)
        case .dropset: return Color.purple.opacity(0.18)
        case .failure: return Color.red.opacity(0.18)
        }
    }

    private func addSet(toExerciseAt exIndex: Int) {
        let last = exercises[exIndex].sets.last
        let newSet = EditableSet(
            id: UUID().uuidString,
            setType: .normal,
            weightText: last?.weightText ?? "",
            repsText: last?.repsText ?? "",
            rir: last?.rir,
            completedAt: startedAt.addingTimeInterval(TimeInterval(durationMinutes * 60))
        )
        exercises[exIndex].sets.append(newSet)
    }

    private func appendExercises(_ picked: [Exercise]) {
        for ex in picked {
            let newWeId = UUID().uuidString
            let defaultSet = EditableSet(
                id: UUID().uuidString,
                setType: .normal,
                weightText: "",
                repsText: "",
                rir: nil,
                completedAt: startedAt.addingTimeInterval(TimeInterval(durationMinutes * 60))
            )
            exercises.append(
                EditableExercise(
                    id: newWeId,
                    exercise: ex,
                    restSeconds: 90,
                    notes: nil,
                    supersetGroup: nil,
                    sets: [defaultSet]
                )
            )
        }
    }

    private func applyRoutineTemplate(_ routineDetail: RoutineWithExercises) {
        workoutName = routineDetail.routine.name
        if let routineNotes = routineDetail.routine.notes, !routineNotes.isEmpty, notes.isEmpty {
            notes = routineNotes
        }
        let finishDate = startedAt.addingTimeInterval(TimeInterval(durationMinutes * 60))
        exercises = routineDetail.exercises.map { item in
            let setCount = max(1, item.routineExercise.targetSets)
            let repsText = item.routineExercise.targetReps.map { "\($0)" } ?? ""
            let sets: [EditableSet] = (0..<setCount).map { _ in
                EditableSet(
                    id: UUID().uuidString,
                    setType: .normal,
                    weightText: "",
                    repsText: repsText,
                    rir: nil,
                    completedAt: finishDate
                )
            }
            return EditableExercise(
                id: UUID().uuidString,
                exercise: item.exercise,
                restSeconds: item.effectiveRestSeconds,
                notes: item.routineExercise.notes,
                supersetGroup: nil,
                sets: sets
            )
        }
    }

    private func saveChanges() {
        let finishedAt = startedAt.addingTimeInterval(TimeInterval(max(1, durationMinutes) * 60))
        let targetWorkoutId = detail?.id ?? UUID().uuidString

        let mapped: [(workoutExercise: WorkoutExercise, sets: [WorkoutSet])] = exercises.enumerated().map { idx, ex in
            let we = WorkoutExercise(
                id: ex.id,
                workoutId: targetWorkoutId,
                exerciseId: ex.exercise.id,
                sortOrder: idx,
                restSeconds: ex.restSeconds,
                notes: ex.notes,
                supersetGroup: ex.supersetGroup
            )
            let sets: [WorkoutSet] = ex.sets.enumerated().map { sIdx, s in
                WorkoutSet(
                    id: s.id,
                    workoutExerciseId: we.id,
                    setOrder: sIdx + 1,
                    setType: s.setType,
                    weightKg: Formatters.parseWeight(s.weightText),
                    reps: Int(s.repsText.filter { $0.isNumber }),
                    rir: s.rir,
                    isCompleted: true,
                    completedAt: s.completedAt ?? finishedAt
                )
            }
            return (we, sets)
        }

        let resolvedName = workoutName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = detail {
            historyStore.updateCompletedWorkout(
                workoutId: existing.id,
                name: resolvedName.isEmpty ? existing.workout.name : resolvedName,
                startedAt: startedAt,
                finishedAt: finishedAt,
                gymId: selectedGymId,
                notes: notes,
                exercises: mapped
            )
        } else {
            historyStore.createCompletedWorkout(
                name: resolvedName.isEmpty ? "Krafttraining" : resolvedName,
                startedAt: startedAt,
                finishedAt: finishedAt,
                gymId: selectedGymId,
                notes: notes,
                exercises: mapped
            )
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
