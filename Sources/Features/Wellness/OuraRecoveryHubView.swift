import Charts
import OuraRingCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Dedicated drill-down hub for local Oura Gen3 recovery, sleep, activity, trends, and AAD walk proposals.
struct OuraRecoveryHubView: View {
    var isRootTab: Bool = false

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
    @State private var selectedSleepEpochId: UUID? = nil
    @State private var selectedSleepScrubDate: Date? = nil
    @State private var selectedActivityHour: Int? = nil
    @State private var selectedDailyHR: SegmentedHeartRatePoint? = nil
    @State private var showSuppressedProposals: Bool = false
    @State private var isShowingSettings: Bool = false
    @State private var isShowingQuickImporter: Bool = false
    @State private var isEditingBedtime: Bool = false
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
        .navigationTitle(isRootTab ? "Erholung" : "Erholung & Oura")
        .navigationBarTitleDisplayMode(isRootTab ? .large : .inline)
        .onChange(of: selectedDayId) { _ in
            selectedSleepEpochId = nil
            selectedSleepScrubDate = nil
            selectedActivityHour = nil
            selectedDailyHR = nil
        }
        .onChange(of: selectedTab) { _ in
            selectedSleepEpochId = nil
            selectedSleepScrubDate = nil
            selectedActivityHour = nil
            selectedDailyHR = nil
        }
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
            allowedContentTypes: [.json, .zip, .data],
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

    private func dayPillScore(for summary: DailyHealthSummary) -> Int? {
        switch selectedTab {
        case .readiness: return summary.readinessScore
        case .sleep: return summary.sleepScore
        case .activity: return summary.activityScore
        }
    }

