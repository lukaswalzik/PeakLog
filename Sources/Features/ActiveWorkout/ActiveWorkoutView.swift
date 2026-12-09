import SwiftUI
import UIKit

struct ActiveWorkoutView: View {
    @EnvironmentObject private var activeWorkoutManager: ActiveWorkoutManager
    @EnvironmentObject private var restTimerManager: RestTimerManager
    @EnvironmentObject private var gymStore: GymStore
    @EnvironmentObject private var cardioStore: CardioStore
    @EnvironmentObject private var heartRateReceiver: HeartRateReceiver
    @EnvironmentObject private var healthKitService: HealthKitService
    @EnvironmentObject private var themeManager: ThemeManager

    private enum ActiveWorkoutSheet: Identifiable {
        case exercisePicker
        case replaceExercise(WorkoutExerciseDetail)
        case fullscreenPhoto(UIImage, String)
        case plateCalculator(PlateCalculatorTarget)

        var id: String {
            switch self {
            case .exercisePicker: return "exercise-picker"
            case .replaceExercise(let ex): return "replace-\(ex.id)"
            case .fullscreenPhoto(_, let title): return "photo-\(title)"
            case .plateCalculator(let target): return "plate-\(target.id)"
            }
        }
    }

    @State private var workoutName: String = ""
    @State private var workoutNotes: String = ""
    @State private var activeSheet: ActiveWorkoutSheet? = nil
    @State private var isShowingFinishAlert: Bool = false
    @State private var isShowingDiscardAlert: Bool = false
    @State private var hasLoadedHeader: Bool = false
    private struct PlateCalculatorTarget: Identifiable {
        let id = UUID()
        let initialWeightKg: Double
        let exerciseName: String?
        let defaultBarWeightOverride: Double?
        let targetSet: WorkoutSet?
    }

    @State private var setupNoteTarget: WorkoutExerciseDetail? = nil
    @State private var setupNoteDraft: String = ""

