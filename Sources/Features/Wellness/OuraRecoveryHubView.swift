import Charts
import OuraRingCore
import SwiftUI
import UniformTypeIdentifiers

/// Dedicated drill-down hub for local Oura Gen3 recovery, sleep, activity, trends, and AAD walk proposals.
struct OuraRecoveryHubView: View {
    @EnvironmentObject private var ouraRingManager: OuraRingManager
    @EnvironmentObject private var wellnessStore: WellnessStore

    enum HubTab: String, CaseIterable, Identifiable {
        case readiness = "Readiness"
        case sleep = "Schlaf"
        case activity = "Aktivität"

        var id: String { rawValue }
    }

    enum TrendChartMetric: String, CaseIterable, Identifiable {
        case readiness = "Readiness"
        case sleep = "Schlaf (h)"
        case hrv = "HRV"
        case rhr = "Ruhepuls"
        case steps = "Schritte"

        var id: String { rawValue }
    }

    @State private var selectedTab: HubTab = .readiness
    @State private var selectedDayId: String? = nil
    @State private var selectedTrendMetric: TrendChartMetric = .readiness
    @State private var showSuppressedProposals: Bool = false
    @State private var isShowingSettings: Bool = false
    @State private var isShowingQuickImporter: Bool = false
    @State private var importFeedback: String? = nil
    @State private var importError: String? = nil

    private var evaluations: [NightEvaluation] {
        ouraRingManager.healthStore.nightEvaluations
    }

    private var activeEvaluation: NightEvaluation? {
        if let id = selectedDayId, let found = evaluations.first(where: { $0.id == id }) {
            return found
        }
        return evaluations.last
    }

