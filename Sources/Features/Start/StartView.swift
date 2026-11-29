import SwiftUI

struct StartView: View {
    @EnvironmentObject private var routineStore: RoutineStore
    @EnvironmentObject private var activeWorkoutManager: ActiveWorkoutManager
    @EnvironmentObject private var activeCardioManager: ActiveCardioManager
    @EnvironmentObject private var historyStore: HistoryStore
    @EnvironmentObject private var cardioStore: CardioStore
    @EnvironmentObject private var bodyweightStore: BodyweightStore
    @EnvironmentObject private var gymStore: GymStore
    @EnvironmentObject private var nutritionStore: NutritionStore
    @EnvironmentObject private var themeManager: ThemeManager
    @ObservedObject private var weekStore = TrainingWeekStore.shared

    private enum ActiveStartSheet: Identifiable {
        case weekPlan
        case createRoutine
        case editRoutine(RoutineWithExercises)
        case cardioForm
        case manageGyms

        var id: String {
            switch self {
            case .weekPlan: return "week-plan"
            case .createRoutine: return "create-routine"
            case .editRoutine(let item): return "edit-routine-\(item.id)"
            case .cardioForm: return "cardio-form"
            case .manageGyms: return "manage-gyms"
            }
        }
    }

    @State private var activeSheet: ActiveStartSheet? = nil
    @State private var routineToDelete: RoutineWithExercises? = nil
    @State private var isShowingAlreadyActiveAlert: Bool = false

    private var progressSummary: UserProgressSummary {
        ProgressEngine.compute(
            workouts: historyStore.completedWorkouts,
            cardioSessions: cardioStore.sessions,
            bodyweightEntries: bodyweightStore.entries
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TimelineView(.everyMinute) { context in
                        TodayTrainingCard(
                            overview: TrainingWeekOverview(
                                plan: weekStore.plan,
                                routines: routineStore.routines,
                                cardioPlans: cardioStore.plans,
                                workouts: historyStore.completedWorkouts,
                                cardioSessions: cardioStore.sessions,
                                now: max(context.date, Date())
                            ),
                            editWeek: { activeSheet = .weekPlan },
                            startRoutine: { item in
                                if activeWorkoutManager.hasActiveWorkout {
                                    activeWorkoutManager.isPresentingSheet = true
                                } else {
                                    activeWorkoutManager.startWorkout(from: item, gymId: gymStore.selectedGymId)
                                }
                            },
                            startCardio: startPlannedCardio
                        )
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }

                Section {
                    heroQuickStartCard
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                }

                Section {
                    weeklyDigestCard
                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                        .listRowBackground(Color.clear)
                }

                Section(
                    header: HStack {
                        Text("Meine Routinen")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                        Button {
                            activeSheet = .createRoutine
                        } label: {
                            Label("Neue Routine", systemImage: "plus")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .textCase(nil)
                        }
                    }
                ) {
                    if routineStore.routines.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "list.bullet.rectangle.portrait")
                                .font(.system(size: 32))
                                .foregroundColor(.accentColor)
                            Text("Noch keine Routinen")
                                .font(.headline)
                            Text("Erstelle deine erste Trainingsvorlage (z. B. Push A oder Ganzkörper).")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                            Button("Erste Routine erstellen") {
                                activeSheet = .createRoutine
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 4)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    } else {
                        ForEach(routineStore.routines) { item in
                            RoutineCardRow(
                                item: item,
                                onStart: {
                                    if activeWorkoutManager.hasActiveWorkout {
                                        isShowingAlreadyActiveAlert = true
                                    } else {
                                        activeWorkoutManager.startWorkout(from: item, gymId: gymStore.selectedGymId, isDeload: false)
                                    }
                                },
                                onStartDeload: {
                                    if activeWorkoutManager.hasActiveWorkout {
                                        isShowingAlreadyActiveAlert = true
                                    } else {
                                        activeWorkoutManager.startWorkout(from: item, gymId: gymStore.selectedGymId, isDeload: true)
                                    }
                                },
                                onEdit: {
                                    activeSheet = .editRoutine(item)
                                },
                                onDelete: {
                                    routineToDelete = item
                                }
                            )
                        }
                        .onMove { source, destination in
                            routineStore.moveRoutines(from: source, to: destination)
                        }
                    }
                }