    private var dayPickerStrip: some View {
        let recent = Array(evaluations.suffix(14).reversed())
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recent) { eval in
                    let isSelected = activeEvaluation?.id == eval.id
                    let score = dayPillScore(for: eval.summary)
                    Button {
                        selectedDayId = eval.id
                    } label: {
                        VStack(spacing: 2) {
                            Text(eval.summary.shortDateLabel)
                                .font(.caption2)
                                .fontWeight(.semibold)
                            Text(score.map { "\($0)" } ?? "–")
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

            dailyHeartRateCard(eval)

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

    @ViewBuilder
    private func dailyHeartRateCard(_ eval: NightEvaluation) -> some View {
        let s = eval.summary
        let dayStart = Calendar.current.startOfDay(for: s.date)
        let isToday = Calendar.current.isDateInToday(s.date)
        let rawPoints = s.dailyHeartRateSeries(
            includingLive: isToday ? ouraRingManager.healthStore.liveHeartRateHistory : []
        )
        let series = rawPoints.segmentedByGap(maxGapSeconds: 30 * 60)
        let bpms = rawPoints.map(\.bpm)
        let minBPM = bpms.min()
        let maxBPM = bpms.max()
        let avgBPM = bpms.isEmpty ? nil : Int((Double(bpms.reduce(0, +)) / Double(bpms.count)).rounded())
        let yLow = max(35, (((minBPM ?? 50) / 10) * 10) - 10)
        let yHigh = max(yLow + 30, ((((maxBPM ?? 110) + 9) / 10) * 10) + 10)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label("Herzfrequenz (00:00 – 24:00)", systemImage: "heart.fill")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                Spacer()
                if selectedDailyHR == nil && !series.isEmpty {
                    Text("Gedrückt halten & wischen")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if let sel = selectedDailyHR {
                Button {
                    selectedDailyHR = nil
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 8, height: 8)
                        Text("\(Self.clockTime(sel.timestamp)) Uhr · \(sel.bpm) bpm")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .opacity(0.7)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.red.opacity(0.14))
                    .foregroundColor(.red)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else if let lo = minBPM, let avg = avgBPM, let hi = maxBPM {
                HStack(spacing: 12) {
                    Text("Min \(lo)")
                    Text("Ø \(avg)")
                    Text("Max \(hi) bpm")
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundColor(.secondary)
            }

            if series.isEmpty {
                Text("Für diesen Tag liegen noch keine Pulsdaten vor.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 12)
            } else {
                Chart {
                    ForEach(series) { pt in
                        let hrX = pt.timestamp.timeIntervalSince(dayStart) / 3600.0
                        if !pt.isIsolated {
                            LineMark(
                                x: .value("Stunde", hrX),
                                y: .value("BPM", pt.bpm),
                                series: .value("Segment", "s\(pt.segmentId)")
                            )
                            .foregroundStyle(Color.red.opacity(0.9))
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                        } else {
                            PointMark(
                                x: .value("Stunde", hrX),
                                y: .value("BPM", pt.bpm)
                            )
                            .foregroundStyle(Color.red.opacity(0.9))
                            .symbolSize(24)
                        }
                    }

                    if let sel = selectedDailyHR {
                        let selX = sel.timestamp.timeIntervalSince(dayStart) / 3600.0
                        RuleMark(x: .value("Auswahl", selX))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                            .foregroundStyle(Color.primary.opacity(0.75))
                        PointMark(
                            x: .value("Auswahl", selX),
                            y: .value("BPM", sel.bpm)
                        )
                        .foregroundStyle(Color.red)
                        .symbolSize(52)
                    }
                }
                .chartXScale(domain: 0.0...24.0)
                .chartYScale(domain: yLow...yHigh)
                .chartXAxis {
                    AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 24.0]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let h = value.as(Double.self) {
                                Text(String(format: "%02.0f", h))
                                    .font(.caption2)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        let frame = geometry[proxy.plotAreaFrame]
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                LongPressGesture(minimumDuration: 0.18)
                                    .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                                    .onChanged { value in
                                        switch value {
                                        case .second(true, nil):
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        case .second(true, let drag?):
                                            selectDailyHR(at: drag.location, frame: frame, proxy: proxy, dayStart: dayStart, series: series)
                                        default:
                                            break
                                        }
                                    }
                            )
                            .simultaneousGesture(
                                SpatialTapGesture()
                                    .onEnded { tap in
                                        selectDailyHR(at: tap.location, frame: frame, proxy: proxy, dayStart: dayStart, series: series)
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 12, coordinateSpace: .local)
                                    .onChanged { drag in
                                        guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                        selectDailyHR(at: drag.location, frame: frame, proxy: proxy, dayStart: dayStart, series: series)
                                    }
                            )
                    }
                }
                .frame(height: 165)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .strongCard()
    }

    private func selectDailyHR(
        at location: CGPoint,
        frame: CGRect,
        proxy: ChartProxy,
        dayStart: Date,
        series: [SegmentedHeartRatePoint]
    ) {
        guard frame.width > 0, !series.isEmpty else { return }
        let clampedX = min(max(0, location.x - frame.minX), frame.width)
        guard let hourVal = proxy.value(atX: clampedX, as: Double.self) else { return }
        let targetDate = dayStart.addingTimeInterval(min(24.0, max(0.0, hourVal)) * 3600.0)
        guard let nearest = series.min(by: {
            abs($0.timestamp.timeIntervalSince(targetDate)) < abs($1.timestamp.timeIntervalSince(targetDate))
        }) else { return }
        if selectedDailyHR?.id != nearest.id {
            selectedDailyHR = nearest
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    // MARK: - Tab 2: Sleep & Hypnogram

    private func sleepDetailSection(_ eval: NightEvaluation) -> some View {
        let s = eval.summary
        let sr = eval.sleepResult
        let sleepDeltaText: String? = {
            if eval.confirmedNapSleepMinutes > 0 {
                return "+\(DurationLabel.minutes(eval.confirmedNapSleepMinutes)) Nickerchen"
            }
            return s.formattedTimeInBed.map { "Im Bett: \($0)" }
        }()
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

                if let ring = eval.ringId,
                   let recordedStart = sr.recordingStart,
                   let recordedEnd = sr.recordingEnd,
                   sr.hasVerifiedSessionBounds && !sr.isTruncated {
                    HStack {
                        Button {
                            isEditingBedtime = true
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: sr.hasConfirmedBedtime ? "checkmark.circle.fill" : "slider.horizontal.3")
                                    .font(.caption)
                                Text(sr.hasConfirmedBedtime ? "Schlafzeit angepasst" : "Schlafzeit anpassen")
                                    .font(.caption)
                                    .fontWeight(.semibold)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.indigo.opacity(0.12))
                            .foregroundColor(.indigo)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .sheet(isPresented: $isEditingBedtime) {
                            let key = SleepSessionInput.bedKey(
                                ring: ring,
                                source: sr.stageSourceTag,
                                end: recordedEnd
                            )
                            PeakLogBedtimeEditorSheet(
                                initialLightsOut: sr.evaluationStart,
                                initialRise: sr.evaluationEnd,
                                recordedStart: recordedStart,
                                recordedEnd: recordedEnd,
                                expectedWakeDayId: eval.id,
                                hasConfirmedBedtime: sr.hasConfirmedBedtime,
                                onSave: { interval in
                                    isEditingBedtime = false
                                    ouraRingManager.healthStore.setConfirmedBed(interval, for: key)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                },
                                onReset: {
                                    isEditingBedtime = false
                                    ouraRingManager.healthStore.setConfirmedBed(nil, for: key)
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                },
                                onClose: {
                                    isEditingBedtime = false
                                }
                            )
                        }
                        Spacer()
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    vitalTile(
                        title: "Schlafdauer",
                        value: s.formattedSleepDuration ?? "–",
                        delta: sleepDeltaText,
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

                let knownEpochs = s.sleepEpochs.filter { $0.stage.isKnown }
                if !knownEpochs.isEmpty {
                    Divider()
                    hypnogramSection(knownEpochs: knownEpochs)
                }

                if !eval.naps.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "sun.haze.fill")
                                .font(.caption)
                                .foregroundColor(.indigo)
                            Text(eval.naps.count == 1 ? "Mittagsschlaf / Nickerchen" : "Nickerchen (\(eval.naps.count))")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                        }
                        ForEach(eval.naps) { nap in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(Self.clockTime(nap.start)) – \(Self.clockTime(nap.end))")
                                        .font(.caption)
                                        .fontWeight(.semibold)
                                        .monospacedDigit()
                                    Text("\(DurationLabel.minutes(nap.sleepMinutes)) Schlaf")
                                        .font(.caption2)
                                        .foregroundColor(.indigo)
                                        .monospacedDigit()
                                }
                                Spacer()
                                if nap.decision == .confirmed {
                                    HStack(spacing: 6) {
                                        HStack(spacing: 4) {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.caption2)
                                            Text("Im Score")
                                                .font(.caption2)
                                                .fontWeight(.semibold)
                                        }
                                        .foregroundColor(.green)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.green.opacity(0.14))
                                        .clipShape(Capsule())

                                        Button {
                                            ouraRingManager.healthStore.setNapDecision(nil, for: nap.napKey)
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        } label: {
                                            Image(systemName: "arrow.uturn.backward")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .padding(6)
                                                .background(Color.secondary.opacity(0.12))
                                                .clipShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Bestätigung zurücknehmen")
                                    }
                                } else {
                                    HStack(spacing: 6) {
                                        Button {
                                            ouraRingManager.healthStore.setNapDecision(.confirmed, for: nap.napKey)
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: "checkmark")
                                                    .font(.caption2)
                                                Text("Bestätigen")
                                                    .font(.caption2)
                                                    .fontWeight(.semibold)
                                            }
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Color.green)
                                            .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            ouraRingManager.healthStore.setNapDecision(.dismissed, for: nap.napKey)
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .padding(6)
                                                .background(Color.secondary.opacity(0.14))
                                                .clipShape(Circle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Nickerchen verwerfen")
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.indigo.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        Text("Bestätigte Nickerchen (≥ 15 Min.) zählen zur Schlafdauer & Tagesform. Ruhepuls- und HRV-Baselines bleiben davon unberührt.")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard()
        }
    }

    @ViewBuilder
    private func hypnogramSection(knownEpochs: [SleepEpoch]) -> some View {
        let selectedEpoch = selectedSleepEpochId.flatMap { id in
            knownEpochs.first { $0.id == id }
        }

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Hypnogramm")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                if selectedEpoch == nil {
                    Text("Gedrückt halten & wischen")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if let sel = selectedEpoch {
                Button {
                    selectedSleepEpochId = nil
                    selectedSleepScrubDate = nil
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(stageColor(sel.stage))
                            .frame(width: 8, height: 8)
                        Text("\(Self.clockTime(sel.timestamp))–\(Self.clockTime(sel.endTimestamp)) · \(stageLabel(sel.stage)) (\(Self.epochDurationText(sel.durationSeconds)))")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .opacity(0.7)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(stageColor(sel.stage).opacity(0.14))
                    .foregroundColor(stageColor(sel.stage))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Chart {
                ForEach(knownEpochs) { epoch in
                    BarMark(
                        xStart: .value("Start", epoch.timestamp),
                        xEnd: .value("Ende", epoch.endTimestamp),
                        y: .value("Phase", stageLabel(epoch.stage))
                    )
                    .foregroundStyle(
                        stageColor(epoch.stage)
                            .opacity(selectedEpoch == nil || selectedEpoch?.id == epoch.id ? 1.0 : 0.45)
                    )
                    .cornerRadius(3)
                }
                if let sel = selectedEpoch {
                    RuleMark(x: .value("Auswahl", selectedSleepScrubDate ?? sel.timestamp))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .foregroundStyle(Color.primary.opacity(0.75))
                }
            }
            .chartYScale(domain: ["Wach", "REM", "Leicht", "Tief"])
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let frame = geometry[proxy.plotAreaFrame]
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.18)
                                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                                .onChanged { value in
                                    switch value {
                                    case .second(true, nil):
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    case .second(true, let drag?):
                                        selectSleepEpoch(at: drag.location, frame: frame, proxy: proxy, epochs: knownEpochs)
                                    default:
                                        break
                                    }
                                }
                        )
                        .simultaneousGesture(
                            SpatialTapGesture()
                                .onEnded { tap in
                                    selectSleepEpoch(at: tap.location, frame: frame, proxy: proxy, epochs: knownEpochs)
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12, coordinateSpace: .local)
                                .onChanged { drag in
                                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                    selectSleepEpoch(at: drag.location, frame: frame, proxy: proxy, epochs: knownEpochs)
                                }
                        )
                }
            }
            .frame(height: 160)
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
                    hourlyMETSection(buckets: buckets)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .strongCard()
        }
    }

    @ViewBuilder
    private func hourlyMETSection(buckets: [HourlyActivityBucket]) -> some View {
        let bucketsByHour = Dictionary(uniqueKeysWithValues: buckets.map { ($0.hour, $0) })

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Tagesverlauf (MET / Stunde)")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                if selectedActivityHour == nil {
                    Text("Gedrückt halten & wischen")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            if let hour = selectedActivityHour {
                let bucket = bucketsByHour[hour]
                let accent = bucket.map { metBarColor($0.averageMET) } ?? Color.secondary
                Button {
                    selectedActivityHour = nil
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(accent)
                            .frame(width: 8, height: 8)
                        Text(Self.activityHourLabel(hour: hour, bucket: bucket))
                            .font(.caption)
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .opacity(0.7)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(accent.opacity(0.14))
                    .foregroundColor(accent)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            let maxMET = max(4.0, ceil((buckets.map(\.averageMET).max() ?? 3.0) + 0.5))
            Chart {
                RuleMark(y: .value("Moderat", 3.0))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary.opacity(0.35))

                ForEach(buckets) { bucket in
                    RectangleMark(
                        xStart: .value("Von", Double(bucket.hour) + 0.12),
                        xEnd: .value("Bis", Double(bucket.hour) + 0.88),
                        yStart: .value("Basis", 0.0),
                        yEnd: .value("MET", bucket.averageMET)
                    )
                    .foregroundStyle(
                        metBarColor(bucket.averageMET)
                            .opacity(selectedActivityHour == nil || selectedActivityHour == bucket.hour ? 1.0 : 0.4)
                    )
                    .cornerRadius(3)
                }

                if let hour = selectedActivityHour {
                    RuleMark(x: .value("Auswahl", Double(hour) + 0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                        .foregroundStyle(Color.primary.opacity(0.75))
                }
            }
            .chartXScale(domain: 0.0...24.0)
            .chartYScale(domain: 0.0...maxMET)
            .chartXAxis {
                AxisMarks(values: [0.0, 6.0, 12.0, 18.0, 24.0]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let h = value.as(Double.self) {
                            Text(String(format: "%02.0f", h))
                                .font(.caption2)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    let frame = geometry[proxy.plotAreaFrame]
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            LongPressGesture(minimumDuration: 0.18)
                                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .local))
                                .onChanged { value in
                                    switch value {
                                    case .second(true, nil):
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    case .second(true, let drag?):
                                        selectActivityHour(at: drag.location, frame: frame, proxy: proxy)
                                    default:
                                        break
                                    }
                                }
                        )
                        .simultaneousGesture(
                            SpatialTapGesture()
                                .onEnded { tap in
                                    selectActivityHour(at: tap.location, frame: frame, proxy: proxy)
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12, coordinateSpace: .local)
                                .onChanged { drag in
                                    guard abs(drag.translation.width) > abs(drag.translation.height) else { return }
                                    selectActivityHour(at: drag.location, frame: frame, proxy: proxy)
                                }
                        )
                }
            }
            .frame(height: 150)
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

    private func metBarColor(_ averageMET: Double) -> Color {
        if averageMET >= 3.0 { return .orange }
        if averageMET >= 2.0 { return .green }
        return Color.blue.opacity(0.6)
    }

    private func selectSleepEpoch(at location: CGPoint, frame: CGRect, proxy: ChartProxy, epochs: [SleepEpoch]) {
        guard frame.width > 0, !epochs.isEmpty else { return }
        let clampedX = min(max(0, location.x - frame.minX), frame.width)
        guard let date = proxy.value(atX: clampedX, as: Date.self),
              let matched = epochAt(date, in: epochs) else { return }
        let clampedDate = min(max(date, matched.timestamp), matched.endTimestamp)
        selectedSleepScrubDate = clampedDate
        if selectedSleepEpochId != matched.id {
            selectedSleepEpochId = matched.id
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func epochAt(_ date: Date, in epochs: [SleepEpoch]) -> SleepEpoch? {
        if let containing = epochs.first(where: { date >= $0.timestamp && date <= $0.endTimestamp }) {
            return containing
        }
        return epochs.min(by: { lhs, rhs in
            let lhsMid = lhs.timestamp.addingTimeInterval(Double(lhs.durationSeconds) / 2.0)
            let rhsMid = rhs.timestamp.addingTimeInterval(Double(rhs.durationSeconds) / 2.0)
            return abs(lhsMid.timeIntervalSince(date)) < abs(rhsMid.timeIntervalSince(date))
        })
    }

    private func selectActivityHour(at location: CGPoint, frame: CGRect, proxy: ChartProxy) {
        guard frame.width > 0 else { return }
        let clampedX = min(max(0, location.x - frame.minX), frame.width)
        guard let rawHour = proxy.value(atX: clampedX, as: Double.self) else { return }
        let hour = min(23, max(0, Int(floor(rawHour))))
        guard selectedActivityHour != hour else { return }
        selectedActivityHour = hour
        UISelectionFeedbackGenerator().selectionChanged()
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

    private static func epochDurationText(_ seconds: Int) -> String {
        if seconds < 60 {
            return "\(max(1, seconds)) Sek."
        }
        let mins = max(1, Int((Double(seconds) / 60.0).rounded()))
        return DurationLabel.minutes(mins)
    }

    private static func activityHourLabel(hour: Int, bucket: HourlyActivityBucket?) -> String {
        let nextHour = (hour + 1) % 24
        let range = String(format: "%02d:00–%02d:00", hour, nextHour)
        guard let bucket else {
            return "\(range) · Keine Daten"
        }
        let met = String(format: "%.1f", bucket.averageMET).replacingOccurrences(of: ".", with: ",")
        let mins = Int(bucket.activeMinutes.rounded())
        if mins > 0 {
            return "\(range) · Ø \(met) MET · \(mins) akt. Min."
        }
        return "\(range) · Ø \(met) MET"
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

/// Isolated sleep-time trimmer sheet (strictly iOS 16.5 compatible) allowing inward trimming when
/// lying awake quietly in bed, synced with OuraBLEConsole via the shared `HealthStore` bed key.
private struct PeakLogBedtimeEditorSheet: View {
    let recordedStart: Date
    let recordedEnd: Date
    let expectedWakeDayId: String?
    let hasConfirmedBedtime: Bool
    let onSave: (DateInterval) -> Void
    let onReset: () -> Void
    let onClose: () -> Void

    @State private var lightsOut: Date
    @State private var rise: Date

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static func normalizedToWholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded())
    }

    init(
        initialLightsOut: Date,
        initialRise: Date,
        recordedStart: Date,
        recordedEnd: Date,
        expectedWakeDayId: String?,
        hasConfirmedBedtime: Bool,
        onSave: @escaping (DateInterval) -> Void,
        onReset: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.recordedStart = recordedStart
        self.recordedEnd = recordedEnd
        self.expectedWakeDayId = expectedWakeDayId
        self.hasConfirmedBedtime = hasConfirmedBedtime
        self.onSave = onSave
        self.onReset = onReset
        self.onClose = onClose
        _lightsOut = State(initialValue: Self.normalizedToWholeSecond(initialLightsOut))
        _rise = State(initialValue: Self.normalizedToWholeSecond(initialRise))
    }

    private var validationError: String? {
        let start = Self.normalizedToWholeSecond(lightsOut)
        let end = Self.normalizedToWholeSecond(rise)
        let duration = end.timeIntervalSince(start)
        if duration <= 0 {
            return "Aufwachzeit muss nach „Licht aus“ liegen."
        }
        if duration > 20 * 3600 {
            return "Schlafzeit darf maximal 20 Stunden lang sein."
        }
        let overlap = min(end, recordedEnd).timeIntervalSince(max(start, recordedStart))
        if overlap < 0.8 * duration {
            return "Mindestens 80 % der gewählten Zeit müssen innerhalb der Ring-Aufzeichnung liegen."
        }
        if let expected = expectedWakeDayId, SpecMath.localDateKey(for: end) != expected {
            return "Aufwachzeit muss am selben Kalendertag (\(expected)) liegen."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Ring-Aufzeichnung")
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(Self.clockFormatter.string(from: recordedStart)) – \(Self.clockFormatter.string(from: recordedEnd))")
                            .monospacedDigit()
                            .fontWeight(.medium)
                    }
                    DatePicker("Licht aus / Eingeschlafen", selection: $lightsOut)
                    DatePicker("Aufgestanden", selection: $rise)
                } footer: {
                    if let error = validationError {
                        Text(error)
                            .foregroundColor(.red)
                    } else {
                        Text("Wenn du ruhig wach im Bett lagst, kannst du Start- oder Endzeit hier nach innen kürzen. Schlafdauer, Effizienz und Tagesform werden sofort neu berechnet.")
                    }
                }

                Section {
                    Button("Schlafzeit speichern") {
                        let start = Self.normalizedToWholeSecond(lightsOut)
                        let end = Self.normalizedToWholeSecond(rise)
                        onSave(DateInterval(start: start, end: end))
                    }
                    .disabled(validationError != nil)

                    if hasConfirmedBedtime {
                        Button("Auf Ring-Original zurücksetzen", role: .destructive) {
                            onReset()
                        }
                    }
                }
            }
            .navigationTitle("Schlafzeit anpassen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        onClose()
                    }
                }
            }
        }
    }
}