    private var activeSummary: DailyHealthSummary? {
        activeEvaluation?.summary
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                syncStatusHeader

                if let msg = importFeedback {
                    bannerRow(icon: "checkmark.circle.fill", text: msg, color: .green)
                }
                if let err = importError {
                    bannerRow(icon: "exclamationmark.triangle.fill", text: err, color: .orange)
                }
                if ouraRingManager.bleManager.hasSavedPeripheral && !ouraRingManager.bleManager.isAuthKeyValid {
                    Button {
                        isShowingSettings = true
                    } label: {
                        bannerRow(
                            icon: "key.fill",
                            text: "Auth-Key fehlt – tippe hier, um deinen 16-Byte-Hex-Key einmalig einzutragen.",
                            color: .orange
                        )
                    }
                    .buttonStyle(.plain)
                } else if let status = ouraRingManager.bleManager.syncStatusText,
                          !ouraRingManager.bleManager.isSyncing,
                          !status.isEmpty {
                    bannerRow(icon: "exclamationmark.triangle.fill", text: status, color: .orange)
                }

                if ouraRingManager.needsDeloadHint {
                    deloadBanner
                }

                if let eval = activeEvaluation, eval.warningResult.level == .elevatedRisk {
                    earlyWarningCard(eval.warningResult)
                }

                if !ouraRingManager.pendingWalkProposals.isEmpty || !ouraRingManager.suppressedWalkProposals.isEmpty {
                    walkProposalsSection
                }

                if evaluations.isEmpty {
                    emptyOnboardingCard
                } else {
                    dayPickerStrip

                    Picker("Ansicht", selection: $selectedTab) {
                        ForEach(HubTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)

                    if let eval = activeEvaluation {
                        switch selectedTab {
                        case .readiness:
                            readinessDetailSection(eval)
                        case .sleep:
                            sleepDetailSection(eval)
                        case .activity:
                            activityDetailSection(eval)
                        }
                    }

                    trendsCard
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Erholung & Oura")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if ouraRingManager.bleManager.hasSavedPeripheral {
                    Button {
                        ouraRingManager.syncNow()
                    } label: {
                        if ouraRingManager.bleManager.isSyncing {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                    .disabled(ouraRingManager.bleManager.isSyncing || ouraRingManager.healthStore.isLoadingFromDisk)
                    .accessibilityLabel("Synchronisieren")
                }

                Button {
                    isShowingSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Ring & Einstellungen")
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            NavigationStack {
                OuraRingSettingsView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Fertig") { isShowingSettings = false }
                        }
                    }
            }
        }
        .fileImporter(
            isPresented: $isShowingQuickImporter,
            allowedContentTypes: [.json, .data],
            allowsMultipleSelection: false
        ) { result in
            handleImportResult(result)
        }
    }

    // MARK: - Header & Status

    private var syncStatusHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(statusAccentColor.opacity(0.16))
                    .frame(width: 40, height: 40)
                Image(systemName: ouraRingManager.bleManager.isSyncing ? "dot.radiowaves.left.and.right" : "circle.circle.fill")
                    .font(.title3)
                    .foregroundColor(statusAccentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(headerSubtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                if ouraRingManager.bleManager.hasSavedPeripheral && ouraRingManager.bleManager.isAuthKeyValid {
                    ouraRingManager.syncNow()
                } else {
                    isShowingSettings = true
                }
            } label: {
                let buttonTitle: String = {
                    if ouraRingManager.bleManager.isSyncing { return "Läuft…" }
                    if ouraRingManager.bleManager.hasSavedPeripheral && ouraRingManager.bleManager.isAuthKeyValid {
                        return "Sync"
                    }
                    return "Einrichten"
                }()
                Text(buttonTitle)
                    .font(.caption)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(ouraRingManager.bleManager.isSyncing || ouraRingManager.healthStore.isLoadingFromDisk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard(padding: 12)
    }

    private var statusAccentColor: Color {
        if ouraRingManager.bleManager.isSyncing { return .blue }
        if ouraRingManager.bleManager.connectionState == .connected { return .green }
        if !evaluations.isEmpty { return .teal }
        return .secondary
    }

    private var headerTitle: String {
        if ouraRingManager.bleManager.isSyncing {
            return ouraRingManager.bleManager.syncStatusText ?? "Synchronisiere Ring…"
        }
        if let ring = ouraRingManager.ringRegistry.rings.first {
            return ring.alias
        }
        return ouraRingManager.bleManager.connectedRingDisplayName ?? "Oura Ring Gen3 (Lokal)"
    }

    private var headerSubtitle: String {
        if ouraRingManager.healthStore.isLoadingFromDisk {
            return ouraRingManager.healthStore.loadingStatusText ?? "Lade lokale Ringdaten…"
        }
        var parts: [String] = []
        if let lastSync = ouraRingManager.healthStore.lastSyncDate {
            parts.append("Sync: \(Formatters.workoutDate(lastSync))")
        }
        if let batt = ouraRingManager.latestBatteryPercent {
            parts.append("\(batt)% Akku")
        }
        parts.append("\(evaluations.count) Tage")
        return parts.joined(separator: " · ")
    }

    private var deloadBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "battery.25")
                .font(.title2)
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Recovery- & Deload-Hinweis")
                    .font(.subheadline)
                    .fontWeight(.bold)
                Text("Dein Readiness-Score lag 3 Tage in Folge unter 65. Überlege dir heute eine leichtere Deload-Einheit (−20 %) oder einen Ruhetag.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    private func earlyWarningCard(_ warning: EarlyWarningResult) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.shield.fill")
                .font(.title2)
                .foregroundColor(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text(warning.headline)
                    .font(.subheadline)
                    .fontWeight(.bold)
                if let body = warning.bodyText {
                    Text(body)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    // MARK: - AAD Walk Proposals (with PeakLog Overlap Suppression)

    private var walkProposalsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Erkannte Spaziergänge & Bewegung", systemImage: "figure.walk.motion")
                    .font(.headline)
                Spacer()
                if !ouraRingManager.pendingWalkProposals.isEmpty {
                    Text("\(ouraRingManager.pendingWalkProposals.count) offen")
                        .font(.caption2)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.16))
                        .foregroundColor(.green)
                        .clipShape(Capsule())
                }
            }

            if ouraRingManager.pendingWalkProposals.isEmpty {
                Text("Alle erkannten Phasen der letzten 7 Tage wurden bereits geprüft oder sind durch PeakLog-Workouts abgedeckt.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(ouraRingManager.pendingWalkProposals) { proposal in
                    proposalRow(proposal, isSuppressed: false)
                }
            }

            if !ouraRingManager.suppressedWalkProposals.isEmpty {
                DisclosureGroup(
                    "Durch PeakLog-Training abgedeckt (\(ouraRingManager.suppressedWalkProposals.count))",
                    isExpanded: $showSuppressedProposals
                ) {
                    VStack(spacing: 8) {
                        ForEach(ouraRingManager.suppressedWalkProposals) { proposal in
                            proposalRow(proposal, isSuppressed: true)
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    private func proposalRow(_ proposal: OuraWalkProposal, isSuppressed: Bool) -> some View {
        let w = proposal.workout
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: w.systemImage)
                    .font(.body)
                    .foregroundColor(isSuppressed ? .secondary : .green)
                    .frame(width: 32, height: 32)
                    .background((isSuppressed ? Color.secondary : Color.green).opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(w.title)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    Text("\(Self.timeWindowLabel(start: w.start, end: w.end)) · \(w.durationMinutes) Min.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                if !isSuppressed {
                    Button {
                        ouraRingManager.dismissWalkProposal(proposal)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(6)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Verwerfen")
                }
            }

            HStack(spacing: 10) {
                if let steps = w.steps {
                    Label("\(steps) Schr.", systemImage: "figure.walk")
                }
                if let km = w.estimatedDistanceKm, km >= 0.1 {
                    Label(String(format: "%.2f km", km), systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                }
                Label("\(w.estimatedCalories) kcal", systemImage: "flame.fill")
                if let hr = w.averageHRBPM {
                    Label("Ø \(hr) bpm", systemImage: "heart.fill")
                }
            }
            .font(.caption2)
            .foregroundColor(.secondary)

            if let reason = proposal.overlapReason {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.caption2)
                        .foregroundColor(.blue)
                    Text(reason)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Trotzdem speichern") {
                        ouraRingManager.confirmWalkProposal(proposal)
                    }
                    .font(.caption2)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        ouraRingManager.confirmWalkProposal(proposal)
                    } label: {
                        Label("Als Spaziergang übernehmen", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)

                    Menu {
                        Button("Gehen / Spaziergang") {
                            ouraRingManager.confirmWalkProposal(proposal, activityType: .walking)
                        }
                        Button("Laufen") {
                            ouraRingManager.confirmWalkProposal(proposal, activityType: .running)
                        }
                        Button("Radfahren") {
                            ouraRingManager.confirmWalkProposal(proposal, activityType: .cycling)
                        }
                        Button("Sonstiges Cardio") {
                            ouraRingManager.confirmWalkProposal(proposal, activityType: .other)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding(10)
        .background(Color(uiColor: .tertiarySystemGroupedBackground).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Day Picker

    private var dayPickerStrip: some View {
        let recent = Array(evaluations.suffix(14).reversed())
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recent) { eval in
                    let isSelected = activeEvaluation?.id == eval.id
                    Button {
                        selectedDayId = eval.id
                    } label: {
                        VStack(spacing: 2) {
                            Text(eval.summary.shortDateLabel)
                                .font(.caption2)
                                .fontWeight(.semibold)
                            Text(eval.summary.readinessScore.map { "\($0)" } ?? "–")
                                .font(.caption)
                                .fontWeight(.bold)
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(isSelected ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
                        .foregroundColor(isSelected ? .white : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 1: Readiness & Baselines

    private func readinessDetailSection(_ eval: NightEvaluation) -> some View {
        let analysis = BaselineEngine.analyzeReadiness(from: eval)
        let s = eval.summary

        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tagesform (\(eval.id))")
                            .font(.headline)
                        Text(analysis.baselineDaysCount >= 3
                             ? "14-Tage-Baseline (\(analysis.baselineDaysCount) Nächte)"
                             : "Baseline im Aufbau")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(analysis.overallScore.map { "\($0)/100" } ?? "–")
                        .font(.title2)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(scoreColor(analysis.overallScore))
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    vitalTile(
                        title: "Ruhepuls",
                        value: s.restingHeartRateBPM.map { "\(Int($0.rounded())) bpm" } ?? "–",
                        delta: analysis.restingHR.deviation.map { String(format: "%+.1f bpm", $0) },
                        icon: "heart.fill",
                        color: .red
                    )
                    vitalTile(
                        title: "Ø HRV (RMSSD)",
                        value: s.averageHRVms.map { "\(Int($0.rounded())) ms" } ?? "–",
                        delta: analysis.hrv.deviation.map { String(format: "%+.0f ms", $0) },
                        icon: "waveform.path.ecg",
                        color: .purple
                    )
                    vitalTile(
                        title: "Hauttemp.-Delta",
                        value: s.skinTempDeviationC.map { String(format: "%+.2f °C", $0) } ?? "–",
                        delta: s.averageSkinTempC.map { String(format: "%.1f °C", $0) },
                        icon: "thermometer.medium",
                        color: .orange
                    )
                    vitalTile(
                        title: "SpO2 / Atemfreq.",
                        value: s.averageSpO2Percent.map { String(format: "%.1f %%", $0) }
                            ?? (s.descriptiveRespirationRate.map { String(format: "%.1f /min", $0) } ?? "–"),
                        delta: s.descriptiveRespirationRate.map { String(format: "%.1f Atemz./min", $0) },
                        icon: "lungs.fill",
                        color: .cyan
                    )
                }

                if !analysis.contributors.isEmpty {
                    Divider()
                    VStack(spacing: 8) {
                        ForEach(analysis.contributors) { contrib in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Label(contrib.title, systemImage: contrib.systemImage)
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                    Spacer()
                                    Text(contrib.score.map { "\($0)" } ?? "–")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .monospacedDigit()
                                        .foregroundColor(scoreColor(contrib.score))
                                }
                                if let sc = contrib.score {
                                    ProgressView(value: Double(max(0, min(100, sc))) / 100.0)
                                        .tint(scoreColor(sc))
                                }
                                Text(contrib.unavailabilityReason ?? contrib.detailText)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard()

            // Quick link to manual soreness / check-in log
            NavigationLink {
                ReadinessView()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.3")
                        .foregroundColor(.mint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Manueller Muskelkater & Check-in")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                        Text("Oura-Scores werden automatisch synchronisiert · Muskelkater optional ergänzen")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .strongCard(padding: 12)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Tab 2: Sleep & Hypnogram

    private func sleepDetailSection(_ eval: NightEvaluation) -> some View {
        let s = eval.summary
        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Schlaf (\(eval.id))")
                            .font(.headline)
                        if let bedStart = s.bedtimeStart, let bedEnd = s.bedtimeEnd {
                            Text("\(Self.clockTime(bedStart)) – \(Self.clockTime(bedEnd))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Text(s.sleepScore.map { "\($0)/100" } ?? "–")
                        .font(.title2)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(scoreColor(s.sleepScore))
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    vitalTile(
                        title: "Schlafdauer",
                        value: s.formattedSleepDuration ?? "–",
                        delta: s.formattedTimeInBed.map { "Im Bett: \($0)" },
                        icon: "bed.double.fill",
                        color: .indigo
                    )
                    vitalTile(
                        title: "Effizienz",
                        value: s.sleepEfficiencyPercent.map { "\(Int($0.rounded())) %" } ?? "–",
                        delta: "Wach: \(DurationLabel.minutes(s.awakeSleepMinutes))",
                        icon: "sparkles",
                        color: .teal
                    )
                    vitalTile(
                        title: "Tiefschlaf",
                        value: DurationLabel.minutes(s.deepSleepMinutes),
                        delta: eval.sleepResult.deepPercent.map { "\(Int($0.rounded())) %" },
                        icon: "moon.fill",
                        color: .blue
                    )
                    vitalTile(
                        title: "REM-Schlaf",
                        value: DurationLabel.minutes(s.remSleepMinutes),
                        delta: eval.sleepResult.remPercent.map { "\(Int($0.rounded())) %" },
                        icon: "brain.head.profile",
                        color: .purple
                    )
                }

                if !s.sleepEpochs.isEmpty {
                    Divider()
                    Text("Hypnogramm")
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    let knownEpochs = s.sleepEpochs.filter { $0.stage.isKnown }
                    Chart(knownEpochs) { epoch in
                        BarMark(
                            xStart: .value("Start", epoch.timestamp),
                            xEnd: .value("Ende", epoch.endTimestamp),
                            y: .value("Phase", stageLabel(epoch.stage))
                        )
                        .foregroundStyle(stageColor(epoch.stage))
                        .cornerRadius(3)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .frame(height: 150)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard()
        }
    }

    // MARK: - Tab 3: Activity

    private func activityDetailSection(_ eval: NightEvaluation) -> some View {
        let s = eval.summary
        let kcal = s.estimatedActiveCalories(
            weightKg: ouraRingManager.profileStore.weightKg,
            ageYears: ouraRingManager.profileStore.ageYears
        )
        let buckets = s.hourlyActivityBuckets()

        return VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Aktivität (\(eval.id))")
                            .font(.headline)
                        if let badge = ouraRingManager.profileStore.readinessGoalBadge(readinessScore: s.readinessScore) {
                            Text(badge)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    Spacer()
                    Text(s.activityScore.map { "\($0)/100" } ?? "–")
                        .font(.title2)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(scoreColor(s.activityScore))
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    vitalTile(
                        title: "Schritte",
                        value: s.measuredSteps.map { "\($0)" } ?? "–",
                        delta: s.steps > 0 ? String(format: "≈ %.1f km", s.estimatedDistanceKm) : nil,
                        icon: "figure.walk",
                        color: .blue
                    )
                    vitalTile(
                        title: "Aktiv-Kalorien",
                        value: kcal.map { "\($0) kcal" } ?? "–",
                        delta: "Ziel: \(ouraRingManager.profileStore.effectiveActiveCaloriesGoal(readinessScore: s.readinessScore)) kcal",
                        icon: "flame.fill",
                        color: .orange
                    )
                    vitalTile(
                        title: "Aktive Zeit",
                        value: DurationLabel.minutes(s.activeMinutes),
                        delta: s.activityScoreResult.map { "Moderat: \($0.moderateMinutes) min" },
                        icon: "bolt.fill",
                        color: .green
                    )
                    vitalTile(
                        title: "Inaktivität",
                        value: DurationLabel.minutes(s.sedentaryMinutes),
                        delta: nil,
                        icon: "chair.lounge.fill",
                        color: .secondary
                    )
                }

                if !buckets.isEmpty {
                    Divider()
                    Text("Tagesverlauf (MET / Stunde)")
                        .font(.subheadline)
                        .fontWeight(.semibold)

                    Chart(buckets) { bucket in
                        BarMark(
                            x: .value("Stunde", bucket.hour),
                            y: .value("MET", bucket.averageMET)
                        )
                        .foregroundStyle(bucket.averageMET >= 3.0 ? Color.orange : (bucket.averageMET >= 2.0 ? Color.green : Color.blue.opacity(0.6)))
                        .cornerRadius(3)
                    }
                    .chartXScale(domain: 0...23)
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .frame(height: 140)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard()
        }
    }

    // MARK: - 14-Day Trends Card

    private var trendsCard: some View {
        let summaries = Array(ouraRingManager.healthStore.dailySummaries.suffix(14))
        let points: [(id: String, date: Date, val: Double)] = summaries.compactMap { s in
            let v: Double?
            switch selectedTrendMetric {
            case .readiness: v = s.readinessScore.map(Double.init)
            case .sleep: v = s.sleepDurationMinutes.map { Double($0) / 60.0 }
            case .hrv: v = s.averageHRVms
            case .rhr: v = s.restingHeartRateBPM
            case .steps: v = s.measuredSteps.map(Double.init)
            }
            guard let val = v else { return nil }
            return (s.id, s.date, val)
        }

        return VStack(alignment: .leading, spacing: 12) {
            Text("14-Tage-Verlauf")
                .font(.headline)

            Picker("Metrik", selection: $selectedTrendMetric) {
                ForEach(TrendChartMetric.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)

            if points.isEmpty {
                Text("Für diese Metrik liegen in den letzten 14 Tagen noch keine Daten vor.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                InteractiveDateChart(points: points, date: { $0.date }, detail: { pt in
                    "\(Formatters.shortDate(pt.date)) · \(selectedTrendMetric.rawValue) \(pt.val.formatted(.number.precision(.fractionLength(0...1))))"
                }) { selection in
                    Chart {
                        ForEach(points, id: \.id) { pt in
                            if selectedTrendMetric == .steps {
                                BarMark(
                                    x: .value("Tag", pt.date),
                                    y: .value("Wert", pt.val)
                                )
                                .foregroundStyle(Color.blue.opacity(0.85))
                                .cornerRadius(4)
                            } else {
                                LineMark(
                                    x: .value("Tag", pt.date),
                                    y: .value("Wert", pt.val)
                                )
                                .foregroundStyle(Color.accentColor)
                                .lineStyle(StrokeStyle(lineWidth: 2.5))
                                .interpolationMethod(.catmullRom)

                                PointMark(
                                    x: .value("Tag", pt.date),
                                    y: .value("Wert", pt.val)
                                )
                                .foregroundStyle(Color.accentColor)
                            }
                        }
                        ChartSelectionRule(date: selection)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading)
                    }
                    .frame(height: 170)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    // MARK: - Empty Onboarding

    private var emptyOnboardingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "circle.circle.fill")
                    .font(.largeTitle)
                    .foregroundColor(.cyan)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Oura Ring Gen3 lokal nutzen")
                        .font(.headline)
                    Text("100 % lokal per BLE ohne Cloud & ohne Abo. Deine bisherigen Daten aus OuraBLEConsole kannst du direkt übernehmen.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            VStack(spacing: 8) {
                Button {
                    isShowingSettings = true
                } label: {
                    Label("Oura Ring verbinden & einrichten", systemImage: "antenna.radiowaves.left.and.right")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    isShowingQuickImporter = true
                } label: {
                    Label("OuraBLEConsole Backup / .obcbin importieren", systemImage: "square.and.arrow.down")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    // MARK: - Helpers

    private func vitalTile(title: String, value: String, delta: String?, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption)
                    .foregroundColor(color)
                Text(title)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.subheadline)
                .fontWeight(.bold)
                .monospacedDigit()
            if let delta {
                Text(delta)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(color.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func bannerRow(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(text)
                .font(.caption)
                .foregroundColor(color)
            Spacer()
        }
        .padding(12)
        .background(color.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func scoreColor(_ score: Int?) -> Color {
        guard let score else { return .secondary }
        if score >= 80 { return .green }
        if score >= 65 { return .orange }
        return .red
    }

    private func stageLabel(_ stage: SleepStage) -> String {
        switch stage {
        case .awake: return "Wach"
        case .rem: return "REM"
        case .light, .coarseSleep: return "Leicht"
        case .deep: return "Tief"
        case .unknown: return "–"
        }
    }

    private func stageColor(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: return .orange
        case .rem: return .purple
        case .light, .coarseSleep: return .cyan
        case .deep: return .blue
        case .unknown: return .gray
        }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        importError = nil
        importFeedback = nil
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let summary = try ouraRingManager.importBackup(from: url)
                importFeedback = summary.formattedMessage
            } catch {
                importError = error.localizedDescription
            }
        case .failure(let error):
            importError = error.localizedDescription
        }
    }

    private static func clockTime(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }

    private static func timeWindowLabel(start: Date, end: Date) -> String {
        let dayPrefix: String
        if Calendar.current.isDateInToday(start) {
            dayPrefix = "Heute"
        } else if Calendar.current.isDateInYesterday(start) {
            dayPrefix = "Gestern"
        } else {
            dayPrefix = Formatters.shortDate(start)
        }
        return "\(dayPrefix), \(clockTime(start))–\(clockTime(end))"
    }
}