                Section(
                    header: Text("Mein Cardio-Plan")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                ) {
                    CardioPlansSectionView(
                        onStartSession: startPlannedCardio,
                        compactForStartTab: true,
                        startCollapsed: themeManager.compactStartScreen
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("PeakLog")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if routineStore.routines.count > 1 {
                        EditButton()
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        activeSheet = .createRoutine
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                    .accessibilityLabel("Neue Routine")
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .weekPlan:
                    TrainingWeekEditorView(plan: weekStore.plan) { weekStore.plan = $0 }
                        .tint(themeManager.preset.accentColor)
                        .preferredColorScheme(themeManager.appearance.colorScheme)
                case .createRoutine:
                    RoutineEditorView(nextSortOrder: routineStore.routines.count) { routine, exercises in
                        routineStore.saveRoutine(routine, exercises: exercises)
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                case .editRoutine(let item):
                    RoutineEditorView(
                        existingRoutine: item,
                        nextSortOrder: routineStore.routines.count
                    ) { routine, exercises in
                        routineStore.saveRoutine(routine, exercises: exercises)
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                case .cardioForm:
                    CardioFormView { session in
                        cardioStore.save(session)
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                case .manageGyms:
                    NavigationStack {
                        GymsManagementView()
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Fertig") { activeSheet = nil }
                                }
                            }
                    }
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
                }
            }
            .alert(
                "Routine löschen?",
                isPresented: Binding(
                    get: { routineToDelete != nil },
                    set: { isPresented in
                        if !isPresented { routineToDelete = nil }
                    }
                ),
                presenting: routineToDelete
            ) { item in
                Button("Löschen", role: .destructive) {
                    routineStore.deleteRoutine(id: item.id)
                    routineToDelete = nil
                }
                Button("Abbrechen", role: .cancel) {
                    routineToDelete = nil
                }
            } message: { item in
                Text("Die Routine „\(item.routine.name)“ wird entfernt. Vergangene Workouts bleiben im Verlauf erhalten.")
            }
            .alert("Workout läuft bereits", isPresented: $isShowingAlreadyActiveAlert) {
                Button("Laufendes Workout öffnen") {
                    activeWorkoutManager.isPresentingSheet = true
                }
                Button("Abbrechen", role: .cancel) {}
            } message: {
                Text("Du hast aktuell ein aktives Workout. Beende oder verwirf es zuerst, bevor du ein neues startest.")
            }
            .alert(
                "Fehler",
                isPresented: Binding(
                    get: { routineStore.errorMessage != nil || activeWorkoutManager.errorMessage != nil },
                    set: { isPresented in
                        if !isPresented {
                            routineStore.errorMessage = nil
                            activeWorkoutManager.errorMessage = nil
                        }
                    }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(routineStore.errorMessage ?? activeWorkoutManager.errorMessage ?? "")
            }
        }
    }

    private func startPlannedCardio(_ planned: CardioPlanSession) {
        if activeCardioManager.hasActiveSession {
            activeCardioManager.isPresentingSheet = true
        } else {
            activeCardioManager.start(plannedSession: planned)
        }
    }

    private var heroQuickStartCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("Level \(progressSummary.level)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.22))
                        .foregroundColor(.white)
                        .clipShape(Capsule())

                    if progressSummary.weeklyStreak > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.caption2)
                            Text("\(progressSummary.weeklyStreak) Wo. Streak")
                                .font(.caption)
                                .fontWeight(.bold)
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.32))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }

                    Spacer(minLength: 4)

                    Menu {
                        Button {
                            gymStore.selectedGymId = nil
                        } label: {
                            HStack {
                                Text("Kein bestimmtes Gym")
                                if gymStore.selectedGymId == nil {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }

                        if !gymStore.gyms.isEmpty {
                            Divider()
                            ForEach(gymStore.gyms) { gym in
                                Button {
                                    gymStore.selectedGymId = gym.id
                                } label: {
                                    HStack {
                                        Text(gym.name)
                                        if gymStore.selectedGymId == gym.id {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        }

                        Divider()
                        Button {
                            activeSheet = .manageGyms
                        } label: {
                            Label("Gyms verwalten…", systemImage: "plus.circle")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.caption2)
                            Text(gymStore.selectedGym?.name ?? "Gym")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.20))
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                    }
                }

                Text("Schnellstart")
                    .font(.title3)
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .padding(.top, 2)

                Text("\(progressSummary.rankTitle) · \(progressSummary.sessionsThisWeek) Trainings diese Woche")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.85))
            }

            HStack(spacing: 10) {
                Button {
                    if activeWorkoutManager.hasActiveWorkout {
                        isShowingAlreadyActiveAlert = true
                    } else {
                        activeWorkoutManager.startEmptyWorkout(gymId: gymStore.selectedGymId)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                        Text("Kraft starten")
                            .fontWeight(.semibold)
                    }
                    .font(.subheadline)
                    .foregroundColor(themeManager.preset.accentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Menu {
                    Button {
                        if activeCardioManager.hasActiveSession {
                            activeCardioManager.isPresentingSheet = true
                        } else {
                            activeCardioManager.start()
                        }
                    } label: {
                        Label(
                            activeCardioManager.hasActiveSession ? "Laufendes Cardio öffnen" : "Live Cardio-Timer",
                            systemImage: "stopwatch.fill"
                        )
                    }
                    Button {
                        activeSheet = .cardioForm
                    } label: {
                        Label("Cardio manuell eintragen", systemImage: "plus.circle")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill")
                        Text("Cardio")
                            .fontWeight(.semibold)
                    }
                    .font(.subheadline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(Color.white.opacity(0.20))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
        .padding(16)
        .background(themeManager.preset.heroGradient)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: themeManager.preset.accentColor.opacity(0.22), radius: 8, x: 0, y: 4)
    }

    private var weeklyDigestCard: some View {
        let cal = Calendar.current
        let now = Date()
        let weekAgo = cal.date(byAdding: .day, value: -7, to: now) ?? now
        let twoWeeksAgo = cal.date(byAdding: .day, value: -14, to: now) ?? now

        let thisWeekWorkouts = historyStore.completedWorkouts.filter { $0.workout.startedAt >= weekAgo }
        let prevWeekWorkouts = historyStore.completedWorkouts.filter {
            $0.workout.startedAt >= twoWeeksAgo && $0.workout.startedAt < weekAgo
        }
        let thisWeekVolume = thisWeekWorkouts.reduce(0.0) { $0 + $1.totalVolumeKg }
        let prevWeekVolume = prevWeekWorkouts.reduce(0.0) { $0 + $1.totalVolumeKg }

        let volumeDeltaText: String? = {
            guard prevWeekVolume > 0, thisWeekVolume > 0 else { return nil }
            let pct = ((thisWeekVolume - prevWeekVolume) / prevWeekVolume) * 100.0
            let sign = pct >= 0 ? "+" : ""
            return "\(sign)\(Int(round(pct)))% vs. Vorwoche"
        }()

        let thisWeekCardio = cardioStore.sessions.filter { $0.startedAt >= weekAgo }.count
        let avgKcal = nutritionStore.averageWeeklyCalories
        let avgProtein = nutritionStore.averageWeeklyProtein

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .foregroundColor(.accentColor)
                    Text("Wochenrückblick (7 Tage)")
                }
                .font(.subheadline)
                .fontWeight(.semibold)
                Spacer()
                if let delta = volumeDeltaText {
                    Text(delta)
                        .font(.caption2)
                        .fontWeight(.bold)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.14))
                        .foregroundColor(.green)
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 8) {
                digestTile(
                    value: "\(thisWeekWorkouts.count + thisWeekCardio)",
                    label: "Sessions",
                    color: .blue
                )
                digestTile(
                    value: thisWeekVolume >= 1000
                        ? String(format: "%.1ft", thisWeekVolume / 1000.0)
                        : "\(Int(round(thisWeekVolume))) kg",
                    label: "Volumen",
                    color: .indigo
                )
                digestTile(
                    value: avgKcal > 0 ? "\(avgKcal)" : "–",
                    label: "Ø kcal",
                    color: .orange
                )
                digestTile(
                    value: avgProtein > 0 ? "\(avgProtein)g" : "–",
                    label: "Ø Eiweiß",
                    color: .green
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard(padding: 12)
    }

    private func digestTile(value: String, label: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline)
                .fontWeight(.bold)
                .foregroundColor(color)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(color.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct RoutineCardRow: View {
    let item: RoutineWithExercises
    let onStart: () -> Void
    let onStartDeload: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var exerciseSummary: String {
        if item.exercises.isEmpty {
            return "Noch keine Übungen"
        }
        return item.exercises
            .prefix(4)
            .map { "\($0.routineExercise.targetSets)× \($0.exercise.name)" }
            .joined(separator: "\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.routine.name)
                        .font(.headline)
                    if let notes = item.routine.notes, !notes.isEmpty {
                        Text(notes)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                Menu {
                    Button {
                        onStartDeload()
                    } label: {
                        Label("Als Deload starten (−20 %)", systemImage: "battery.75")
                    }
                    Divider()
                    Button {
                        onEdit()
                    } label: {
                        Label("Bearbeiten", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(.secondary)
                        .padding(.leading, 8)
                }
            }

            if !item.exercises.isEmpty {
                HStack(spacing: 6) {
                    ForEach(item.exercises.prefix(5)) { ex in
                        ExerciseThumbnailView(exercise: ex.exercise, size: 30)
                    }
                    if item.exercises.count > 5 {
                        Text("+\(item.exercises.count - 5)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                            .frame(width: 30, height: 30)
                            .background(Color(uiColor: .tertiarySystemFill))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            Text(exerciseSummary)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(4)

            HStack {
                Text("\(item.exercises.count) Übungen · \(item.totalSets) Sätze")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)

                Spacer()

                Button {
                    onStart()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.caption)
                        Text("Starten")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            onEdit()
        }
    }
}

struct StartView_Previews: PreviewProvider {
    static var previews: some View {
        let db = AppDatabase.makeInMemory()
        StartView()
            .environmentObject(RoutineStore(database: db))
            .environmentObject(ExerciseStore(database: db))
            .environmentObject(ActiveWorkoutManager(database: db))
            .environmentObject(ActiveCardioManager())
            .environmentObject(HistoryStore(database: db))
            .environmentObject(CardioStore(database: db))
            .environmentObject(BodyweightStore(database: db))
            .environmentObject(GymStore(database: db))
            .environmentObject(NutritionStore(database: db))
            .environmentObject(ThemeManager())
    }
}
