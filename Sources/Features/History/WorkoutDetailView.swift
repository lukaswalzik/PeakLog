import Charts
import SwiftUI
import UIKit

struct WorkoutDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var historyStore: HistoryStore
    @EnvironmentObject private var cardioStore: CardioStore
    @EnvironmentObject private var routineStore: RoutineStore
    @EnvironmentObject private var activeCardioManager: ActiveCardioManager
    @EnvironmentObject private var ouraRingManager: OuraRingManager
    @EnvironmentObject private var themeManager: ThemeManager

    let detail: WorkoutDetail

    private enum ActiveDetailSheet: Identifiable {
        case editWorkout
        case addCardioManual
        case editCardio(CardioSession)

        var id: String {
            switch self {
            case .editWorkout: return "edit-workout"
            case .addCardioManual: return "add-cardio-manual"
            case .editCardio(let session): return "edit-cardio-\(session.id)"
            }
        }
    }

    @State private var isShowingDeleteAlert: Bool = false
    @State private var isShowingSaveRoutineAlert: Bool = false
    @State private var routineNameDraft: String = ""
    @State private var routineSavedToast: String? = nil
    @State private var cardioToDelete: CardioSession? = nil
    @State private var activeSheet: ActiveDetailSheet? = nil
    @State private var heartRateSamples: [WorkoutHeartRateSample] = []

    private var currentDetail: WorkoutDetail {
        historyStore.completedWorkouts.first(where: { $0.id == detail.id }) ?? detail
    }

    private struct HRChartPoint: Identifiable {
        let id: Int
        let timestamp: Date
        let bpm: Int
    }

    private var linkedCardioSessions: [CardioSession] {
        cardioStore.sessions(forWorkoutId: currentDetail.id)
    }

    private var sameDayStandaloneCardio: [CardioSession] {
        cardioStore.standaloneSessions.filter {
            Calendar.current.isDate($0.startedAt, inSameDayAs: currentDetail.workout.startedAt)
        }
    }

    private var strengthDurationSeconds: Int {
        let end = currentDetail.workout.finishedAt ?? currentDetail.workout.startedAt
        return max(0, Int(end.timeIntervalSince(currentDetail.workout.startedAt)))
    }

    private var totalCardioSeconds: Int {
        linkedCardioSessions.reduce(0) { $0 + $1.durationSeconds }
    }

    private var durationText: String {
        let totalSecs = strengthDurationSeconds + totalCardioSeconds
        let end = currentDetail.workout.startedAt.addingTimeInterval(TimeInterval(totalSecs))
        return Formatters.elapsedDuration(from: currentDetail.workout.startedAt, to: end)
    }

    private var resolvedAvgHR: Int? {
        if let avg = currentDetail.workout.avgHeartRate { return avg }
        guard !heartRateSamples.isEmpty else { return nil }
        let sum = heartRateSamples.reduce(0) { $0 + $1.bpm }
        return Int((Double(sum) / Double(heartRateSamples.count)).rounded())
    }

    private var resolvedMaxHR: Int? {
        currentDetail.workout.maxHeartRate ?? heartRateSamples.map { $0.bpm }.max()
    }

    private var resolvedMinHR: Int? {
        currentDetail.workout.minHeartRate ?? heartRateSamples.map { $0.bpm }.min()
    }

    private var hasHeartRateData: Bool {
        resolvedAvgHR != nil || !heartRateSamples.isEmpty
    }

    private var chartPoints: [HRChartPoint] {
        guard !heartRateSamples.isEmpty else { return [] }
        let maxPoints = 180
        if heartRateSamples.count <= maxPoints {
            return heartRateSamples.enumerated().map { idx, sample in
                HRChartPoint(id: idx, timestamp: sample.recordedAt, bpm: sample.bpm)
            }
        }
        let bucketSize = Double(heartRateSamples.count) / Double(maxPoints)
        var points: [HRChartPoint] = []
        points.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let start = Int(Double(i) * bucketSize)
            let end = min(heartRateSamples.count, Int(Double(i + 1) * bucketSize))
            guard start < end else { continue }
            let slice = heartRateSamples[start..<end]
            let avgBpm = Int((Double(slice.reduce(0) { $0 + $1.bpm }) / Double(slice.count)).rounded())
            let midTimestamp = slice[start + slice.count / 2].recordedAt
            points.append(HRChartPoint(id: i, timestamp: midTimestamp, bpm: avgBpm))
        }
        return points
    }

    private var chartYDomain: ClosedRange<Int> {
        let minVal = resolvedMinHR ?? 60
        let maxVal = resolvedMaxHR ?? 160
        let lower = max(30, minVal - 10)
        let upper = min(240, max(lower + 20, maxVal + 10))
        return lower...upper
    }

    private var zoneCounts: [(zone: HeartRateZone, count: Int)] {
        guard !heartRateSamples.isEmpty else { return [] }
        var counts: [HeartRateZone: Int] = [:]
        for sample in heartRateSamples {
            if let zone = HeartRateZone.zone(for: sample.bpm, maxHR: cardioStore.maxHeartRate) {
                counts[zone, default: 0] += 1
            }
        }
        return HeartRateZone.allCases.compactMap { zone in
            guard let count = counts[zone], count > 0 else { return nil }
            return (zone, count)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let toast = routineSavedToast {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(toast)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .padding(12)
                    .background(Color.green.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                summaryCard

                if let ouraContext = ouraRingManager.readinessContext(for: currentDetail.workout.startedAt) {
                    ouraRecoveryContextCard(ouraContext)
                }

                if hasHeartRateData {
                    heartRateCard
                }

                cardioSection

                VStack(alignment: .leading, spacing: 12) {
                    if !linkedCardioSessions.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "dumbbell.fill")
                                .foregroundColor(.accentColor)
                            Text("Krafttraining")
                                .font(.headline)
                        }
                        .padding(.horizontal, 4)
                    }

                    if currentDetail.exercises.isEmpty {
                        EmptyStateView(
                            systemImage: "dumbbell",
                            title: "Keine abgeschlossenen Sätze",
                            message: "In diesem Workout wurden keine Sätze abgeschlossen."
                        )
                    } else {
                        ForEach(currentDetail.exercises) { exerciseDetail in
                            exerciseCard(exerciseDetail)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(currentDetail.workout.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    activeSheet = .editWorkout
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("Workout bearbeiten")

                Menu {
                    if !currentDetail.exercises.isEmpty {
                        Button {
                            afterMenuDismissal {
                                routineNameDraft = currentDetail.workout.name
                                isShowingSaveRoutineAlert = true
                            }
                        } label: {
                            Label("Als Routine speichern", systemImage: "bookmark.fill")
                        }
                    }
                    Button(role: .destructive) {
                        afterMenuDismissal {
                            isShowingDeleteAlert = true
                        }
                    } label: {
                        Label("Workout löschen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("Weitere Aktionen")
            }
        }
        .onAppear {
            heartRateSamples = historyStore.fetchHeartRateSamples(forWorkoutId: currentDetail.id)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .editWorkout:
                EditCompletedWorkoutView(detail: currentDetail)
                    .tint(themeManager.preset.accentColor)
                    .preferredColorScheme(themeManager.appearance.colorScheme)
            case .addCardioManual:
                CardioFormView(
                    prefilledSession: CardioSession(
                        activityType: .walking,
                        startedAt: currentDetail.workout.finishedAt ?? currentDetail.workout.startedAt,
                        durationSeconds: 1200
                    ),
                    defaultWorkoutId: currentDetail.id
                ) { session in
                    cardioStore.save(session)
                }
                .tint(themeManager.preset.accentColor)
                .preferredColorScheme(themeManager.appearance.colorScheme)
            case .editCardio(let session):
                CardioFormView(existingSession: session) { updated in
                    cardioStore.save(updated)
                }
                .tint(themeManager.preset.accentColor)
                .preferredColorScheme(themeManager.appearance.colorScheme)
            }
        }
        .alert("Als Routine speichern", isPresented: $isShowingSaveRoutineAlert) {
            TextField("Name der Routine", text: $routineNameDraft)
            Button("Speichern") {
                saveWorkoutAsRoutine()
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erstellt eine neue Trainingsvorlage mit allen \(currentDetail.exercises.count) Übungen aus diesem Workout.")
        }
        .background(
            Color.clear
                .alert("Workout löschen?", isPresented: $isShowingDeleteAlert) {
                    Button("Löschen", role: .destructive) {
                        historyStore.deleteWorkout(id: currentDetail.id)
                        dismiss()
                    }
                    Button("Abbrechen", role: .cancel) {}
                } message: {
                    Text("Dieses abgeschlossene Training wird dauerhaft aus deinem Verlauf entfernt.")
                }
        )
        .background(
            Color.clear
                .alert(
                    "Cardio-Einheit löschen?",
                    isPresented: Binding(
                        get: { cardioToDelete != nil },
                        set: { if !$0 { cardioToDelete = nil } }
                    ),
                    presenting: cardioToDelete
                ) { session in
                    Button("Löschen", role: .destructive) {
                        cardioStore.delete(id: session.id)
                        cardioToDelete = nil
                    }
                    Button("Abbrechen", role: .cancel) {
                        cardioToDelete = nil
                    }
                } message: { session in
                    Text("Die Cardio-Einheit „\(session.activityType.displayName)“ wird dauerhaft gelöscht.")
                }
        )
    }

    private func saveWorkoutAsRoutine() {
        let trimmed = routineNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let routineName = trimmed.isEmpty ? currentDetail.workout.name : trimmed
        let routine = Routine(
            name: routineName,
            notes: currentDetail.workout.notes,
            sortOrder: routineStore.routines.count
        )
        let routineExercises: [RoutineExercise] = currentDetail.exercises.enumerated().map { idx, item in
            let workingSets = item.sets.filter { $0.setType != .warmup }
            let targetSets = max(1, workingSets.isEmpty ? item.sets.count : workingSets.count)
            let targetReps = workingSets.first?.reps ?? item.sets.first?.reps ?? 8
            return RoutineExercise(
                routineId: routine.id,
                exerciseId: item.exercise.id,
                sortOrder: idx,
                targetSets: targetSets,
                targetReps: targetReps,
                restSeconds: item.workoutExercise.restSeconds,
                notes: item.workoutExercise.notes
            )
        }
        routineStore.saveRoutine(routine, exercises: routineExercises)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeInOut(duration: 0.25)) {
            routineSavedToast = "Routine „\(routineName)“ unter Start gespeichert"
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Formatters.workoutDate(currentDetail.workout.startedAt))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Spacer()
                if let gymName = currentDetail.gymName {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption2)
                        Text(gymName)
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
                }
            }

            HStack(spacing: 12) {
                MetricTile(title: linkedCardioSessions.isEmpty ? "Dauer" : "Gesamtdauer", value: durationText)
                MetricTile(title: "Sätze", value: "\(currentDetail.completedSetCount)")
                MetricTile(title: "Volumen", value: "\(Formatters.weight(currentDetail.totalVolumeKg)) kg")
            }

            if !linkedCardioSessions.isEmpty {
                let kraftMins = max(1, strengthDurationSeconds / 60)
                let cardioMins = max(1, totalCardioSeconds / 60)
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.caption2)
                    Text("Kombiniertes Training · \(kraftMins) Min Kraft + \(cardioMins) Min Cardio")
                        .font(.caption)
                        .fontWeight(.semibold)
                }
                .foregroundColor(.green)
            }

            if let notes = currentDetail.workout.notes, !notes.isEmpty {
                Divider()
                Text(notes)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var cardioSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "heart.circle.fill")
                        .foregroundColor(.green)
                    Text("Cardio")
                        .font(.headline)
                }

                Spacer()

                Menu {
                    Button {
                        afterMenuDismissal {
                            if activeCardioManager.hasActiveSession {
                                activeCardioManager.linkedWorkoutId = currentDetail.id
                                activeCardioManager.isPresentingSheet = true
                            } else {
                                activeCardioManager.start(linkedWorkoutId: currentDetail.id)
                            }
                        }
                    } label: {
                        Label("Live Cardio-Timer starten", systemImage: "stopwatch.fill")
                    }

                    Button {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            activeSheet = .addCardioManual
                        }
                    } label: {
                        Label("Cardio manuell eintragen", systemImage: "plus.circle")
                    }

                    if !sameDayStandaloneCardio.isEmpty {
                        Divider()
                        ForEach(sameDayStandaloneCardio) { existing in
                            Button {
                                cardioStore.linkSession(existing, toWorkoutId: currentDetail.id)
                            } label: {
                                Label(
                                    "Verknüpfen: \(existing.activityType.displayName) (\(max(1, existing.durationSeconds / 60)) Min)",
                                    systemImage: "link"
                                )
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus.circle.fill")
                            .font(.caption)
                        Text("Cardio hinzufügen")
                            .font(.caption)
                            .fontWeight(.semibold)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.15))
                    .foregroundColor(.green)
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 4)

            if linkedCardioSessions.isEmpty {
                Text("Kein Cardio angehängt. Du kannst direkt einen Live-Timer starten, Cardio nachtragen oder eine Einheit vom selben Tag verknüpfen.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                ForEach(linkedCardioSessions) { session in
                    linkedCardioCard(session)
                }
            }
        }
    }

    private func linkedCardioCard(_ session: CardioSession) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: session.activityType.systemImage)
                    .font(.title3)
                    .foregroundColor(session.activityType.accentColor)
                    .frame(width: 40, height: 40)
                    .background(session.activityType.accentColor.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.activityType.displayName)
                        .font(.headline)
                    Text(Formatters.workoutDate(session.startedAt))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button {
                    activeSheet = .editCardio(session)
                } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline)
                        .foregroundColor(.accentColor)
                        .padding(6)
                        .background(Color.accentColor.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cardio bearbeiten")

                Menu {
                    Button {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            activeSheet = .editCardio(session)
                        }
                    } label: {
                        Label("Bearbeiten", systemImage: "pencil")
                    }
                    Button {
                        cardioStore.linkSession(session, toWorkoutId: nil)
                    } label: {
                        Label("Vom Training trennen", systemImage: "link.badge.minus")
                    }
                    Button(role: .destructive) {
                        afterMenuDismissal {
                            cardioToDelete = session
                        }
                    } label: {
                        Label("Löschen", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text("\(max(1, session.durationSeconds / 60)) min")
                }
                if let dist = session.distanceKm {
                    HStack(spacing: 4) {
                        Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                        Text("\(Formatters.weight(dist)) km")
                    }
                }
                if let avg = session.avgHeartRate {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill")
                        Text("Ø \(avg) bpm")
                    }
                    .foregroundColor(.red)
                }
                if let maxHR = session.maxHeartRate {
                    Text("Max \(maxHR)")
                        .foregroundColor(.secondary)
                }
                if let kcal = session.calories {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                        Text("\(kcal) kcal")
                    }
                    .foregroundColor(.orange)
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)

            if session.totalZoneSeconds > 0 {
                HeartRateZoneBarView(session: session, height: 10)
            }

            if let notes = session.notes, !notes.isEmpty {
                Text(notes)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var heartRateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Herzfrequenz", systemImage: "heart.fill")
                    .font(.headline)
                    .foregroundColor(.red)
                Spacer()
                if !heartRateSamples.isEmpty {
                    Text("\(heartRateSamples.count) Messpunkte")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            HStack(spacing: 10) {
                MetricTile(title: "Ø Puls", value: resolvedAvgHR.map { "\($0) bpm" } ?? "–")
                MetricTile(title: "Max. Puls", value: resolvedMaxHR.map { "\($0) bpm" } ?? "–")
                MetricTile(title: "Min. Puls", value: resolvedMinHR.map { "\($0) bpm" } ?? "–")
            }

            if !heartRateSamples.isEmpty {
                InteractiveDateChart(points: heartRateSamples, date: { $0.recordedAt }, detail: { sample in
                    "\(sample.recordedAt.formatted(date: .omitted, time: .standard)) · \(sample.bpm) bpm · \(HeartRateZone.zone(for: sample.bpm, maxHR: cardioStore.maxHeartRate)?.shortName ?? "Unter Zone 1")"
                }) { selection in
                    Chart {
                        ForEach(chartPoints) { point in
                            AreaMark(
                                x: .value("Zeit", point.timestamp),
                                yStart: .value("Min", chartYDomain.lowerBound),
                                yEnd: .value("BPM", point.bpm)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color.red.opacity(0.28), Color.red.opacity(0.02)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                            LineMark(
                                x: .value("Zeit", point.timestamp),
                                y: .value("BPM", point.bpm)
                            )
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                            .foregroundStyle(Color.red)
                        }

                        if let avg = resolvedAvgHR {
                            RuleMark(y: .value("Durchschnitt", avg))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                .foregroundStyle(Color.secondary.opacity(0.6))
                        }
                        ChartSelectionRule(date: selection)
                    }
                    .chartYScale(domain: chartYDomain)
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                            AxisValueLabel(format: .dateTime.hour().minute())
                        }
                    }
                    .frame(height: 165)
                }
            }

            let zones = zoneCounts
            let totalZoned = zones.reduce(0) { $0 + $1.count }
            if totalZoned > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(zones, id: \.zone.id) { item in
                                let fraction = CGFloat(item.count) / CGFloat(totalZoned)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(item.zone.color)
                                    .frame(width: max(4, geo.size.width * fraction - 2))
                            }
                        }
                    }
                    .frame(height: 8)

                    HStack(spacing: 10) {
                        ForEach(zones, id: \.zone.id) { item in
                            let pct = Int((Double(item.count) / Double(totalZoned) * 100.0).rounded())
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(item.zone.color)
                                    .frame(width: 6, height: 6)
                                Text("\(item.zone.shortName) \(pct)%")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func exerciseCard(_ item: WorkoutExerciseDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ExerciseThumbnailView(exercise: item.exercise, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.exercise.name)
                        .font(.headline)
                        .foregroundColor(.accentColor)
                    HStack(spacing: 6) {
                        Text("\(item.exercise.muscleGroup.displayName) · \(item.exercise.equipment.displayName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if item.exercise.isPerSide {
                            Text("×2 pro Seite")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.14))
                                .foregroundColor(.accentColor)
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            Divider()

            ForEach(item.sets) { workoutSet in
                HStack {
                    Text(workoutSet.setType.shortBadge ?? "\(workoutSet.setOrder)")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(workoutSet.setType == .warmup ? .orange : (workoutSet.setType == .failure ? .red : .primary))
                        .frame(width: 26, height: 26)
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 6))

                    Text(setDescription(workoutSet))
                        .font(.subheadline)
                        .fontWeight(.medium)

                    if let rir = workoutSet.rir {
                        Text("RIR \(rir)")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.12))
                            .foregroundColor(.accentColor)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    if workoutSet.setType != .warmup,
                       let w = workoutSet.weightKg,
                       let r = workoutSet.reps,
                       w > 0, r > 0 {
                        let est1RM = OneRepMaxCalculator.estimatedOneRepMax(weightKg: w, reps: r)
                        Text("1RM ~\(Formatters.weight(est1RM)) kg")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func ouraRecoveryContextCard(_ context: OuraDayWorkoutContext) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Erholungs-Kontext (Oura)", systemImage: "bolt.heart.fill")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.teal)
                Spacer()
                if let score = context.readinessScore {
                    Text("Readiness \(score)/100")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background((score >= 80 ? Color.green : (score >= 65 ? Color.orange : Color.red)).opacity(0.16))
                        .foregroundColor(score >= 80 ? .green : (score >= 65 ? .orange : .red))
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 8) {
                if let sleepMins = context.sleepDurationMinutes, sleepMins > 0 {
                    let h = sleepMins / 60
                    let m = sleepMins % 60
                    MetricTile(title: "Schlaf", value: String(format: "%dh %02dm", h, m))
                }
                if let hrv = context.averageHRVms {
                    MetricTile(title: "HRV", value: "\(Int(hrv.rounded())) ms")
                }
                if let rhr = context.restingHeartRateBPM {
                    MetricTile(title: "Ruhepuls", value: "\(Int(rhr.rounded())) bpm")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func setDescription(_ workoutSet: WorkoutSet) -> String {
        switch (workoutSet.weightKg, workoutSet.reps) {
        case let (w?, r?):
            return "\(Formatters.weight(w)) kg × \(r)"
        case let (nil, r?):
            return "\(r) Wdh."
        case let (w?, nil):
            return "\(Formatters.weight(w)) kg"
        case (nil, nil):
            return "Abgeschlossen"
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(value)
                .font(.subheadline)
                .fontWeight(.semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