    var body: some View {
        NavigationStack {
            Group {
                if let detail = activeWorkoutManager.activeWorkout {
                    ScrollView {
                        VStack(spacing: 16) {
                            headerCard(detail: detail)

                            if heartRateReceiver.isEnabled
                                || heartRateReceiver.hasLiveSignal
                                || (healthKitService.isConnected && healthKitService.liveHeartRateEnabled)
                                || activeWorkoutManager.liveHeartRateStats.sampleCount > 0 {
                                LiveHeartRateCardView(
                                    receiver: heartRateReceiver,
                                    stats: activeWorkoutManager.liveHeartRateStats,
                                    maxHeartRate: cardioStore.maxHeartRate
                                )
                            }

                            if detail.exercises.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "dumbbell")
                                        .font(.system(size: 32))
                                        .foregroundColor(.secondary)
                                    Text("Noch keine Übungen")
                                        .font(.headline)
                                    Text("Füge deine erste Übung hinzu, um Sätze zu loggen.")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
                                .background(Color(uiColor: .secondarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                            } else {
                                ForEach(detail.exercises) { exerciseDetail in
                                    exerciseCard(exerciseDetail, gymName: detail.gymName)
                                }
                            }

                            VStack(spacing: 12) {
                                Button {
                                    activeSheet = .exercisePicker
                                } label: {
                                    Label("Übung hinzufügen", systemImage: "plus.circle.fill")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.borderedProminent)

                                Button(role: .destructive) {
                                    isShowingDiscardAlert = true
                                } label: {
                                    Text("Workout verwerfen")
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(.top, 4)
                            .padding(.bottom, 24)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                    }
                    .background(Color(uiColor: .systemGroupedBackground))
                    .safeAreaInset(edge: .bottom) {
                        RestTimerBarView(timerManager: restTimerManager)
                            .animation(.easeInOut(duration: 0.2), value: restTimerManager.isRunning)
                    }
                    .onAppear {
                        if !hasLoadedHeader {
                            workoutName = detail.workout.name
                            workoutNotes = detail.workout.notes ?? ""
                            hasLoadedHeader = true
                        }
                    }
                } else {
                    EmptyStateView(
                        systemImage: "checkmark.circle",
                        title: "Kein aktives Workout",
                        message: "Starte ein Training im Tab „Start“."
                    )
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    HStack(spacing: 12) {
                        Button {
                            dismissKeyboard()
                            activeWorkoutManager.isPresentingSheet = false
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.headline)
                        }
                        .accessibilityLabel("Workout minimieren")

                        Menu {
                            Section("Pausentimer starten") {
                                Button("60 Sekunden") { restTimerManager.start(seconds: 60) }
                                Button("90 Sekunden") { restTimerManager.start(seconds: 90) }
                                Button("2 Minuten") { restTimerManager.start(seconds: 120) }
                                Button("3 Minuten") { restTimerManager.start(seconds: 180) }
                            }
                            Section {
                                Button {
                                    restTimerManager.autoStartEnabled.toggle()
                                } label: {
                                    Label(
                                        restTimerManager.autoStartEnabled ? "Auto-Pause: An" : "Auto-Pause: Aus",
                                        systemImage: restTimerManager.autoStartEnabled ? "checkmark.circle.fill" : "circle"
                                    )
                                }
                            }
                        } label: {
                            Image(systemName: restTimerManager.isRunning ? "timer.circle.fill" : "timer")
                                .font(.headline)
                                .foregroundColor(restTimerManager.isRunning ? .accentColor : .primary)
                        }
                        .accessibilityLabel("Pausentimer")

                        Button {
                            dismissKeyboard()
                            activeSheet = .plateCalculator(PlateCalculatorTarget(
                                initialWeightKg: 60,
                                exerciseName: nil,
                                defaultBarWeightOverride: nil,
                                targetSet: nil
                            ))
                        } label: {
                            Image(systemName: "scalemass")
                                .font(.headline)
                                .foregroundColor(.primary)
                        }
                        .accessibilityLabel("Scheibenrechner")
                    }
                }

                ToolbarItem(placement: .principal) {
                    if let startedAt = activeWorkoutManager.activeWorkout?.workout.startedAt {
                        TimelineView(.periodic(from: .now, by: 1.0)) { context in
                            HStack(spacing: 8) {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 8, height: 8)
                                    Text(Formatters.elapsedDuration(from: startedAt, to: context.date))
                                        .font(.headline)
                                        .monospacedDigit()
                                }

                                if let bpm = heartRateReceiver.currentBPM {
                                    HStack(spacing: 3) {
                                        Image(systemName: "heart.fill")
                                            .font(.caption2)
                                        Text("\(bpm)")
                                            .font(.caption)
                                            .fontWeight(.bold)
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.red.opacity(0.15))
                                    .foregroundColor(.red)
                                    .clipShape(Capsule())
                                }
                            }
                        }
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Beenden") {
                        dismissKeyboard()
                        isShowingFinishAlert = true
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(.green)
                    .disabled(activeWorkoutManager.activeWorkout == nil)
                }

                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Fertig") {
                        dismissKeyboard()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .exercisePicker:
                    ExercisePickerView { pickedExercises in
                        activeWorkoutManager.addExercises(pickedExercises)
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                case .replaceExercise(let target):
                    ReplaceExerciseSheetView(currentExercise: target.exercise) { newExercise in
                        activeWorkoutManager.replaceExercise(
                            workoutExerciseId: target.id,
                            with: newExercise
                        )
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                case .fullscreenPhoto(let image, let title):
                    FullscreenImageView(image: image, caption: title)
                case .plateCalculator(let target):
                    PlateCalculatorSheetView(
                        initialWeightKg: target.initialWeightKg,
                        exerciseName: target.exerciseName,
                        gymId: activeWorkoutManager.activeWorkout?.workout.gymId,
                        gymName: activeWorkoutManager.activeWorkout?.gymName,
                        defaultBarWeightOverride: target.defaultBarWeightOverride,
                        onApplyWeight: target.targetSet.map { setToUpdate in
                            { newWeight in
                                var updated = setToUpdate
                                updated.weightKg = newWeight
                                activeWorkoutManager.updateSet(updated)
                            }
                        }
                    )
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                }
            }
            .alert(
                "Setup-Notiz (\(activeWorkoutManager.activeWorkout?.gymName ?? "Allgemein"))",
                isPresented: Binding(
                    get: { setupNoteTarget != nil },
                    set: { if !$0 { setupNoteTarget = nil } }
                )
            ) {
                TextField("z. B. Sitzhöhe 4, Kabelzug Loch 7", text: $setupNoteDraft)
                Button("Speichern") {
                    if let target = setupNoteTarget {
                        activeWorkoutManager.saveSetupNote(
                            exerciseId: target.exercise.id,
                            note: setupNoteDraft
                        )
                    }
                    setupNoteTarget = nil
                }
                Button("Abbrechen", role: .cancel) {
                    setupNoteTarget = nil
                }
            } message: {
                Text("Wird dauerhaft für „\(setupNoteTarget?.exercise.name ?? "")“ in diesem Gym gespeichert.")
            }
            .alert("Workout abschließen?", isPresented: $isShowingFinishAlert) {
                Button("Abschließen", role: .none) {
                    activeWorkoutManager.finishWorkout(updateRoutine: false)
                }
                if activeWorkoutManager.activeWorkout?.workout.routineId != nil {
                    Button("Abschließen & Routine updaten", role: .none) {
                        activeWorkoutManager.finishWorkout(updateRoutine: true)
                    }
                }
                Button("Weiter trainieren", role: .cancel) {}
            } message: {
                if let detail = activeWorkoutManager.activeWorkout {
                    if detail.completedSetCount == 0 {
                        Text("Du hast noch keinen Satz abgehakt. Möchtest du das Workout trotzdem abschließen?")
                    } else if detail.completedSetCount < detail.totalSetCount {
                        Text("\(detail.completedSetCount) von \(detail.totalSetCount) Sätzen abgehakt. Nicht abgehakte Sätze werden beim Abschließen entfernt.")
                    } else {
                        Text("Alle \(detail.completedSetCount) Sätze sind abgehakt. Training jetzt speichern?")
                    }
                }
            }
            .alert("Workout verwerfen?", isPresented: $isShowingDiscardAlert) {
                Button("Verwerfen", role: .destructive) {
                    activeWorkoutManager.discardWorkout()
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Alle bisher eingetragenen Sätze dieses laufenden Trainings gehen verloren.")
            }
        }
    }

    private func headerCard(detail: WorkoutDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Workout-Name", text: $workoutName)
                .font(.title3)
                .fontWeight(.bold)
                .onChange(of: workoutName) { newValue in
                    activeWorkoutManager.updateHeader(name: newValue, notes: workoutNotes)
                }

            TextField("Notizen zum Training (optional)", text: $workoutNotes, axis: .vertical)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .lineLimit(1...3)
                .onChange(of: workoutNotes) { newValue in
                    activeWorkoutManager.updateHeader(name: workoutName, notes: newValue)
                }

            HStack(spacing: 12) {
                Label("\(detail.completedSetCount)/\(detail.totalSetCount) Sätze", systemImage: "checkmark.circle")
                Label("\(Formatters.weight(detail.totalVolumeKg)) kg", systemImage: "scalemass")

                Spacer()

                if !gymStore.gyms.isEmpty {
                    Menu {
                        Button {
                            activeWorkoutManager.updateGym(gymId: nil)
                        } label: {
                            HStack {
                                Text("Kein Gym")
                                if detail.workout.gymId == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        ForEach(gymStore.gyms) { gym in
                            Button {
                                activeWorkoutManager.updateGym(gymId: gym.id)
                            } label: {
                                HStack {
                                    Text(gym.name)
                                    if detail.workout.gymId == gym.id {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                            Text(detail.gymName ?? "Gym wählen")
                        }
                        .font(.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.14))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                    }
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    private func supersetColor(for group: Int) -> Color {
        let palette: [Color] = [.purple, .orange, .teal, .pink, .indigo]
        return palette[abs(group - 1) % palette.count]
    }

    private func exerciseCard(_ exerciseDetail: WorkoutExerciseDetail, gymName: String?) -> some View {
        let supersetGroup = exerciseDetail.workoutExercise.supersetGroup
        let exercises = activeWorkoutManager.activeWorkout?.exercises ?? []
        let currentIndex = exercises.firstIndex(where: { $0.id == exerciseDetail.id })
        let hasNextExercise = currentIndex != nil && (currentIndex! + 1 < exercises.count)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Button {
                    if let img = MediaStorage.shared.loadExerciseImage(for: exerciseDetail.exercise) {
                        activeSheet = .fullscreenPhoto(img, exerciseDetail.exercise.name)
                    }
                } label: {
                    ExerciseThumbnailView(exercise: exerciseDetail.exercise, size: 42)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(exerciseDetail.exercise.name)
                            .font(.headline)
                            .foregroundColor(.accentColor)

                        if exerciseDetail.exercise.isPerSide {
                            Text("×2 pro Seite")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }

                        if let group = supersetGroup {
                            Text("Supersatz \(group)")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(supersetColor(for: group).opacity(0.18))
                                .foregroundColor(supersetColor(for: group))
                                .clipShape(Capsule())
                        }
                    }

                    Text("\(exerciseDetail.exercise.muscleGroup.displayName) · Pause \(Formatters.restDuration(exerciseDetail.workoutExercise.restSeconds))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if exerciseDetail.exercise.equipment == .barbell || exerciseDetail.exercise.equipment == .machine {
                    Button {
                        openPlateCalculator(for: exerciseDetail, set: nil)
                    } label: {
                        Image(systemName: "scalemass")
                            .font(.subheadline)
                            .foregroundColor(.accentColor)
                            .padding(6)
                            .background(Color.accentColor.opacity(0.12))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Scheibenrechner öffnen")
                }

                Menu {
                    Button {
                        dismissKeyboard()
                        activeWorkoutManager.applyPreviousValues(to: exerciseDetail.id)
                    } label: {
                        Label("Vorherige Werte übernehmen", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!exerciseDetail.sets.contains { set in
                        !set.isCompleted && set.setType != .warmup && exerciseDetail.previousSets[set.setOrder]?.hasValues == true
                    })

                    Button {
                        activeWorkoutManager.toggleExercisePerSide(exerciseDetail.exercise)
                    } label: {
                        Label(
                            exerciseDetail.exercise.isPerSide ? "Pro Seite (×2 Volumen) ✓" : "Pro Seite (×2 Volumen)",
                            systemImage: exerciseDetail.exercise.isPerSide ? "checkmark.circle.fill" : "arrow.left.and.right.circle"
                        )
                    }

                    Button {
                        afterMenuDismissal {
                            openPlateCalculator(for: exerciseDetail, set: nil)
                        }
                    } label: {
                        Label("Scheibenrechner", systemImage: "scalemass")
                    }

                    Button {
                        afterMenuDismissal {
                            setupNoteDraft = exerciseDetail.setupNote ?? ""
                            setupNoteTarget = exerciseDetail
                        }
                    } label: {
                        Label("Setup-Notiz (\(gymName ?? "Gym"))", systemImage: "pin")
                    }

                    Button {
                        activeWorkoutManager.addWarmupSets(for: exerciseDetail)
                    } label: {
                        Label("Aufwärmsätze hinzufügen", systemImage: "flame")
                    }

                    Button {
                        afterMenuDismissal {
                            activeSheet = .replaceExercise(exerciseDetail)
                        }
                    } label: {
                        Label("Übung ersetzen (besetzt)", systemImage: "arrow.triangle.2.circlepath")
                    }

                    Menu {
                        Button("45 Sekunden") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 45) }
                        Button("60 Sekunden") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 60) }
                        Button("90 Sekunden") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 90) }
                        Button("2 Minuten") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 120) }
                        Button("3 Minuten") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 180) }
                        Button("4 Minuten") { activeWorkoutManager.updateExerciseRestSeconds(workoutExerciseId: exerciseDetail.id, restSeconds: 240) }
                    } label: {
                        Label("Pausenzeit ändern", systemImage: "timer")
                    }

                    if let idx = currentIndex, idx > 0 {
                        Button {
                            activeWorkoutManager.moveExercise(workoutExerciseId: exerciseDetail.id, direction: -1)
                        } label: {
                            Label("Nach oben verschieben", systemImage: "arrow.up")
                        }
                    }
                    if hasNextExercise {
                        Button {
                            activeWorkoutManager.moveExercise(workoutExerciseId: exerciseDetail.id, direction: 1)
                        } label: {
                            Label("Nach unten verschieben", systemImage: "arrow.down")
                        }
                    }

                    Divider()

                    if hasNextExercise {
                        Button {
                            activeWorkoutManager.linkSupersetWithNext(workoutExerciseId: exerciseDetail.id)
                        } label: {
                            Label("Mit nächster als Supersatz", systemImage: "link")
                        }
                    }
                    if supersetGroup != nil {
                        Button {
                            activeWorkoutManager.clearSuperset(workoutExerciseId: exerciseDetail.id)
                        } label: {
                            Label("Supersatz lösen", systemImage: "link.badge.plus")
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        activeWorkoutManager.removeExercise(workoutExerciseId: exerciseDetail.id)
                    } label: {
                        Label("Übung entfernen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            // Gym-specific Setup Note
            if let note = exerciseDetail.setupNote, !note.isEmpty {
                Button {
                    setupNoteDraft = note
                    setupNoteTarget = exerciseDetail
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundColor(.orange)
                        Text(note)
                            .font(.caption)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        if let gymName = gymName {
                            Text(gymName)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.orange.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
            }

            // Double Progression Suggestion
            if let suggestion = exerciseDetail.progressionSuggestion {
                HStack(spacing: 6) {
                    Image(systemName: suggestion.isWeightIncrease ? "arrow.up.right.circle.fill" : "sparkles")
                        .font(.caption)
                        .foregroundColor(suggestion.isWeightIncrease ? .green : .blue)
                    Text(suggestion.message)
                        .font(.caption)
                        .foregroundColor(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background((suggestion.isWeightIncrease ? Color.green : Color.blue).opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 12)
            }

            // Column headers
            HStack(spacing: 6) {
                Text("Satz")
                    .frame(width: 30, alignment: .center)
                Text("Vorher")
                    .frame(maxWidth: .infinity, alignment: .center)
                Text(exerciseDetail.exercise.isPerSide ? "kg/Seite" : "kg")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 64, alignment: .center)
                Text("Wdh.")
                    .frame(width: 48, alignment: .center)
                Text("RIR")
                    .frame(width: 34, alignment: .center)
                Image(systemName: "checkmark")
                    .frame(width: 32, alignment: .center)
            }
            .font(.caption2)
            .fontWeight(.semibold)
            .foregroundColor(.secondary)
            .padding(.horizontal, 14)

            VStack(spacing: 4) {
                ForEach(exerciseDetail.sets) { set in
                    WorkoutSetRowView(
                        set: set,
                        previous: exerciseDetail.previousSets[set.setOrder],
                        isPR: exerciseDetail.isLivePR(set),
                        onUpdate: { updated in
                            activeWorkoutManager.updateSet(updated)
                        },
                        onToggleComplete: {
                            activeWorkoutManager.toggleSetCompleted(
                                set,
                                exerciseDetail: exerciseDetail,
                                previous: exerciseDetail.previousSets[set.setOrder]
                            )
                        },
                        onDelete: {
                            activeWorkoutManager.deleteSet(
                                id: set.id,
                                workoutExerciseId: exerciseDetail.id
                            )
                        },
                        onOpenPlateCalculator: {
                            openPlateCalculator(for: exerciseDetail, set: set)
                        }
                    )
                }
            }
            .padding(.horizontal, 4)

            Button {
                activeWorkoutManager.addSet(to: exerciseDetail.id)
            } label: {
                Label("Satz hinzufügen", systemImage: "plus")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    supersetGroup.map { supersetColor(for: $0).opacity(0.6) } ?? Color.primary.opacity(0.06),
                    lineWidth: supersetGroup != nil ? 2 : 1
                )
        )
    }

    private func openPlateCalculator(for exerciseDetail: WorkoutExerciseDetail, set: WorkoutSet?) {
        dismissKeyboard()
        let chosenSet = set
            ?? exerciseDetail.sets.first(where: { !$0.isCompleted && $0.setType != .warmup })
            ?? exerciseDetail.sets.first(where: { !$0.isCompleted })
            ?? exerciseDetail.sets.last

        let fallbackPrev = chosenSet.flatMap { exerciseDetail.previousSets[$0.setOrder]?.weightKg }
        let initialWeight = chosenSet?.weightKg
            ?? fallbackPrev
            ?? exerciseDetail.sets.compactMap({ $0.weightKg }).max()
            ?? 60

        let barOverride: Double?
        let lowerName = exerciseDetail.exercise.name.lowercased()
        if exerciseDetail.exercise.equipment == .machine {
            barOverride = 0
        } else if lowerName.contains("sz") || lowerName.contains("ez") {
            barOverride = 10
        } else {
            barOverride = nil
        }

        activeSheet = .plateCalculator(PlateCalculatorTarget(
            initialWeightKg: initialWeight,
            exerciseName: exerciseDetail.exercise.name,
            defaultBarWeightOverride: barOverride,
            targetSet: chosenSet
        ))
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

struct ActiveWorkoutView_Previews: PreviewProvider {
    static var previews: some View {
        let db = AppDatabase.makeInMemory()
        ActiveWorkoutView()
            .environmentObject(ActiveWorkoutManager(database: db))
            .environmentObject(ExerciseStore(database: db))
            .environmentObject(RestTimerManager())
            .environmentObject(GymStore(database: db))
            .environmentObject(CardioStore(database: db))
            .environmentObject(HeartRateReceiver(autoStart: false))
            .environmentObject(HealthKitService(autoStart: false))
    }
}
